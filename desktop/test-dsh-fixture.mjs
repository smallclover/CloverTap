import {mkdir,writeFile} from 'node:fs/promises';
import path from 'node:path';
import {pathToFileURL} from 'node:url';
import {zstdCompressSync} from 'node:zlib';

export async function dsh(home,project,key) {
  const folder=path.join(home,'sessions','fixture-bucket',key);
  await mkdir(folder,{recursive:true});
  const now=Date.now();
  const header={type:'session',version:4,id:key,cwd:project,createdAt:now,isSeeded:false,delegationDepth:0,agentPreset:'default'};
  const events=[
    ['turn/start',{turn:1}],
    ['user/message',{role:'user',id:'q',source:{kind:'user'},content:[{type:'text',text:'DSH question '+key}]}],
    ['assistant/message',{turn:1,step:1,message:{id:'a',role:'assistant',source:{kind:'model',model:'deepseek-test'},content:[{type:'text',text:'DSH answer '+key}]}}],
    ['turn/end',{turn:1,reason:{kind:'completed'}}],
  ];
  const rows=[header,...events.map(([type,data],i)=>({type,data,seq:i+1,time:now+i+1,surfaceOp:'append'}))];
  await writeFile(path.join(folder,'session.v4.jsonl.zstd'),Buffer.concat(rows.map(v=>zstdCompressSync(Buffer.from(JSON.stringify(v)+'\n')))));
}

if (process.argv[1] && pathToFileURL(process.argv[1]).href === import.meta.url) {
  const [home,project,id]=process.argv.slice(2);
  if(!home || !project || !id)throw Error('Supply target home, project directory and fixture id.');
  await dsh(home,project,id);
}