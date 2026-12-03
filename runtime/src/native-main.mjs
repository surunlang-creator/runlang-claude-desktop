export function createNativeMain(electron,base){
 const req=process.mainModule.require.bind(process.mainModule),fs=req('fs'),path=req('path'),crypto=req('crypto');
 const temp=fs.mkdtempSync(path.join(req('os').tmpdir(),'claude-baili-media-'));
 const child=req('child_process').spawn(path.join(base,'../dist/ClaudeMedia'),[],{stdio:['pipe','pipe','pipe']});
 let disposed=false,buffer='',lastNativeAction=0;const windows=new Map(),inflight=new Set(),outbox=new Map(),delivering=new Set(),ids=new Map(),files=new Map();
 function send(m){if(!disposed&&!child.stdin.destroyed)child.stdin.write(JSON.stringify(m)+'\n')}
 function deliver(w,m){if(!w||w.isDestroyed())return;let list=outbox.get(w.id);if(!list){list=new Map();outbox.set(w.id,list)}list.set(m.id+':'+m.event,m);}
 function reset(w){for(const id of ids.get(w.id)||[])send({id,op:'dispose'});ids.delete(w.id);outbox.delete(w.id);}
 child.stdout.on('data',chunk=>{buffer+=chunk.toString();let end;while((end=buffer.indexOf('\n'))>=0){const line=buffer.slice(0,end);buffer=buffer.slice(end+1);try{const m=JSON.parse(line),colon=m.id.indexOf(':'),wid=Number(m.id.slice(0,colon));m.id=m.id.slice(colon+1);deliver(windows.get(wid),m)}catch{}}});
 let lastError='';child.stderr.on('data',b=>{lastError=b.toString().slice(-400)});child.on('error',e=>{lastError=e.message});
 child.on('exit',code=>{if(!disposed){lastError='Native media exited '+code;for(const[wid,list]of ids)for(const id of list)deliver(windows.get(wid),{id:id.split(':')[1],event:'error',error:lastError})}});
 async function poll(w){if(disposed||w.isDestroyed()||inflight.has(w.id))return;inflight.add(w.id);try{const commands=await w.executeJavaScript('window.__cbMedia?.drain()||[]',false);for(const c of commands){
 if(['replay-native-intro','intro-sound','intro-subtitles'].includes(c.op)){
  if(Date.now()-lastNativeAction<250)continue;lastNativeAction=Date.now();
  const args=c.op==='replay-native-intro'?['--replay']:[c.op==='intro-sound'?'--intro-sound':'--intro-subtitles',c.value===true?'on':'off'];
  const helper=path.resolve(base,'../../../MacOS/ClaudeBootAnimation');const command=req('child_process').spawn(helper,args,{stdio:'ignore'});command.on('error',e=>{lastError=e.message});command.unref();continue;
 }
 if(!/^media-\d+$/.test(c.id))continue;const id=w.id+':'+c.id;let owned=ids.get(w.id);if(!owned){owned=new Set();ids.set(w.id,owned)}owned.add(id);if(c.op==='dispose'){send({id,op:'dispose'});owned.delete(id);continue;}if(c.op==='load'){
 if(typeof c.source==='string'&&c.source.startsWith('baili-local:')){
  const idName=c.source.split('?')[0].slice('baili-local:'.length),localRoot=path.resolve(base,'../..');
  const choices={intro:path.join(localRoot,'intro.mp4'),loop:path.join(localRoot,'loop.mp4'),entry:path.resolve(base,'../assets/runtime/handoff.mp4'),'wynne-loop':path.resolve(base,'../assets/wynneceles/loop.mp4')};
  let filename=choices[idName];if(!filename){deliver(w,{id:c.id,event:'error',error:'Unknown built-in media'});continue;}
  if(idName==='intro'||idName==='loop'){
   const folder=path.join(req('os').homedir(),'Library/Application Support/ClaudeBootAnimation');let prefs={};for(const n of ['streamlight.json','config.json'])try{prefs=JSON.parse(fs.readFileSync(path.join(folder,n),'utf8'));break}catch{}
   const selected=prefs[idName],shared=path.join(req('os').homedir(),'Library/Application Support/BailiGlow136/Media',idName);
   if(typeof selected==='string'&&selected===path.basename(selected)&&!selected.startsWith('.')&&/\.(mp4|mov|m4v)$/i.test(selected)){const candidate=path.join(shared,selected);try{const st=fs.lstatSync(candidate);if(st.isFile()&&!st.isSymbolicLink())filename=candidate}catch{}}
  }
  try{if(!fs.statSync(filename).isFile())throw Error('missing');send({id,op:'load',path:filename,video:!!c.video});}catch{deliver(w,{id:c.id,event:'error',error:'插件内置影片缺失'})}
  continue;
 }
 const m=/^data:((?:audio|video)\/[\w.+-]+);base64,([A-Za-z0-9+/=\r\n]+)$/.exec(c.source||'');if(!m||m[2].length>180*1024*1024){deliver(w,{id:c.id,event:'error',error:'仅接受不超过128MB的本地音视频'});continue;}const bytes=Buffer.from(m[2],'base64'),hash=crypto.createHash('sha256').update(bytes).digest('hex');let filename=files.get(hash);if(!filename){const ext=({'video/mp4':'.mp4','video/quicktime':'.mov','video/webm':'.webm','audio/mpeg':'.mp3','audio/mp3':'.mp3','audio/mp4':'.m4a','audio/x-m4a':'.m4a','audio/wav':'.wav','audio/x-wav':'.wav','audio/aac':'.aac','audio/flac':'.flac','audio/ogg':'.ogg'})[m[1]]||'.media';filename=path.join(temp,hash+ext);fs.writeFileSync(filename,bytes,{mode:0o600});files.set(hash,filename)}send({id,op:'load',path:filename,video:!!c.video});}else if(['play','pause','seek','volume','muted','loop'].includes(c.op))send({id,op:c.op,value:c.value});}}catch(e){lastError=e.message}finally{inflight.delete(w.id)}}
 const timer=setInterval(()=>{for(const w of windows.values())poll(w)},100);timer.unref();
 const frames=setInterval(()=>{for(const[wid,items]of outbox){const w=windows.get(wid);if(!items.size||delivering.has(wid)||!w||w.isDestroyed())continue;const messages=[...items.values()];items.clear();delivering.add(wid);void w.executeJavaScript('window.__cbMedia?.receive('+JSON.stringify(messages)+');true',false).catch(()=>{}).finally(()=>delivering.delete(wid));}},33);frames.unref();
 return {track:w=>windows.set(w.id,w),reset,untrack(w){reset(w);windows.delete(w.id)},status:()=>({native:true,pid:child.pid,channels:[...ids.values()].reduce((n,s)=>n+s.size,0),files:files.size,lastError}),dispose(){if(disposed)return;disposed=true;clearInterval(timer);clearInterval(frames);child.stdin.end();child.kill();windows.clear();outbox.clear();fs.rmSync(temp,{recursive:true,force:true});}};
}
