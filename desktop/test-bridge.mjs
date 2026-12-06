import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {mkdtemp, mkdir, readFile, readdir, rm} from 'node:fs/promises';
import {createServer} from 'node:http';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {createInterface} from 'node:readline';
import {fileURLToPath} from 'node:url';
import {setTimeout as delay} from 'node:timers/promises';

const root = await mkdtemp(path.join(tmpdir(),'clovertap-bridge-'));
let child;
const api=createServer((req,res)=>{
  if(req.headers.authorization!=='Basic '+Buffer.from('fixture:local-test').toString('base64')) {res.writeHead(401).end();return;}
  res.writeHead(200,{'content-type':'application/json'});
  res.end(JSON.stringify({data:req.url.startsWith('/api/session/active')?{}:[], cursor:{next:null}}));
});
async function listen(server){await new Promise(resolve=>server.listen(0,'127.0.0.1',resolve));return server.address().port;}
try{
  const probe=createServer();const port=await listen(probe);await new Promise(done=>probe.close(done));
  const apiPort=await listen(api);
  const executable=process.argv[2]??fileURLToPath(new URL('../dist/CloverTap-Desktop/libexec/CloverTapBridge.exe',import.meta.url));
  const state=path.join(root,'state'), codex=path.join(root,'codex');await mkdir(codex);
  child=spawn(executable,['--state-dir',state,'--port',String(port),'--codex-home',codex],{stdio:['pipe','pipe','pipe'],windowsHide:true});
  child.stderr.resume();
  let seq=0;const pending=new Map();
  createInterface({input:child.stdout}).on('line',line=>{const r=JSON.parse(line);pending.get(r.id)?.(r);});
  const call=async (op,fields={})=>{
    const id=++seq;
    let timer;
    try{
      const reply=new Promise((resolve,reject)=>{pending.set(id,resolve);timer=setTimeout(()=>reject(Error('bridge request timeout: '+op)),17000);});
      child.stdin.write(JSON.stringify({id,op,...fields})+'\n');
      const result=await reply;if(result.error)throw Error(result.error);return result.data;
    }finally{clearTimeout(timer);pending.delete(id);}
  };
  async function ready(){
    for(let i=0;i<45;i++){const s=await call('info');if(s.running)return s;if(s.fault)throw Error(s.fault);await delay(350);}
    throw Error('Service did not listen.');
  }
  const initial=await call('init');assert.deepEqual(initial.tools,[{id:'codex',enabled:true}]);
  await ready();
  await assert.rejects(call('relay',{url:'http://relay.example.test/'}));
  await assert.rejects(call('relay',{url:'https://relay.example.test/path'}));
  assert.deepEqual(await call('listPhones'), {phones:[]});
  const status=await call('read',{path:'/v2/tool-status'});
  assert.equal(status.device.tools[0].id,'codex');
  assert.equal(status.sessions,undefined);
  assert.deepEqual(await call('revokePhones'), {phones:[]});
  assert.deepEqual(await call('unbindPhones'), {phones:[]});
  assert.equal((await call('testRelay',{url:'https://example.invalid/'})).ok,false);
  const connected = await ready();
  assert.equal(Array.isArray(connected.lanUrls), true);
  assert.ok(connected.lanUrls.every(url => !url.includes('127.0.0.1')));
  await assert.rejects(call('channel',{channel:'lan',enabled:false}));
  await assert.rejects(call('lan',{ip:'127.0.0.1'}));
  const device=await call('read',{path:'/v2/sessions'});assert.equal(device.device.tools[0].id,'codex');
  assert.deepEqual(device.sessions,[]);
  assert.equal(await call('test',{tool:'codex'}),'empty');
  await assert.rejects(call('test',{tool:'opencode',url:'https://example.invalid'}));
  const url='http://127.0.0.1:'+apiPort;
  assert.equal(await call('test',{tool:'opencode',url}),'auth');
  const auth={username:'fixture',password:'local-test',url};
  assert.equal(await call('test',{tool:'opencode',url,auth}),'empty');
  const tools=[{id:'codex',enabled:false},{id:'opencode',url,enabled:true}];
  const configured=await call('tools',{revision:initial.revision,tools,auth});
  assert.equal(await call('test',{tool:'opencode',url}),'empty');
  await ready();
  assert.deepEqual((await call('read',{path:'/v2/device'})).device.tools.map(i=>i.id),['opencode']);
  const raw=await readFile(path.join(state,'tools.json'),'utf8');assert(!raw.includes(auth.password));assert.deepEqual(JSON.parse(raw).tools,tools);
  const credential=(await readdir(state)).find(f=>f.startsWith('desktop-opencode-'));assert(credential);
  assert(!(await readFile(path.join(state,credential)).then(b=>b.includes(Buffer.from(auth.password)))));
  await assert.rejects(call('tools',{revision:initial.revision,tools:[]}));
  await call('tools',{revision:configured.revision,tools:[]});
  await ready();assert.deepEqual((await call('read',{path:'/v2/device'})).device.tools,[]);
  await call('stop');
  assert.equal((await call('info')).running,false);
  assert.equal((await call('relay',{url:'https://relay.example.test:8443'})).relayUrl,'https://relay.example.test:8443/');
  assert.equal((await call('refresh')).relayUrl,'https://relay.example.test:8443/');
  assert.equal((await call('relay',{url:''})).relayUrl,'');
  console.log('Passed isolated legacy config, owned service, read, source probes, loopback enforcement, DPAPI, optimistic config conflict, live service restart and removal.');
}finally{
  if(child){const exited=new Promise(done=>child.once('exit',done));child.stdin.end(JSON.stringify({id:0,op:'quit'})+'\n');if(child.exitCode===null)await exited;}
  await new Promise(done=>api.close(done));
  await rm(root,{recursive:true,force:true});
}
