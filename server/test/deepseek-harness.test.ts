import assert from 'node:assert/strict';
import { createHash } from 'node:crypto';
import { appendFile, mkdir, mkdtemp, realpath, rename, rm, symlink, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import test from 'node:test';
import { constants, zstdCompressSync } from 'node:zlib';
import sharp from 'sharp';
import { DeepSeekHarnessSessions, HARNESS_UNGROUPED_ID, discoverDeepSeekGroups, discoverDeepSeekProjects } from '../deepseek-harness.ts';
import { project } from '../projects.ts';

const start = Date.parse('2026-10-21T04:00:00Z');
const frame = (rows: unknown[]) => zstdCompressSync(Buffer.from(rows.map(r => JSON.stringify(r)+'\n').join('')),
  { params: { [constants.ZSTD_c_checksumFlag]: 1 } });
const line = (type: string, seq: number, data: object, surfaceOp?: unknown) =>
  ({ type, seq, time: start + seq * 10, data, ...(surfaceOp === undefined ? {} : {surfaceOp}) });
const user = (seq: number, text: string, kind = 'user', surface: unknown = 'append') => line('user/message', seq, {
  id: 'msg-'+seq, role: 'user', source: { kind }, content: [{ type: 'text', text }]
}, surface);
const answer = (seq: number, turn: number, text: string, model = 'deepseek-v4', surface: unknown = 'append') =>
  line('assistant/message', seq, { turn, step: 1, message: { id: 'msg-'+seq, role:'assistant', source:{kind:'model',model},
    content:[{type:'reasoning',text:'hidden reasoning'}, {type:'text',text}, {type:'tool-call',name:'secret-tool',arguments:'secret args'}] },
    stream: {private:'hidden stream'} }, surface);
const head = (id: string, cwd: string, version: number, extra = {}) =>
  ({ type:'session',version,id,cwd,createdAt:start,delegationDepth:0,isSeeded:false,agentPreset:'default',...extra });

async function fixture(t: test.TestContext) {
  const base = await realpath(await mkdtemp(path.join(tmpdir(), 'clovertap-dsh-')));
  t.after(() => rm(base, { recursive: true, force: true }));
  const home=path.join(base,'home'), shared=path.join(base,'shared'), outside=path.join(base,'unshared');
  await Promise.all([mkdir(home),mkdir(shared),mkdir(outside)]);
  async function write(id: string, cwd: string, rows: unknown[], version = 4, raw = false, extra = {}) {
    const dir=path.join(home,'sessions','bucket',id);
    await mkdir(dir,{recursive:true});
    const file=path.join(dir,'session'+(version?'.v'+version:'')+'.jsonl'+(raw?'':'.zstd'));
    const header=head(id,cwd,version,extra);
    await writeFile(file,raw ? [header,...rows].map(x=>JSON.stringify(x)+'\n').join('') : Buffer.concat([frame([header]),frame(rows)]));
    return file;
  }
  return {home,shared,outside,write};
}

test('reads real multi-frame generations, exposes only human transcript and explicit turn outcomes',async t=>{
  const f=await fixture(t);
  const p=project(f.shared), id='shared-session', child=path.join(f.shared,'nested');
  await mkdir(child);
  await f.write(id,child,[line('turn/start',1,{turn:1}),user(2,'obsolete')],3);
  const rows: object[]=[
    line('turn/start',0,{turn:1}),user(1,'human question'),
    user(2,'hidden instruction','agent-instructions'),user(3,'hidden replay','user',{type:'replace'}),
    line('system/message',4,{message:{content:'hidden prompt'}}),
    line('request/context',5,{model:'user-reported-model',header:'hidden system'}),
    answer(6,1,'public answer'),answer(7,1,'hidden replacement','unseen-model',{type:'replace'}),
    line('assistant/chunk',8,{chunk:'hidden chunk'}),line('tool/result',9,{message:'hidden output'}),
    line('turn/end',10,{turn:1,reason:{kind:'completed'}}),
    line('session/title',11,{title:'Synthetic title'}),line('turn/start',12,{turn:2}),user(13,'pending'),
  ];
  const file=await f.write(id,child,rows);
  await f.write('private',f.outside,[line('turn/start',0,{turn:0}),user(1,'outside')]);
  await f.write('subagent',child,rows,4,false,{origin:'subagent',parentSession:id,delegationDepth:1});
  const a=new DeepSeekHarnessSessions(f.home,[p]);
  assert.equal(a.status,'indexing');await a.refresh();assert.equal(a.status,'ready');
  assert.deepEqual(a.list().map(x=>x.id),[id]);
  assert.equal(a.list()[0].modelId,'user-reported-model');
  assert.equal(a.list()[0].actualModelId,'deepseek-v4');
  assert.equal(a.list()[0].status,'lastRunning');
  const first=await a.detail(p.id,id);assert.ok(first);
  assert.deepEqual(first.turns.map(x=>x.messages.map(m=>m.text)),[['human question','public answer'],['pending']]);
  assert.deepEqual(first.turns.map(x=>x.status),['completed','lastRunning']);
  assert.equal(first.turns[1].modelId,undefined);
  assert.equal(first.turns[0].messages.at(-1)?.phase,'final');
  assert.doesNotMatch(JSON.stringify(first),/hidden|obsolete|secret/);
  assert.equal((await a.directory(p.id,id))?.turns.at(-1)?.first,'human question');
  assert.equal(await a.detail(p.id,'private'),undefined);
  assert.deepEqual(new Set(await discoverDeepSeekProjects(f.home)),new Set([child,f.outside]));
  const done=frame([line('turn/end',14,{turn:2,reason:{kind:'error',error:{message:'secret error'}}})]);
  await appendFile(file,done.subarray(0,-1));await a.refresh();
  assert.equal((await a.activity(p.id,id))?.turns.at(-1)?.status,'lastRunning','torn checksum is not a committed completion');
  await appendFile(file,done.subarray(-1));await a.refresh();
  const delta=await a.detail(p.id,id,{after:first.epoch+'.'+first.revision});assert.ok(delta);
  assert.equal(delta.reset,false);assert.deepEqual(delta.turns.map(x=>x.status),['failed']);
  assert.deepEqual(Object.keys((await a.activity(p.id,id))!.turns[0]).sort(),['id','order','status','updatedAt']);
  assert.equal((await a.detail(p.id,id,{after:delta.epoch+'.'+delta.revision}))?.turns.length,0);
});

test('paginates raw and compressed logs; never falls back to an unsupported newer generation',async t=>{
  const f=await fixture(t), p=project(f.shared), a=new DeepSeekHarnessSessions(f.home,[p]);
  const rows=Array.from({length:32},(_,n)=>[line('turn/start',n*3,{turn:n}),user(n*3+1,'question '+n),
    line('turn/end',n*3+2,{turn:n,reason:{kind:n===31?'interrupted':'completed'}})]).flat();
  const raw=await f.write('raw',f.shared,rows,0,true);
  await a.refresh();
  const page=await a.detail(p.id,'raw');assert.ok(page);
  assert.equal(page.turns.length,12);assert.equal(page.turns[0].id,'turn-20');assert.equal(page.hasEarlier,true);
  assert.equal((await a.detail(p.id,'raw',{before:'turn-20'}))?.turns[0].id,'turn-8');
  assert.equal((await a.detail(p.id,'raw',{around:'turn-17'}))?.turns.at(-1)?.id,'turn-17');
  assert.deepEqual((await a.directory(p.id,'raw'))?.next,7);
  await writeFile(path.join(path.dirname(raw),'session.v99.jsonl'),JSON.stringify(head('raw',f.shared,99))+'\n');
  assert.equal(await a.activity(p.id,'raw'),undefined);await a.refresh();assert.deepEqual(a.list(),[]);
  const missing=new DeepSeekHarnessSessions(path.join(f.home,'missing'),[p]);
  await missing.refresh();assert.equal(missing.status,'unavailable');
  assert.deepEqual(await discoverDeepSeekProjects(path.join(f.home,'missing')),[]);
});

test('its attachment object store is scoped by transcript, authenticated by content hash, and blocks external links',async t=>{
  const f=await fixture(t), p=project(f.shared), id='with-photo';
  const png=await sharp({create:{width:4,height:4,channels:3,background:'#42715f'}}).png().toBuffer();
  const hash=createHash('sha256').update(png).digest('hex');
  const root=path.join(f.home,'attachments','v1','objects',hash.slice(0,2)), filename=path.join(root,hash);
  await mkdir(root,{recursive:true});await writeFile(filename,png);
  const rows=[line('turn/start',0,{turn:0}),line('user/message',1,{role:'user',source:{kind:'user'},
    content:[{type:'image',attachment:{attachmentId:'sha256:'+hash,mediaType:'image/png',bytes:png.length,name:'ignored-path'}}]},'append')];
  await f.write(id,f.shared,rows);await f.write('other',f.shared,[line('turn/start',0,{turn:0})]);
  const a=new DeepSeekHarnessSessions(f.home,[p]);await a.refresh();
  const first=(await a.detail(p.id,id))!.turns[0].messages[0].content![0];
  assert.ok(first.type==='image'&&first.available);
  assert.equal((await a.attachment(p.id,id,first.id,false))?.type,'image/webp');
  assert.deepEqual((await a.attachment(p.id,id,first.id,true))?.buffer,png);
  assert.equal(await a.attachment(p.id,'other',first.id,true),undefined);
  assert.equal(await a.attachment(p.id,id,'../../arbitrary',true),undefined);
  await writeFile(filename,Buffer.from('wrong hash'));assert.equal(await a.attachment(p.id,id,first.id,true),undefined);
  const hiddenBucket=path.join(f.outside,'objects');
  await rename(root,hiddenBucket);await symlink(hiddenBucket,root,process.platform==='win32'?'junction':'dir');
  assert.equal(await a.attachment(p.id,id,first.id,true),undefined);
  const pic=(await a.detail(p.id,id))!.turns[0].messages[0].content![0];
  assert.ok(pic.type==='image'&&!pic.available);
});

test('an explicitly reported unfamiliar model clears an earlier family on that turn', async t => {
  const f=await fixture(t), p=project(f.shared), id='routed';
  await f.write(id,f.shared,[line('turn/start',0,{turn:1}),
    line('request/context',1,{model:'deepseek-v4'}),answer(2,1,'public','local-router-beta'),
    line('request/context',3,{model:' '})]);
  const a=new DeepSeekHarnessSessions(f.home,[p]); await a.refresh();
  const turn=(await a.detail(p.id,id))?.turns[0];
  assert.equal(turn?.modelId,'local-router-beta');
  assert.equal(turn?.modelFamily,undefined);
  assert.equal(a.list()[0].modelId,'deepseek-v4');
  assert.equal(a.list()[0].actualModelId,'local-router-beta');
  assert.equal(a.list()[0].modelSource,'selected');
});

test('registered desktop groups replay historical workspace and ungrouped journals only under their own grants', async t => {
  const f=await fixture(t), offline=path.join(f.shared,'detached-drive','project'), stray=path.join(f.outside,'old-chat');
  const dir=path.join(f.home,'storages'); await mkdir(dir);
  const file=path.join(dir,'workspace.json');
  const table = {registered:{path:offline,title:'Display project',sessionIds:['chat','blank','archived','sub','forged']},
    active:{path:f.shared,title:'Current project',sessionIds:[]}};
  const write=async (archived:string[])=>writeFile(file,JSON.stringify({unit:{name:'workspace',version:2},
    global:{workspaceIds:['registered','active'],archivedSessionIds:archived},tables:{workspaces:table}}));
  await write(['archived']);
  const records=[line('turn/start',1,{turn:17}),user(2,'public query'),answer(3,17,'public response'),
    line('turn/end',4,{turn:17,reason:{kind:'completed'}}),line('session/title',5,{title:'Initial title'}),
    line('session/title',6,{title:'新会话'})];
  await f.write('chat',offline,records,0); await f.write('blank',offline,[],3);
  await f.write('archived',offline,records); await f.write('sub',offline,records,4,false,{origin:'subagent',delegationDepth:1});
  await f.write('forged',stray,records); await f.write('out',stray,records);
  await f.write('unassigned-in-same-directory',f.shared,records);
  const groups=await discoverDeepSeekGroups(f.home);
  assert.deepEqual(groups.map(g=>[g.id,g.kind]),[[project(offline).id,'workspace'],[project(f.shared).id,'workspace'],[HARNESS_UNGROUPED_ID,'ungrouped']]);
  const adapter=new DeepSeekHarnessSessions(f.home,groups,{registryGroups:true});await adapter.refresh();
  assert.equal(adapter.status,'ready');
  const visible=adapter.list();
  assert.deepEqual(visible.map(r=>r.id).sort(),['blank','chat','out','unassigned-in-same-directory']);
  const chat=visible.find(r=>r.id==='chat')!;
  assert.equal(chat.title,'新会话');assert.equal(chat.titleKind,undefined);assert.equal(chat.project,'Display project');
  assert.equal(chat.updatedAt,new Date(start+20).toISOString());
  assert.equal(visible.find(r=>r.id==='blank')?.title,'新会话');
  assert.equal(visible.find(r=>r.id==='blank')?.titleKind,'new');
  assert.equal(visible.find(r=>r.id==='out')?.projectId,HARNESS_UNGROUPED_ID);
  assert.deepEqual((await adapter.detail(chat.projectId,'chat'))?.turns[0].messages.map(m=>m.text),['public query','public response']);
  assert.equal(await adapter.detail(HARNESS_UNGROUPED_ID,'chat'),undefined);
  const restricted=new DeepSeekHarnessSessions(f.home,[groups[2]],{registryGroups:true});await restricted.refresh();
  assert.deepEqual(restricted.list().map(r=>r.id).sort(),['out','unassigned-in-same-directory']);
  const physical=new DeepSeekHarnessSessions(f.home,[project(f.shared),groups[2]]);await physical.refresh();
  assert.deepEqual(physical.list().map(r=>r.id),['unassigned-in-same-directory']);
  await write(['chat','archived']);
  assert.equal(await adapter.detail(chat.projectId,'chat'),undefined,'a recent archive outranks the cached index/body');
  assert.equal(await adapter.activity(chat.projectId,'chat'),undefined);
  await writeFile(file,'{'); await adapter.refresh();assert.equal(adapter.status,'unavailable');
  assert.deepEqual(adapter.list(),[]);
});

test('an empty registered group and the ungrouped account stay selectable before the first conversation exists',async t=>{
  const f=await fixture(t);await mkdir(path.join(f.home,'sessions'));await mkdir(path.join(f.home,'storages'));
  await writeFile(path.join(f.home,'storages','workspace.json'),JSON.stringify({global:{workspaceIds:['one']},
    tables:{workspaces:{one:{path:f.shared,title:'Named workspace',sessionIds:[]}}}}));
  const groups=await discoverDeepSeekGroups(f.home);
  assert.deepEqual(groups.map(g=>g.name),['Named workspace','未分组']);
  const a=new DeepSeekHarnessSessions(f.home,[groups[1]],{registryGroups:true});
  await a.refresh();assert.deepEqual(a.list(),[]);
  await f.write('new-chat',f.shared,[line('turn/start',0,{turn:1}),user(1,'First message')]);
  await a.refresh();assert.equal(a.list()[0]?.projectId,HARNESS_UNGROUPED_ID);
});

test('rechecks canonical session and workspace paths; skips inherited and nested private prefixes',async t=>{
  const f=await fixture(t), p=project(f.shared), id='fork';
  const nested=path.join(f.shared,'nested');await mkdir(nested);
  const inherited=[line('turn/start',0,{turn:0}),user(1,'inherited private'),line('session/end-seed',2,{inherited:true}),
    line('turn/start',3,{turn:1}),user(4,'nested inherited'),line('session/end-seed',5,{inherited:true}),
    line('turn/start',6,{turn:2}),user(7,'own public')];
  const file=await f.write(id,nested,inherited,4,false,{parentSession:'parent',isSeeded:true,origin:'fork'});
  const a=new DeepSeekHarnessSessions(f.home,[p]);await a.refresh();
  const info=await a.detail(p.id,id);assert.deepEqual(info?.turns.map(x=>x.messages[0].text),['own public']);
  await rm(nested,{recursive:true});await symlink(f.outside,nested,process.platform==='win32'?'junction':'dir');
  assert.equal(await a.detail(p.id,id),undefined);
  await a.refresh();assert.deepEqual(a.list(),[]);assert.deepEqual(await discoverDeepSeekProjects(f.home),[]);
  await rm(nested);await mkdir(nested);
  const sessionDir=path.dirname(file), external=path.join(f.outside,'data');
  await rename(sessionDir,external);await symlink(external,sessionDir,process.platform==='win32'?'junction':'dir');
  await a.refresh();assert.deepEqual(a.list(),[]);
});
