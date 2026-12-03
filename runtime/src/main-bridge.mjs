export function mountMainBridge(payloadPath,createNativeMain){
 const req=process.mainModule.require.bind(process.mainModule),electron=req('electron'),fs=req('fs');
 globalThis.__claudeBailiMain?.dispose();
 const native=createNativeMain(electron,req('path').join(req('path').dirname(payloadPath),'../src'));const source=fs.readFileSync(payloadPath,'utf8');let disposed=false;const tracked=new Map(),results=new Map(),pending=new Map();const forced=new Set(electron.webContents.getAllWebContents().filter(eligible).map(w=>w.id));
 function eligible(w){try{const u=new URL(w.getURL());return !w.isDestroyed()&&u.protocol==='app:'&&u.hostname==='localhost'&&(u.pathname==='/new'||(u.pathname.startsWith('/chat/')||u.pathname.startsWith('/cowork/'))||u.pathname.startsWith('/project/'))}catch{return false}}
 async function performMount(w){if(disposed||!eligible(w))return;try{let exists=await w.executeJavaScript('Boolean(window.__claudeBaili)',false);if(forced.delete(w.id)&&exists){await w.executeJavaScript('window.__claudeBaili?.dispose();true',false);exists=false;}if(disposed||w.isDestroyed()||!eligible(w))return;if(!exists){native.track(w);native.reset(w);const r=await w.executeJavaScript(source,false);results.set(w.id,r);}else results.set(w.id,{installed:true,already:true});}catch(e){results.set(w.id,{installed:false,error:e.message});}}
 function mount(w){if(pending.has(w.id))return pending.get(w.id);const p=performMount(w).finally(()=>pending.delete(w.id));pending.set(w.id,p);return p;}
 function track(w){if(tracked.has(w.id))return;const done=()=>void mount(w),destroy=()=>{native.untrack(w);tracked.delete(w.id);results.delete(w.id)};w.on('did-finish-load',done);w.on('did-navigate-in-page',done);w.once('destroyed',destroy);tracked.set(w.id,{w,done,destroy});void mount(w);}
 const created=(_,w)=>track(w);electron.app.on('web-contents-created',created);
 const stateDir=req('path').join(req('os').homedir(),'Library/Application Support/ClaudeBootAnimation');fs.mkdirSync(stateDir,{recursive:true});const stateFile=req('path').join(stateDir,'glow-state.json');let beatBusy=false,lastPrefs='';
 const heartbeat=setInterval(async()=>{if(disposed||beatBusy)return;beatBusy=true;try{
  let prefs={};for(const n of ['streamlight.json','config.json'])try{prefs=JSON.parse(fs.readFileSync(req('path').join(stateDir,n),'utf8'));break}catch{}
  const selected={loop:prefs.loop||null,loopBackground:prefs.loopBackground!==false,residualAlpha:Number(prefs.residualAlpha)||.22,introVolume:Number.isFinite(prefs.introVolume)?prefs.introVolume:1,showSubtitles:prefs.showSubtitles!==false},sig=JSON.stringify(selected);const changes=sig!==lastPrefs;lastPrefs=sig;
  const states=await Promise.all([...tracked.values()].filter(x=>eligible(x.w)).map(async({w})=>{if(changes)await w.executeJavaScript('window.__claudeBaili?.applyNativePrefs('+JSON.stringify(selected)+');true',false);return w.executeJavaScript('window.__claudeBaili?.status()',false)}));
  if(disposed)return;const mounted=states.some(s=>s?.composers>0),ready=states.some(s=>s?.background?.videoReady>=2),visible=states.some(s=>s?.background?.visible);
  const data={composerSurfaces:states.flatMap(s=>s?.composerSurfaces||[]),version:'2.3.1',bridgeActive:true,pid:process.pid,at:Date.now(),mounted,backgroundReady:ready,backgroundVisible:visible};const tempFile=stateFile+'.tmp';fs.writeFileSync(tempFile,JSON.stringify(data),{mode:0o600});fs.renameSync(tempFile,stateFile);
 }catch{}finally{beatBusy=false}},500);heartbeat.unref();
 const api={version:'2.3.1',status:()=>({version:api.version,tracked:tracked.size,media:native.status(),results:[...results].map(([id,r])=>({id,...r}))}),dispose(){if(disposed)return;disposed=true;clearInterval(heartbeat);try{fs.unlinkSync(stateFile)}catch{};electron.app.removeListener('web-contents-created',created);electron.app.removeListener('before-quit',onQuit);for(const{w,done,destroy}of tracked.values()){if(!w.isDestroyed()){w.removeListener('did-finish-load',done);w.removeListener('did-navigate-in-page',done);w.removeListener('destroyed',destroy);if(eligible(w))void w.executeJavaScript('window.__claudeBaili?.dispose();true',false).catch(()=>{});}}native.dispose();tracked.clear();results.clear();if(globalThis.__claudeBailiMain===api)delete globalThis.__claudeBailiMain;}};
 function onQuit(){api.dispose()}electron.app.once('before-quit',onQuit);
 globalThis.__claudeBailiMain=api;
 const all=electron.webContents.getAllWebContents();for(const w of all)track(w);
 return Promise.all(all.filter(eligible).map(w=>mount(w))).then(()=>api.status());
}
