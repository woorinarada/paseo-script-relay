import {test} from 'node:test';
import assert from 'node:assert/strict';
import {validateNotification} from '../server/protocol.ts';
import {createScriptProvider} from '../server/provider.ts';
import {ProviderEventSchema,type ProviderEvent} from '@getpaseo/plugin/server/provider';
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
