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
const paths=Object.fromEntries(['old','added','unselected','state','codex','dsh'].map(k=>[k,path.join(root,k)]));
const executable=process.argv[2]??fileURLToPath(new URL('../dist/CloverTap-Desktop/libexec/CloverTapBridge.exe',import.meta.url));
let child;
try{
  for(const dir of Object.values(paths))await mkdir(dir);
  await mkdir(path.join(paths.codex,'sessions'));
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
  child=spawn(executable,['--port',String(port),'--state-dir',paths.state,'--codex-home',paths.codex],{stdio:'pipe',windowsHide:true,env:{...process.env,DSH_HOME:paths.dsh}});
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
  const tool={id:'deepseek-harness',enabled:true};
  const preview=await call('preview',{tool});
  assert.equal(preview.status,'ready');assert.equal(preview.sessionCount,2);
  const project=preview.projects.find(p=>p.root.toLowerCase()===paths.added.toLowerCase());
  const original=preview.sharedProjects.find(p=>p.root.toLowerCase()===paths.old.toLowerCase());
  assert(project && original);
  const sample=await call('preview',{tool,projectId:project.id});assert(JSON.stringify(sample.sessions).includes('DSH question dsh-share'));
  await assert.rejects(call('configureTool',{tool:{...tool,home:paths.old,projectIds:[project.id]},revision:initial.revision}));
  await assert.rejects(call('configureTool',{tool:{...tool,projectIds:['e'.repeat(24)]},revision:initial.revision}));
  const updated=await call('configureTool',{tool:{...tool,projectIds:[project.id]},revision:initial.revision});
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
  console.log('Passed real desktop source discovery, read-only previews, selected project scope, protection of existing Codex permissions, rejected stale input, service restart, DSH session list and answer.');
}finally{
  if(child){const exited=new Promise(r=>child.once('exit',r));child.stdin.end(JSON.stringify({id:0,op:'quit'})+'\n');if(child.exitCode==null)await exited;}
  if(path.dirname(path.resolve(root))!==path.resolve(tmpdir()) || !path.basename(root).startsWith('clover-discovery-')){
    throw Error('Refusing to clean an unexpected test directory.');
  }
  await rm(root,{recursive:true,force:true});
}
