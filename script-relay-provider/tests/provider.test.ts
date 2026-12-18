import {test} from 'node:test';
import assert from 'node:assert/strict';
import {validateNotification} from '../server/protocol.ts';
import {createScriptProvider} from '../server/provider.ts';
import {ProviderEventSchema,type ProviderEvent} from '@getpaseo/plugin/server/provider';
import { mkdtemp, writeFile, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createRunner, readConfig, type Runner } from '../server/runner.ts';
import type { ProviderPersistence } from '@getpaseo/plugin/server/provider';
const raw='[RELAY v1]\nevent_id: 11111111-1111-4111-8111-111111111111\nsource_server: srv_example\nsource_agent: 22222222-2222-4222-8222-222222222222\ntask_id: DEMO-001\ntarget_thread: 33333333-3333-4333-8333-333333333333\nstatus: completed\naction: none';
test('v1 fields, duplicates, UUID, status, Unicode and exclusive body boundary',()=>{
 assert.equal(validateNotification(raw).valid,true);
 for(const t of [raw.replace('[RELAY v1]','[작업 통보 / RELAY]'),raw+'\nsummary: unsupported',raw+'\nstatus: failed',raw.replace('event_id:','event:'),raw.replace('status: completed','status: COMPLETE'),raw.replace('22222222-2222-4222-8222-222222222222','bad')])assert.equal(validateNotification(t).valid,false);
 const body=raw+'가'.repeat(499-Array.from(raw).length);
 assert.equal(validateNotification(body).valid,true);assert.equal(validateNotification(body+'가').valid,false);
 assert.equal(validateNotification(raw.replaceAll('\n','\r\n').replace('none','한글 "따옴표" 😀 $(not-a-command)')).valid,true);
});
test('metadata does not consume body budget but is never stripped from original',()=>{
 const text=raw+'\n\n<paseo-message note="'+'x'.repeat(800)+'"/>';
 assert.equal(validateNotification(text).valid,true);assert.equal(validateNotification(text+'\nextra').valid,false);
});
test('SDK outcomes, exact original, wire boundary and subsequent processing',async()=>{
 const calls:string[]=[];const events:ProviderEvent[]=[];
 const c=await createScriptProvider(async(text)=>{calls.push(text);if(text.includes('action: fail'))throw Error('mock');return {exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}};}).connect({versions:[1],capabilities:['prompt.message']});
 c.onEvent(e=>{ProviderEventSchema.parse(e);events.push(e);});
 await c.send({type:'session.open',requestId:'open',sessionId:'s',history:'skip',config:{cwd:process.cwd(),env:{},mcpServers:{},settings:{},persist:false}});
 const prefix=raw+'\n\n<paseo-message note="',suffix='"/>';
 const wire=prefix+'x'.repeat(1499-Array.from(prefix+suffix).length)+suffix;
 const inputs=['hello',raw.replace('[RELAY v1]','[작업 통보 / RELAY]'),raw+'\nstatus: failed',raw.replace('none','fail'),wire,wire.replace('note="','note="x'),raw];
 for(const [i,text] of inputs.entries())await c.send({type:'session.prompt',sessionId:'s',prompt:{clientMessageId:String(i),delivery:'auto',input:{type:'message',content:[{type:'text',text}]}}});
 const end=Date.now()+3000;
 while(events.filter(e=>e.type==='session.turn'&&e.state==='completed').length<inputs.length){if(Date.now()>end)throw Error('timeout');await new Promise(r=>setTimeout(r,5));}
 const outcomes=events.filter(e=>e.type==='timeline.item'&&e.item.type==='assistant_message').map(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'?JSON.parse(e.item.text).outcome:null);
 assert.deepEqual(outcomes,['ignored','ignored','rejected','failed','processed','rejected','processed']);
 assert.deepEqual(calls,[raw.replace('none','fail'),wire,raw]);await c.close();
});
// ---- Restored v0.1.0 regression intent, rewritten for RELAY v1 ----

const env=Object.fromEntries(Object.entries(process.env).filter((v):v is [string,string]=>v[1]!==undefined));
let eventCounter=0;
/** A valid v1 notification with a fresh event_id; `action` carries the per-test marker. */
const ev=(action='none',eventId=`${(++eventCounter).toString(16).padStart(8,'0')}-0000-4000-8000-000000000000`)=>
  raw.replace('11111111-1111-4111-8111-111111111111',eventId).replace('action: none',`action: ${action}`);
const synthetic260='[RELAY v1]\nevent_id: e37f20b1-13f4-4d7b-b89f-a0f34365b86a\nsource_server: srv_SYNTHETIC001\nsource_agent: 00000000-0000-4000-8000-000000000260\ntask_id: RELAY-V1-SYNTHETIC-20261216\ntarget_thread: 11111111-1111-4111-8111-000000000260\nstatus: completed\naction: none';
const ok=async():Promise<Awaited<ReturnType<Runner>>>=>({exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}});

async function fixtureConfig() {
  const template=JSON.parse(await readFile(new URL('../config.example.json',import.meta.url),'utf8'));
  return {...template,
    powershell:process.env.PWSH_PATH ?? (process.platform==='win32' ? join(process.env.ProgramFiles ?? 'C:\\Program Files','PowerShell','7','pwsh.exe') : '/usr/bin/pwsh'),
    scriptPath:fileURLToPath(new URL('../../notify-relay/scripts/Invoke-NotifyRelay.ps1',import.meta.url)),
    relayConfigPath:fileURLToPath(new URL('../../notify-relay/relay.config.example.json',import.meta.url)),
    destinationThreadId:'11111111-1111-1111-1111-111111111111'};
}
async function harness(runner:Runner,limit=1500) {
  const c=await createScriptProvider(runner,limit).connect({versions:[1],capabilities:['prompt.message']});
  const events:ProviderEvent[]=[];
  c.onEvent(e=>{ProviderEventSchema.parse(e);events.push(e);});
  await c.send({type:'catalog',requestId:'cat'});
  await c.send({type:'session.open',requestId:'open',sessionId:'s',history:'skip',config:{cwd:process.cwd(),env,mcpServers:{},settings:{},persist:false}});
  const send=(text:string,id:string)=>c.send({type:'session.prompt',sessionId:'s',prompt:{clientMessageId:id,delivery:'auto',input:{type:'message',content:[{type:'text',text}]}}});
  const wait=async(n:number)=>{
    const deadline=Date.now()+30000;
    while(events.filter(e=>e.type==='session.turn' && e.state!=='started').length<n) {
      if(Date.now()>deadline) throw new Error('Timed out waiting for turn');
      await new Promise(r=>setTimeout(r,10));
    }
  };
  const rows=()=>events.flatMap(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'?[JSON.parse(e.item.text)]:[]);
  return {c,events,send,wait,rows};
}

test('reported 260-character synthetic v1 notification is processed with its exact original',async()=>{
  assert.equal(Array.from(synthetic260).length,260);
  const calls:string[]=[];const h=await harness(async(t)=>{calls.push(t);return ok();});
  await h.send(synthetic260,'260');await h.wait(1);
  assert.deepEqual(calls,[synthetic260]);assert.equal(h.rows()[0].outcome,'processed');
  await h.send('[작업 통보 / RELAY]\n'+synthetic260,'old');await h.wait(2);
  // A v1 Provider names the header it expects; a pre-v1 Provider does not.
  assert.deepEqual([h.rows()[1].outcome,h.rows()[1].reason,h.rows()[1].expectedHeader],['ignored','missing_or_invalid_header','[RELAY v1]']);
  await h.c.close();
});

test('SDK events, raw text, serialization, no models, failures and cancellation',async()=>{
  let active=0,max=0; const texts:string[]=[];
  const h=await harness(async(text,signal)=>{
    active++;max=Math.max(max,active); texts.push(text);
    try {await new Promise(r=>setTimeout(r,15));signal.throwIfAborted();if(text.includes('action: mock-fail'))throw new Error('mock failure');return ok();}
    finally {active--;}
  });
  const crlf=ev('한글 "따옴표" \' $() ` & | ;').replaceAll('\n','\r\n'), failure=ev('mock-fail');
  await h.send(crlf,'1');await h.send(crlf,'2');await h.send(failure,'3');await h.wait(3);
  assert.deepEqual(texts,[crlf,crlf,failure]);assert.equal(max,1);
  const catalog=h.events.find(e=>e.type==='catalog');assert.ok(catalog?.type==='catalog');assert.deepEqual(catalog.catalog.models,[]);
  assert.equal(h.events.filter(e=>e.type==='session.prompt_result').length,3);
  assert.equal(h.rows()[2].outcome,'failed');
  assert.ok(!h.events.some(e=>e.type==='session.turn'&&e.state==='failed'));
  await h.send(ev(),'4');await h.c.send({type:'session.interrupt',sessionId:'s',requestId:'stop'});await h.wait(4);
  assert.ok(h.events.some(e=>e.type==='session.turn'&&e.state==='canceled'));
  await h.c.close();
});

test('real PowerShell Preview preserves exact input; helper Simulate deduplicates by event body',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'script-provider-test-'));
  const live={...(await fixtureConfig()),mode:'Preview',allowSend:false};
  const cfg=join(dir,'config.json'); await writeFile(cfg,JSON.stringify(live));
  const text=ev('한글 " \' $(throw "NO") ` & | ;').replaceAll('\n','\r\n')+'\r\n\r\n<paseo-message message-id="m1"/>';
  const h=await harness(createRunner(cfg));await h.send(text,'1');await h.send(synthetic260,'260');await h.wait(2);
  for(const [result,expected] of [[h.rows()[0],text],[h.rows()[1],synthetic260]] as const) {
    assert.equal(result.exitCode,0,result.stderr);assert.equal(result.result.payload,expected);assert.equal(result.result.cliArguments[4],expected);
    assert.equal(result.result.queue,'not_attempted');
  }
  await h.c.close();
  // Wrapper invokes the unchanged helper in Simulate, never codex queue.
  const wrapper=join(dir,'simulate.ps1');
  const helper=live.scriptPath.replaceAll("'","''");
  await writeFile(wrapper,`param($ConfigPath,$DestinationThreadId,$InputPath,$Mode,$PayloadLimitExclusive,$MessageLimitExclusive)\n& '${helper}' -ConfigPath $ConfigPath -DestinationThreadId $DestinationThreadId -InputPath $InputPath -PayloadLimitExclusive $PayloadLimitExclusive -MessageLimitExclusive $MessageLimitExclusive -Mode Simulate -Simulation ResumeFailed\n`);
  const relayCfg=join(dir,'relay.json');await writeFile(relayCfg,JSON.stringify({stateDirectory:join(dir,'state'),allowSend:false,resume:true}));
  await writeFile(cfg,JSON.stringify({...live,scriptPath:wrapper,relayConfigPath:relayCfg}));
  const otherMetadata=text.replace('message-id="m1"','message-id="m2"');
  const simulated=await harness(createRunner(cfg));
  await simulated.send(text,'a');await simulated.send(text,'b');await simulated.send(otherMetadata,'c');await simulated.wait(3);
  const rows=simulated.rows();
  assert.equal(rows[0].result.status,'queued');assert.equal(rows[0].result.resume,'failed');assert.equal(rows[0].result.simulatedMessage,text);
  assert.equal(rows[1].result.status,'duplicate');assert.equal(rows[1].result.transportMetadataChanged,false);
  assert.equal(rows[2].result.status,'duplicate');assert.equal(rows[2].result.transportMetadataChanged,true);assert.equal(rows[2].outcome,'processed');
  await simulated.c.close();
  const failure=join(dir,'failure.ps1');await writeFile(failure,'[Console]::Error.WriteLine("script failure"); exit 23');
  await writeFile(cfg,JSON.stringify({...live,scriptPath:failure}));
  const failed=await createRunner(cfg)(text,new AbortController().signal,env);assert.equal(failed.exitCode,23);assert.match(failed.stderr,/script failure/);
  // A script may fail for one input without a configuration change.
  await writeFile(failure,'param($InputPath); if ((Get-Content -Raw -LiteralPath $InputPath) -match "integration-fail") { exit 23 }; \'{"status":"preview"}\'');
  const recovery=await harness(createRunner(cfg));
  await recovery.send(ev('integration-fail'),'fail-script');await recovery.send(ev('integration-next'),'next');await recovery.wait(2);
  assert.deepEqual(recovery.rows().map(r=>r.outcome),['failed','processed']);
  assert.ok(!recovery.events.some(e=>e.type==='session.turn'&&e.state==='failed'));
  await recovery.c.close();
});

test('attachments rejected without execution; Send requires allowSend',async()=>{
  let calls=0;const h=await harness(async()=>{calls++;throw new Error('must not execute');});
  await assert.rejects(h.c.send({type:'session.prompt',sessionId:'s',prompt:{clientMessageId:'attachment',delivery:'auto',input:{type:'message',content:[{type:'image',data:'a',mimeType:'image/png'}]}}}),/prompt.image/);
  assert.equal(calls,0);await h.c.close();
  const dir=await mkdtemp(join(tmpdir(),'script-provider-gate-'));const cfg=join(dir,'config.json');
  await writeFile(cfg,JSON.stringify({...(await fixtureConfig()),mode:'Send',allowSend:false}));
  await assert.rejects(createRunner(cfg)(ev(),new AbortController().signal,env),/not approved/);
  await assert.rejects(readConfig(cfg),/not approved/);
});

test('helper nonzero, uncertain output, thrown failure and independent messages never poison session',async()=>{
  const calls:string[]=[];
  const h=await harness(async(text)=>{
    calls.push(text);
    if(text.endsWith('action: exit'))return {exitCode:23,stdout:'',stderr:'script failure'};
    if(text.endsWith('action: uncertain'))return {exitCode:0,stdout:'{}',stderr:'',result:{status:'uncertain'}};
    if(text.endsWith('action: malformed'))return {exitCode:0,stdout:'not-json',stderr:''};
    if(text.endsWith('action: throw'))throw new Error('spawn failed');
    if(text.endsWith('action: duplicate'))return {exitCode:0,stdout:'{}',stderr:'',result:{status:'duplicate',previous:{status:'uncertain'}}};
    return ok();
  });
  const cases=['exit','ok1','uncertain','ok2','malformed','ok3','throw','ok4','duplicate','ok5'];
  for(const [i,c] of cases.entries())await h.send(ev(c),String(i));
  await h.wait(cases.length);
  assert.equal(calls.length,cases.length); // one call per independent event; no automatic retries
  assert.deepEqual(h.rows().map(r=>r.outcome),['failed','processed','uncertain','processed','uncertain','processed','failed','processed','uncertain','processed']);
  assert.ok(!h.events.some(e=>e.type==='session.runtime_failed'||(e.type==='session.turn'&&e.state==='failed')));
  assert.equal(h.events.filter(e=>e.type==='session.turn'&&e.state==='completed').length,cases.length);
  await h.c.close();
});

test('protocol example is a valid v1 notification',async()=>{
  const guide=await readFile(new URL('../../PROTOCOL.md',import.meta.url),'utf8');
  const example=/```text\r?\n([\s\S]*?)\r?\n```/.exec(guide)?.[1];
  assert.ok(example);assert.equal(validateNotification(example).valid,true);
});

test('configured limits and targets stay fixed until a new provider/runner is created',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'relay-config-snapshot-'));
  const cfg=join(dir,'config.json');
  const live={...(await fixtureConfig()),mode:'Preview',allowSend:false,maxMessageCharacters:1500};
  await writeFile(cfg,JSON.stringify(live));
  const text=ev('snapshot');
  const old=createRunner(cfg);
  const a=await old(text,new AbortController().signal,env);
  const target='22222222-2222-2222-2222-222222222222';
  await writeFile(cfg,JSON.stringify({...live,destinationThreadId:target,maxMessageCharacters:900}));
  const b=await old(text,new AbortController().signal,env);
  const c=await createRunner(cfg)(text,new AbortController().signal,env);
  assert.equal(a.result?.destination,live.destinationThreadId,a.stderr);assert.equal(b.result?.destination,live.destinationThreadId);assert.equal(c.result?.destination,target);
  assert.equal((await readConfig(cfg)).maxMessageCharacters,900);
  const saved=process.env.PASEO_SCRIPT_RELAY_CONFIG;process.env.PASEO_SCRIPT_RELAY_CONFIG=cfg;
  try {
    const provider=createScriptProvider();const one=await provider.connect({versions:[1],capabilities:['prompt.message']});
    await writeFile(cfg,JSON.stringify({...live,maxMessageCharacters:0}));
    const two=await provider.connect({versions:[1],capabilities:['prompt.message']}); // same registration keeps snapshot
    await assert.rejects(createScriptProvider().connect({versions:[1],capabilities:['prompt.message']}),/maxMessageCharacters/);
    await one.close();await two.close();
  } finally {if(saved===undefined)delete process.env.PASEO_SCRIPT_RELAY_CONFIG;else process.env.PASEO_SCRIPT_RELAY_CONFIG=saved;}
});

test('custom length limit is enforced; default 1500 accepts a 981-character wire message',async()=>{
  const calls:string[]=[];const runner:Runner=async(t)=>{calls.push(t);return ok();};
  const prefix=ev()+'\n\n<paseo-message note="',suffix='"/>';
  const text=prefix+'x'.repeat(981-Array.from(prefix+suffix).length)+suffix;
  assert.equal(Array.from(text).length,981);
  const defaults=await harness(runner);await defaults.send(text,'981');await defaults.wait(1);await defaults.c.close();
  const custom=await harness(runner,900);await custom.send(text,'too-long');await custom.wait(1);await custom.c.close();
  assert.deepEqual(calls,[text]);
  assert.equal(custom.rows()[0].limitExclusive,900);assert.equal(custom.rows()[0].reason,'message_too_long');
});

test('persistent session closes, survives a new provider registration and replays without resending',async()=>{
  const root=await mkdtemp(join(tmpdir(),'relay-persistence-'));
  const calls:string[]=[];
  const runner:Runner=async(t)=>{calls.push(t);return ok();};
  const offered=['prompt.message','session.persistence','session.archive','session.unarchive'];
  const config={cwd:process.cwd(),env,mcpServers:{},settings:{},persist:true};
  async function connect(){
    const connection=await createScriptProvider(runner,1500,root).connect({versions:[1],capabilities:offered});
    const events:ProviderEvent[]=[];connection.onEvent(e=>{ProviderEventSchema.parse(e);events.push(e);});
    return {connection,events};
  }
  const first=await connect();
  await first.connection.send({type:'session.open',requestId:'new',sessionId:'runtime-1',config,history:'skip'});
  const opened=first.events.find(e=>e.type==='session.opened');assert.ok(opened?.type==='session.opened'&&opened.persistence);
  const handle=JSON.parse(JSON.stringify(opened.persistence)) as ProviderPersistence;
  assert.ok(opened.capabilities.includes('session.persistence'));
  const text=ev('한글 "원문"');
  await first.connection.send({type:'session.prompt',sessionId:'runtime-1',prompt:{clientMessageId:'first',delivery:'auto',input:{type:'message',content:[{type:'text',text}]}}});
  while(!first.events.some(e=>e.type==='session.turn'&&e.state==='completed'))await new Promise(r=>setTimeout(r,5));
  const history=first.events.filter(e=>e.type==='timeline.item').map(e=>e.type==='timeline.item'?e.item:null);
  await first.connection.send({type:'session.close',sessionId:'runtime-1',requestId:'close'});await first.connection.close();
  const resumed=await connect(); // fresh registration, no native in-memory state
  await resumed.connection.send({type:'session.archive',requestId:'archive',persistence:handle});
  await resumed.connection.send({type:'session.unarchive',requestId:'unarchive',persistence:handle});
  await resumed.connection.send({type:'session.open',requestId:'resume',sessionId:'runtime-2',config,history:'replay',persistence:handle});
  const reopened=resumed.events.find(e=>e.type==='session.opened');assert.ok(reopened?.type==='session.opened');assert.deepEqual(reopened.persistence,handle);
  const replay=resumed.events.filter(e=>e.type==='timeline.item').map(e=>e.type==='timeline.item'?e.item:null);
  assert.deepEqual(replay,history);assert.deepEqual(calls,[text]); // replay must never execute the helper
  const text2=ev('second');
  await resumed.connection.send({type:'session.prompt',sessionId:'runtime-2',prompt:{clientMessageId:'second',delivery:'auto',input:{type:'message',content:[{type:'text',text:text2}]}}});
  while(!resumed.events.some(e=>e.type==='session.turn'&&e.state==='completed'))await new Promise(r=>setTimeout(r,5));
  assert.deepEqual(calls,[text,text2]);await resumed.connection.close();
});

test('missing, malformed and simultaneously reopened native sessions are rejected safely',async()=>{
  const root=await mkdtemp(join(tmpdir(),'relay-persistence-errors-'));
  const runner:Runner=async()=>{throw new Error('No helper should run');};
  const provider=createScriptProvider(runner,1500,root);
  const offered=['prompt.message','session.persistence','session.archive','session.unarchive'];
  const c=await provider.connect({versions:[1],capabilities:offered});const events:ProviderEvent[]=[];c.onEvent(e=>events.push(e));
  const config={cwd:process.cwd(),env,mcpServers:{},settings:{},persist:true};
  await c.send({type:'session.open',requestId:'new',sessionId:'one',config,history:'skip'});
  const opened=events.find(e=>e.type==='session.opened');assert.ok(opened?.type==='session.opened'&&opened.persistence);
  await assert.rejects(c.send({type:'session.open',requestId:'dupe',sessionId:'two',config,history:'replay',persistence:opened.persistence}),/live writer/);
  await assert.rejects(c.send({type:'session.open',requestId:'invalid',sessionId:'bad',config,history:'replay',persistence:{version:1,data:{sessionId:'../../escape'}}}),/Unsupported/);
  await assert.rejects(c.send({type:'session.open',requestId:'missing',sessionId:'missing',config,history:'replay',persistence:{version:1,data:{kind:'script-relay',sessionId:'11111111-1111-1111-1111-111111111111'}}}),/ENOENT/);
  await c.close();
});
test('live routes fail closed, match exact IDs and recover without reload',async()=>{
 const {checkRoute}=await import('../server/routing.ts');
 const file=join(await mkdtemp(join(tmpdir(),'route-')),'routing.local.json');
 const fields={task_id:'DEMO-001',target_thread:'33333333-3333-4333-8333-333333333333'};
 const check=()=>checkRoute(file,fields,'44444444-4444-4444-8444-444444444444');
 assert.equal(await check(),'routing_unavailable');
 await writeFile(file,'{');
 assert.equal(await check(),'routing_invalid');
 const save=(tasks:string[],ids:string[])=>writeFile(file,JSON.stringify({allowedTaskIds:tasks,approvedFinalDestinations:ids}));
 await save(['DEMO'],[fields.target_thread]);assert.equal(await check(),'task_not_allowed');
 await save([fields.task_id],[]);assert.equal(await check(),'destination_not_allowed');
 await save([fields.task_id],[fields.target_thread]);assert.equal(await check(),null);
 assert.equal(await checkRoute(file,fields,fields.target_thread),'relay_loop');
 await save([],[]);assert.equal(await check(),'task_not_allowed');
});
