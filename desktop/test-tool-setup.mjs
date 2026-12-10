import assert from 'node:assert/strict';
import {spawn} from 'node:child_process';
import {mkdtemp,mkdir,writeFile,readFile,rm} from 'node:fs/promises';
import {createServer} from 'node:net';
import {tmpdir} from 'node:os';
import path from 'node:path';
import {createInterface} from 'node:readline';
import {fileURLToPath} from 'node:url';
import {setTimeout as delay} from 'node:timers/promises';
import {dsh} from './test-dsh-fixture.mjs';
import {project as projectRecord} from '../server/projects.ts';

const root=await mkdtemp(path.join(tmpdir(),'clover-discovery-'));
const paths=Object.fromEntries(['old','added','unselected','state','codex','dsh','empty','bin'].map(k=>[k,path.join(root,k)]));
const executable=process.argv[2]??fileURLToPath(new URL('../dist/CloverTap-Desktop/libexec/CloverTapBridge.exe',import.meta.url));
let child;
try{
  for(const dir of Object.values(paths))await mkdir(dir);
  await mkdir(path.join(paths.codex,'sessions'));
  await writeFile(path.join(paths.bin,'dsh.cmd'),'@exit /b 0\r\n');
  await writeFile(path.join(paths.bin,'WorkBuddy.exe'),'');
  for(const key of ['old','added','unselected']){
    const rows=[
      {type:'session_meta',payload:{id:'codex-'+key,cwd:paths[key],source:'vscode'}},
      {type:'event_msg',payload:{type:'task_started',turn_id:'t1'}},
      {type:'event_msg',payload:{type:'user_message',turn_id:'t1',message:'Codex '+key}},
    ];
    await writeFile(path.join(paths.codex,'sessions','rollout-'+key+'.jsonl'),rows.map(r=>JSON.stringify({timestamp:'2026-01-01T00:00:00Z',...r})).join('\n')+'\n');
  }
  await dsh(paths.dsh,paths.added,'dsh-share');await dsh(paths.dsh,paths.unselected,'dsh-private');
  await writeFile(path.join(paths.state,'projects.json'),JSON.stringify({roots:[paths.old]}));
  await writeFile(path.join(paths.state,'tools.json'),JSON.stringify({version:1,tools:[
    {id:'codex',enabled:true},
    {id:'opencode',enabled:false,projectIds:[projectRecord(paths.added).id]},
  ]}));
  const portProbe=createServer();await new Promise(resolve=>portProbe.listen(0,'127.0.0.1',resolve));
  const port=portProbe.address().port;await new Promise(resolve=>portProbe.close(resolve));
  child=spawn(executable,['--port',String(port),'--state-dir',paths.state,'--codex-home',paths.codex],{
    stdio:'pipe',windowsHide:true,env:{...process.env,DSH_HOME:paths.dsh,PATH:paths.bin+path.delimiter+process.env.PATH}});
  child.stderr.resume();
  let sequence=0;const pending=new Map();
  createInterface({input:child.stdout}).on('line',line=>{const response=JSON.parse(line);pending.get(response.id)?.(response);});
  async function call(op,values={}) {
    let timer;const id=++sequence;
    try{
      const response=new Promise((resolve,reject)=>{pending.set(id,resolve);timer=setTimeout(()=>reject(Error('Timed out: '+op)),35000);});
      child.stdin.write(JSON.stringify({id,op,...values})+'\n');const r=await response;if(r.error)throw Error(r.error);return r.data;
    }finally{pending.delete(id);clearTimeout(timer);}
  }
  const initial=await call('init');
  const found=await call('discover');assert.equal(found.tools.find(t=>t.id==='deepseek-harness').status,'found');
  assert.equal(found.tools.filter(t=>t.id==='workbuddy').length,1);
  assert(found.tools.every(t=>t.status==='found'));
  const matching=await call('identifyTool',{folder:paths.bin});
  assert.equal(matching.tools.find(t=>t.id==='workbuddy').status,'found');
  const historical=await call('identifyTool',{folder:path.join(paths.codex,'sessions')});
  assert.equal(historical.tools.find(t=>t.id==='codex').status,'import');
  const tool={id:'deepseek-harness',enabled:true};
  const preview=await call('preview',{tool});
  assert.equal(preview.status,'ready');assert.equal(preview.sessionCount,2);
  const project=preview.projects.find(p=>p.root.toLowerCase()===paths.added.toLowerCase());
  const original=preview.sharedProjects.find(p=>p.root.toLowerCase()===paths.old.toLowerCase());
  assert(project && original);
  const sample=await call('preview',{tool,projectId:project.id});assert(JSON.stringify(sample.sessions).includes('DSH question dsh-share'));
  const revision = {revision:initial.revision,previewToken:sample.previewToken};
  await assert.rejects(call('configureTool',{tool:{...tool,home:paths.old,projectIds:[project.id]},...revision}));
  await assert.rejects(call('configureTool',{tool:{...tool,projectIds:['e'.repeat(24)]},...revision}));
  const updated=await call('configureTool',{tool:{...tool,projectIds:[project.id]},...revision});
  assert.deepEqual(updated.tools.find(t=>t.id==='codex').projectIds,[original.id]);
  assert.deepEqual(updated.tools.find(t=>t.id==='opencode').projectIds,[]);
  assert.deepEqual(updated.tools.find(t=>t.id==='deepseek-harness').projectIds,[project.id]);
  const visibleRoots=JSON.parse(await readFile(path.join(paths.state,'projects.json'),'utf8')).roots.map(p=>p.toLowerCase());
  assert.deepEqual(visibleRoots.sort(),[paths.old,paths.added].map(p=>p.toLowerCase()).sort());
  let sessions=[];
  for(let i=0;i<45;i++){if((await call('info')).running){const result=await call('read',{path:'/v2/sessions'});sessions=result.sessions;if(sessions.length>=2)break;}await delay(300);}
  assert.deepEqual(sessions.map(s=>s.id).sort(),['codex-old','dsh-share']);
  const item=sessions.find(s=>s.tool.id==='deepseek-harness');
  const detail=await call('read',{path:'/v2/sessions/deepseek-harness/'+item.projectId+'/'+item.id});
  assert(JSON.stringify(detail).includes('DSH answer dsh-share'));
  const dynamic={id:'workbuddy',enabled:true,home:paths.empty,projectMode:'discovered'};
  const empty=await call('preview',{tool:dynamic,summaryOnly:true});
  assert.equal(empty.status,'empty');
  const bound=await call('configureTool',{tool:dynamic,revision:updated.revision,autoPreview:true});
  assert.deepEqual(bound.tools.find(t=>t.id==='workbuddy'),dynamic);
  assert.deepEqual(bound.tools.find(t=>t.id==='deepseek-harness').projectIds,[project.id]);
  const rootsAfterBinding=JSON.parse(await readFile(path.join(paths.state,'projects.json'),'utf8')).roots.map(p=>p.toLowerCase());
  assert.deepEqual(rootsAfterBinding.sort(),visibleRoots);
  await assert.rejects(call('configureTool',{tool:dynamic,revision:bound.revision,autoPreview:true}));
  const removed=await call('tools',{tool:null,tools:bound.tools.filter(t=>t.id!=='opencode'),revision:bound.revision});
  const inactive={id:'opencode',enabled:true,url:'http://127.0.0.1:1',projectMode:'discovered'};
  const deferred=await call('configureTool',{tool:inactive,revision:removed.revision,autoPreview:true});
  assert.equal(deferred.bindingPending,true);
  assert.deepEqual(deferred.tools.find(t=>t.id==='opencode'),inactive);
  assert.deepEqual(deferred.tools.find(t=>t.id==='deepseek-harness').projectIds,[project.id]);
  console.log('Passed Windows catalog, directory recognition, read-only previews, legacy selected scope, one-click zero-session binding, deferred OpenCode, preserved permissions and DSH history.');
}finally{
  if(child){const exited=new Promise(r=>child.once('exit',r));child.stdin.end(JSON.stringify({id:0,op:'quit'})+'\n');if(child.exitCode==null)await exited;}
  if(path.dirname(path.resolve(root))!==path.resolve(tmpdir()) || !path.basename(root).startsWith('clover-discovery-')){
    throw Error('Refusing to clean an unexpected test directory.');
  }
  await rm(root,{recursive:true,force:true});
}
