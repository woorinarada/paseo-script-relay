import { randomUUID } from 'node:crypto';
import { negotiateProviderCapabilities, requireProviderCapabilities, type ProviderRegistration,
  type ProviderConnection, type ProviderEvent, type ProviderSessionConfig } from '@getpaseo/plugin/server/provider';
import { createRunner, readConfig, DEFAULT_MESSAGE_LIMIT, type Runner } from './runner.ts';
import { dirname, join } from 'node:path';
import { SessionStore, persistenceFor, type StoredSession } from './session-store.ts';
import type { ProviderTimelineItem } from '@getpaseo/plugin/server/provider';
import { validateNotification, HEADER } from './protocol.ts';
import { checkRoute } from './routing.ts';
import location from './location.local.json' with { type: 'json' };

const supported = ['prompt.message','session.persistence','session.archive','session.unarchive'] as const;
const modes = [{id:'script', label:'Local script (no model)', permissionTier:'dangerous' as const, isUnattended:true}];

interface Session { config: ProviderSessionConfig; jobs: Map<string, AbortController>; record?:StoredSession; storageFault?:string }

export function createScriptProvider(
  runner?: Runner,
  testLimit: number = DEFAULT_MESSAGE_LIMIT,
  sessionStateDirectory?:string,
): ProviderRegistration {
  let loadedConfig: ReturnType<typeof readConfig> | undefined;
  const activeNativeSessions=new Set<string>();
  return {
    id:'script-relay', label:'Script Relay', description:'Runs the configured local relay script without model inference',
    async connect(request): Promise<ProviderConnection> {
      if (!request.versions.includes(1)) throw new Error('Provider protocol 1 required');
      const configPath=process.env.PASEO_SCRIPT_RELAY_CONFIG ?? location.configPath;
      if (!runner && !configPath) throw new Error('Run Install-ScriptRelay.cmd at the package root to initialize the local config path');
      const config=runner ? undefined : await (loadedConfig ??= readConfig(configPath));
      const effectiveRunner=runner ?? createRunner(configPath,config);
      const limitExclusive=config?.maxMessageCharacters ?? testLimit;
      const store=new SessionStore(sessionStateDirectory ?? join(dirname(configPath),'provider-state'));
      const capabilities = negotiateProviderCapabilities(request.capabilities, supported);
      const listeners = new Set<(event:ProviderEvent)=>void>();
      const sessions = new Map<string,Session>();
      const pending = new Set<Promise<void>>();
      let tail = Promise.resolve(); let closed = false;
      const emit = (e:ProviderEvent) => { if (!closed) for (const l of listeners) l(e); };
      const waitSession = async (s:Session) => { for (const c of s.jobs.values()) c.abort(); await Promise.allSettled([...pending]); };
      const release=(s:Session)=>{if(s.record)activeNativeSessions.delete(s.record.id);};
      const append=async(s:Session,item:ProviderTimelineItem,sessionId:string)=>{
        if(s.record){
          const history=[...s.record.history,item];
          try {await store.save({...s.record,history});s.record.history=history;}
          catch(e){s.storageFault=String(e);throw e;}
        }
        emit({type:'timeline.item',sessionId,item});
      };
      return {
        version:1, capabilities,
        onEvent(listener) { listeners.add(listener); return () => {listeners.delete(listener);}; },
        async close() {
          for (const s of sessions.values()) for (const c of s.jobs.values()) c.abort();
          await Promise.allSettled([...pending]); for(const s of sessions.values())release(s); closed=true; sessions.clear(); listeners.clear();
        },
        async send(input) {
          if (closed) throw new Error('Connection closed');
          requireProviderCapabilities(capabilities,input);
          if (input.type === 'catalog') {
            emit({type:'catalog',requestId:input.requestId,catalog:{models:[],modes,thinkingOptions:[],defaultMode:'script'}}); return;
          }
          if (input.type === 'session.open') {
            if (sessions.has(input.sessionId)) throw new Error('Session already open');
            if (input.config.model || input.config.wrap) throw new Error('Models and launch wraps are unsupported');
            const record=input.persistence ? await store.load(input.persistence) : input.config.persist ? await store.create() : undefined;
            if(record && activeNativeSessions.has(record.id))throw new Error('Relay session already has a live writer');
            if(record)activeNativeSessions.add(record.id);
            sessions.set(input.sessionId,{config:input.config,jobs:new Map(),record});
            emit({type:'session.opened',requestId:input.requestId,sessionId:input.sessionId,capabilities,restoration:'core',cwd:input.config.cwd,
              ...(record?{persistence:persistenceFor(record.id)}:{})});
            emit({type:'session.config',sessionId:input.sessionId,config:{models:[],modes,mode:'script',thinkingOptions:[],providerOptions:{}}});
            if(input.history==='replay' && record)for(const item of record.history)emit({type:'timeline.item',sessionId:input.sessionId,item});
            emit({type:'session.ready',requestId:input.requestId,sessionId:input.sessionId}); return;
          }
          if(input.type==='session.archive'||input.type==='session.unarchive'){
            // Core owns archive visibility. Native records are deliberately retained.
            await store.load(input.persistence);
            emit({type:'request.completed',requestId:input.requestId});return;
          }
          if (!('sessionId' in input)) throw new Error(`Unsupported request ${input.type}`);
          const s=sessions.get(input.sessionId); if (!s) throw new Error('Unknown session');
          const sessionId=input.sessionId;
          if (input.type === 'session.close') {
            await waitSession(s); release(s); sessions.delete(sessionId);
            emit({type:'session.closed',sessionId}); emit({type:'request.completed',requestId:input.requestId}); return;
          }
          if (input.type === 'session.interrupt') {
            await waitSession(s); emit({type:'request.completed',requestId:input.requestId}); return;
          }
          if (input.type !== 'session.prompt') throw new Error(`Unsupported request ${input.type}`);
          const p=input.prompt;
          // Reject attachments rather than silently losing data or adding separators.
          if (p.delivery === 'steer' || p.input.type !== 'message' || p.input.content.some(c=>c.type!=='text' || 'mimeType' in c)) {
            emit({type:'session.prompt_result',sessionId,clientMessageId:p.clientMessageId,result:{type:'failed',error:{message:'Only plain text message input is supported'}}}); return;
          }
          const text=p.input.content.map(c=>'text' in c?c.text:'').join('');
          const turnId=randomUUID(), controller=new AbortController();
          s.jobs.set(turnId,controller);
          emit({type:'session.prompt_result',sessionId,clientMessageId:p.clientMessageId,result:{type:'turn',turnId}});
          const job=tail.then(async()=>{
            emit({type:'session.turn',sessionId,turnId,state:'started'});
            // Completion describes handling this event, never successful delivery.
            const report = async (value: Record<string, unknown>) => {
              const item:ProviderTimelineItem={type:'assistant_message',id:`result:${turnId}`,text:JSON.stringify(value,null,2)};
              try {await append(s,item,sessionId);}
              catch(e){
                // A post-execution storage failure must not trigger a resend.
                emit({type:'timeline.item',sessionId,item:{...item,text:JSON.stringify({outcome:'uncertain',reason:'session_record_failed',retry:'manual_review_only',error:String(e),executionResult:value},null,2)}});
              }
              emit({type:'session.turn',sessionId,turnId,state:controller.signal.aborted?'canceled':'completed'});
            };
            try {
              controller.signal.throwIfAborted();
              if(s.storageFault)throw new Error(`Session storage unavailable; no helper call permitted: ${s.storageFault}`);
              await append(s,{type:'user_message',id:`user:${turnId}`,text,clientMessageId:p.clientMessageId},sessionId);
              const characterCount=Array.from(text).length;
              if (characterCount >= limitExclusive) {
                await report({outcome:'rejected',reason:'message_too_long',characterCount,limitExclusive,expectedHeader:HEADER,queue:'not_attempted'});
                return;
              }
              // expectedHeader identifies the loaded protocol version; pre-v1 Providers omit it.
              const validation=validateNotification(text,config?.maxPayloadCharacters ?? 500);
              if (!validation.valid) {
                await report({outcome:validation.reason==='missing_or_invalid_header'?'ignored':'rejected',reason:validation.reason,characterCount,expectedHeader:HEADER,queue:'not_attempted'});
                return;
              }
              if (config) {
                const reason=await checkRoute(join(dirname(configPath),'routing.local.json'),validation.fields,config.destinationThreadId);
                if (reason) {
                  await report({outcome:'rejected',reason,characterCount,queue:'not_attempted'});
                  return;
                }
                controller.signal.throwIfAborted();
              }
              const result=await effectiveRunner(text,controller.signal,s.config.env);
              const prior=result.result?.previous as Record<string,unknown> | undefined;
              const status=result.result?.status;
              const uncertain=!!result.error || status==='uncertain' ||
                (status==='duplicate' && prior?.status==='uncertain') ||
                (result.exitCode===0 && !['preview','queued','duplicate'].includes(String(status)));
              const outcome=uncertain?'uncertain':result.exitCode!==0?'failed':'processed';
              await report({...result,outcome,characterCount});
            } catch(e) {
              await report({outcome:controller.signal.aborted?'canceled':'failed',reason:s.storageFault?'session_record_failed':'helper_exception',error:String(e),retry:'manual_review_only'});
            } finally {s.jobs.delete(turnId);}
          });
          tail=job.catch(()=>{}); pending.add(job); void job.finally(()=>pending.delete(job));
        },
      };
    },
  };
}
