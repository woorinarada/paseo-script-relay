import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdtemp, writeFile, readFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { createScriptProvider } from '../server/provider.ts';
import { createRunner, readConfig, type Runner } from '../server/runner.ts';
import { ProviderEventSchema, type ProviderEvent, type ProviderInput, type ProviderPersistence } from '@getpaseo/plugin/server/provider';

const env=Object.fromEntries(Object.entries(process.env).filter((v):v is [string,string]=>v[1]!==undefined));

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
    const deadline=Date.now()+20000;
    while(events.filter(e=>e.type==='session.turn' && e.state!=='started').length<n) {
      if(Date.now()>deadline) throw new Error('Timed out waiting for turn');
      await new Promise(r=>setTimeout(r,10));
    }
  };
  return {c,events,send,wait};
}

test('SDK events, raw text, serialization, no models, failures and cancellation',async()=>{
  let active=0,max=0; const texts:string[]=[];
  const h=await harness(async(text,signal)=>{
    active++;max=Math.max(max,active); texts.push(text);
    try {await new Promise(r=>setTimeout(r,15));signal.throwIfAborted();if(text.endsWith('mock-fail'))throw new Error('mock failure');return {exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}};}
    finally {active--;}
  });
  const raw='[작업 통보 / RELAY]\r\nevent_id: a\n한글 "따옴표" \' $() ` & | ;\r\n  ';
  const failure='[작업 통보 / RELAY]\nmock-fail';
  await h.send(raw,'1');await h.send(raw,'2');await h.send(failure,'3');await h.wait(3);
  assert.deepEqual(texts,[raw,raw,failure]);assert.equal(max,1);
  const catalog=h.events.find(e=>e.type==='catalog');assert.ok(catalog?.type==='catalog');assert.deepEqual(catalog.catalog.models,[]);
  assert.equal(h.events.filter(e=>e.type==='session.prompt_result').length,3);
  assert.ok(h.events.some(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'&&JSON.parse(e.item.text).outcome==='failed'));
  assert.ok(!h.events.some(e=>e.type==='session.turn'&&e.state==='failed'));
  await h.send(raw,'4');await h.c.send({type:'session.interrupt',sessionId:'s',requestId:'stop'});await h.wait(4);
  assert.ok(h.events.some(e=>e.type==='session.turn'&&e.state==='canceled'));
  await h.c.close();
});

test('real PowerShell Preview preserves exact input; helper Simulate deduplicates',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'script-provider-test-'));
  const live={...(await fixtureConfig()),mode:'Preview',allowSend:false};
  const cfg=join(dir,'config.json'); await writeFile(cfg,JSON.stringify(live));
  const runner=createRunner(cfg);
  const raw='[작업 통보 / RELAY]\r\nevent_id: integration-1\n한글 " \' $(throw "NO") ` & | ;\r\n  ';
  const h=await harness(runner);await h.send(raw,'1');await h.wait(1);
  const row=h.events.find(e=>e.type==='timeline.item'&&e.item.type==='assistant_message');
  assert.ok(row?.type==='timeline.item'&&row.item.type==='assistant_message');
  const result=JSON.parse(row.item.text);assert.equal(result.exitCode,0);assert.equal(result.result.payload,raw);assert.equal(result.result.cliArguments[4],raw);
  await h.c.close();
  // Dedicated wrapper invokes the unchanged helper in Simulate, never codex queue.
  const wrapper=join(dir,'simulate.ps1');
  const helper=live.scriptPath.replaceAll("'","''");
  await writeFile(wrapper,`param($ConfigPath,$DestinationThreadId,$InputPath,$Mode)\n& '${helper}' -ConfigPath $ConfigPath -DestinationThreadId $DestinationThreadId -InputPath $InputPath -Mode Simulate -Simulation ResumeFailed\n`);
  const relayCfg=join(dir,'relay.json');await writeFile(relayCfg,JSON.stringify({stateDirectory:join(dir,'state'),allowSend:false,resume:true}));
  await writeFile(cfg,JSON.stringify({...live,scriptPath:wrapper,relayConfigPath:relayCfg}));
  const simulated=await harness(createRunner(cfg));await simulated.send(raw,'a');await simulated.send(raw,'b');await simulated.wait(2);
  const rows=simulated.events.filter(e=>e.type==='timeline.item'&&e.item.type==='assistant_message').map(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'?JSON.parse(e.item.text):null);
  assert.equal(rows[0].result.status,'queued');assert.equal(rows[0].result.resume,'failed');assert.equal(rows[0].result.simulatedMessage,raw);assert.equal(rows[1].result.status,'duplicate');
  await simulated.c.close();
  const failure=join(dir,'failure.ps1');await writeFile(failure,'[Console]::Error.WriteLine("script failure"); exit 23');
  await writeFile(cfg,JSON.stringify({...live,scriptPath:failure}));
  const failed=await createRunner(cfg)(raw,new AbortController().signal,env);assert.equal(failed.exitCode,23);assert.match(failed.stderr,/script failure/);
  // A script may fail for one input without a configuration change.
  await writeFile(failure,'param($InputPath); if ((Get-Content -Raw -LiteralPath $InputPath) -match "integration-1") { exit 23 }; \'{"status":"preview"}\'');
  const recovery=await harness(createRunner(cfg));
  await recovery.send(raw,'fail-script');await recovery.wait(1);
  await writeFile(cfg,JSON.stringify(live));
  await recovery.send(raw.replace('integration-1','integration-2'),'next');await recovery.wait(2);
  const recovered=recovery.events.filter(e=>e.type==='timeline.item'&&e.item.type==='assistant_message').map(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'?JSON.parse(e.item.text):null);
  assert.deepEqual(recovered.map(r=>r.outcome),['failed','processed']);
  assert.ok(!recovery.events.some(e=>e.type==='session.turn'&&e.state==='failed'));
  await recovery.c.close();
});

test('attachments rejected without execution; production gate',async()=>{
  let calls=0;const h=await harness(async()=>{calls++;throw new Error('must not execute');});
  await assert.rejects(h.c.send({type:'session.prompt',sessionId:'s',prompt:{clientMessageId:'attachment',delivery:'auto',input:{type:'message',content:[{type:'image',data:'a',mimeType:'image/png'}]}}}),/prompt.image/);
  assert.equal(calls,0);await h.c.close();
  const dir=await mkdtemp(join(tmpdir(),'script-provider-gate-'));const cfg=join(dir,'config.json');
  const live=(await fixtureConfig());
  await writeFile(cfg,JSON.stringify({...live,mode:'Send',allowSend:false}));
  await assert.rejects(createRunner(cfg)('data',new AbortController().signal,env),/not approved/);
});

test('ordinary initial and invalid-header messages are ignored; next notification is processed',async()=>{
  const calls:string[]=[];
  const h=await harness(async(text)=>{
    calls.push(text);
    return {exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}};
  });
  await h.send('안녕하세요','init');
  await h.send('[작업 통보 / RELAY-typo]\nwrong','bad');
  await h.send('[SCRIPT-RELAY / INIT]\r\n','old-init');
  const raw='[작업 통보 / RELAY]\nevent_id: after-init\n원문';
  await h.send(raw,'relay');await h.wait(4);
  assert.deepEqual(calls,[raw]);
  const ends=h.events.filter(e=>e.type==='session.turn'&&e.state!=='started');
  assert.deepEqual(ends.map(e=>e.type==='session.turn'?e.state:null),['completed','completed','completed','completed']);
  const results=h.events.filter(e=>e.type==='timeline.item'&&e.item.type==='assistant_message').map(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'?JSON.parse(e.item.text):null);
  assert.deepEqual(results.map(r=>r.outcome),['ignored','ignored','ignored','processed']);
  await h.c.close();
});

test('1499 code points accepted, 1500 rejected, including astral text and line endings',async()=>{
  const calls:string[]=[];
  const h=await harness(async(text)=>{calls.push(text);return {exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}};});
  const prefix='[작업 통보 / RELAY]\r\nevent_id: boundary\n';
  const raw499=prefix+'한'.repeat(1499-Array.from(prefix).length);
  const raw500=raw499+'글';
  const emoji499=prefix+'😀'.repeat(1499-Array.from(prefix).length);
  await h.send(raw499,'499');await h.send(raw500,'500');await h.send(emoji499,'emoji499');await h.send(emoji499+'😀','emoji500');await h.wait(4);
  assert.deepEqual(calls,[raw499,emoji499]);
  const outcomes=h.events.filter(e=>e.type==='timeline.item'&&e.item.type==='assistant_message').map(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'?JSON.parse(e.item.text):null);
  assert.deepEqual(outcomes.map(r=>[r.outcome,r.characterCount]),[['processed',1499],['rejected',1500],['processed',1499],['rejected',1500]]);
  await h.c.close();
});

test('helper nonzero, uncertain output, thrown failure and independent messages never poison session',async()=>{
  const calls:string[]=[];
  const h=await harness(async(text)=>{
    calls.push(text);
    if(text.endsWith('exit'))return {exitCode:23,stdout:'',stderr:'script failure'};
    if(text.endsWith('uncertain'))return {exitCode:0,stdout:'{}',stderr:'',result:{status:'uncertain'}};
    if(text.endsWith('malformed'))return {exitCode:0,stdout:'not-json',stderr:''};
    if(text.endsWith('throw'))throw new Error('spawn failed');
    if(text.endsWith('duplicate'))return {exitCode:0,stdout:'{}',stderr:'',result:{status:'duplicate',previous:{status:'uncertain'}}};
    return {exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}};
  });
  const cases=['exit','ok1','uncertain','ok2','malformed','ok3','throw','ok4','duplicate','ok5'];
  for(const [i,c] of cases.entries())await h.send('[작업 통보 / RELAY]\nevent_id: '+c,String(i));
  await h.wait(cases.length);
  assert.equal(calls.length,cases.length); // one call per independent event; no automatic retries
  const rows=h.events.filter(e=>e.type==='timeline.item'&&e.item.type==='assistant_message').map(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'?JSON.parse(e.item.text):null);
  assert.deepEqual(rows.map(r=>r.outcome),['failed','processed','uncertain','processed','uncertain','processed','failed','processed','uncertain','processed']);
  assert.ok(!h.events.some(e=>e.type==='session.runtime_failed'||(e.type==='session.turn'&&e.state==='failed')));
  assert.equal(h.events.filter(e=>e.type==='session.turn'&&e.state==='completed').length,cases.length);
  assert.equal(h.events.filter(e=>e.type==='session.prompt_result').length,cases.length);
  await h.c.close();
});

test('sender guide example is a complete notification below 500 code points',async()=>{
  const guide=await readFile(new URL('../SENDER-GUIDE.md',import.meta.url),'utf8');
  const example=/```text\r?\n([\s\S]*?)\r?\n```/.exec(guide)?.[1];
  assert.ok(example);assert.ok(Array.from(example).length<500);
  for(const field of ['[작업 통보 / RELAY]','event_id:','발신 호스트:','발신 agentId:','작업 식별자:','작업명:','작업 상태:','최초 지시 ChatGPT 채팅명:','최초 지시 ChatGPT thread ID:','사용자 조치:','요약:'])assert.ok(example.includes(field));
});

test('configured limits and targets stay fixed until a new provider/runner is created',async()=>{
  const dir=await mkdtemp(join(tmpdir(),'relay-config-snapshot-'));
  const cfg=join(dir,'config.json');
  const live={...(await fixtureConfig()),mode:'Preview',allowSend:false,maxMessageCharacters:1500};
  await writeFile(cfg,JSON.stringify(live));
  const raw='[작업 통보 / RELAY]\nevent_id: snapshot';
  const old=createRunner(cfg);
  const a=await old(raw,new AbortController().signal,env);
  const target='22222222-2222-2222-2222-222222222222';
  await writeFile(cfg,JSON.stringify({...live,destinationThreadId:target,maxMessageCharacters:900}));
  const b=await old(raw,new AbortController().signal,env);
  const c=await createRunner(cfg)(raw,new AbortController().signal,env);
  assert.equal(a.result?.destination,live.destinationThreadId);assert.equal(b.result?.destination,live.destinationThreadId);assert.equal(c.result?.destination,target);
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

test('custom length limit is enforced; default 1500 accepts the observed 981-character input',async()=>{
  const calls:string[]=[];const runner:Runner=async(text)=>{calls.push(text);return {exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}};};
  const prefix='[작업 통보 / RELAY]\n';
  const text=prefix+'한'.repeat(981-Array.from(prefix).length);
  const defaults=await harness(runner);await defaults.send(text,'981');await defaults.wait(1);await defaults.c.close();
  const custom=await harness(runner,900);await custom.send(text,'too-long');await custom.wait(1);await custom.c.close();
  assert.deepEqual(calls,[text]);
  assert.ok(custom.events.some(e=>e.type==='timeline.item'&&e.item.type==='assistant_message'&&JSON.parse(e.item.text).limitExclusive===900));
});

test('persistent session closes, survives a new provider registration and replays without resending',async()=>{
  const root=await mkdtemp(join(tmpdir(),'relay-persistence-'));
  const calls:string[]=[];
  const runner:Runner=async(text)=>{calls.push(text);return {exitCode:0,stdout:'{}',stderr:'',result:{status:'preview'}};};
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
  const raw='[작업 통보 / RELAY]\nevent_id: durable-1\n한글 "원문"';
  await first.connection.send({type:'session.prompt',sessionId:'runtime-1',prompt:{clientMessageId:'first',delivery:'auto',input:{type:'message',content:[{type:'text',text:raw}]}}});
  while(!first.events.some(e=>e.type==='session.turn'&&e.state==='completed'))await new Promise(r=>setTimeout(r,5));
  const history=first.events.filter(e=>e.type==='timeline.item').map(e=>e.type==='timeline.item'?e.item:null);
  await first.connection.send({type:'session.close',sessionId:'runtime-1',requestId:'close'});await first.connection.close();
  const resumed=await connect(); // fresh registration, no native in-memory state
  await resumed.connection.send({type:'session.archive',requestId:'archive',persistence:handle});
  await resumed.connection.send({type:'session.unarchive',requestId:'unarchive',persistence:handle});
  await resumed.connection.send({type:'session.open',requestId:'resume',sessionId:'runtime-2',config,history:'replay',persistence:handle});
  const reopened=resumed.events.find(e=>e.type==='session.opened');assert.ok(reopened?.type==='session.opened');assert.deepEqual(reopened.persistence,handle);
  const replay=resumed.events.filter(e=>e.type==='timeline.item').map(e=>e.type==='timeline.item'?e.item:null);
  assert.deepEqual(replay,history);assert.deepEqual(calls,[raw]); // replay must never execute the helper
  const raw2=raw.replace('durable-1','durable-2');
  await resumed.connection.send({type:'session.prompt',sessionId:'runtime-2',prompt:{clientMessageId:'second',delivery:'auto',input:{type:'message',content:[{type:'text',text:raw2}]}}});
  while(!resumed.events.some(e=>e.type==='session.turn'&&e.state==='completed'))await new Promise(r=>setTimeout(r,5));
  assert.deepEqual(calls,[raw,raw2]);await resumed.connection.close();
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
