import {connect} from './inspector.mjs';
import {createNativeMain} from './native-main.mjs';
import {mountMainBridge} from './main-bridge.mjs';
import {dirname,join} from 'node:path';
import {fileURLToPath} from 'node:url';
const dir=dirname(fileURLToPath(import.meta.url));
let c;
try{
 c=await connect();
 const result=process.argv.includes('--remove')?await c.evaluate('globalThis.__claudeBailiMain?.dispose();true'):process.argv.includes('--status')?await c.evaluate('globalThis.__claudeBailiMain?.status()'):await c.evaluate(`(${mountMainBridge.toString()})(${JSON.stringify(join(dir,'../dist/payload.js'))},${createNativeMain.toString()})`);
 if(!process.argv.includes('--remove')&&!process.argv.includes('--status')){
   let live=[];for(let attempt=0;attempt<50;attempt++){
     live=await c.evaluate("Promise.all((globalThis.__claudeBailiMain?.status().results||[]).filter(r=>r.installed).map(async r=>{const w=process.mainModule.require('electron').webContents.fromId(r.id);return w&&!w.isDestroyed()?await w.executeJavaScript('window.__claudeBaili?.status()',false):null}))");
     if(live.some(s=>s?.composers>0&&s?.background?.videoReady>=2))break;
     await new Promise(r=>setTimeout(r,200));
   }
   result.live=live;
   if(!live.some(s=>s?.composers>0&&s?.background?.videoReady>=2))throw Error('Visual layer mounted but native media/composer readiness was not confirmed');
 }
 console.log(JSON.stringify(result));
 if(!process.argv.includes('--remove')&&!process.argv.includes('--status')&&!result?.results?.some(r=>r.installed))throw Error('No compatible Claude chat window accepted the visual layer');
}catch(e){console.error(e.message);process.exitCode=1;}finally{
 if(c){if(!process.argv.includes('--keep-debugger')){await c.evaluate("setTimeout(()=>{process.mainModule.require('node:inspector').close();const walk=m=>{for(const i of m?.items||[]){if(i.label?.startsWith('Enable Main Process Debugger'))i.checked=false;if(i.submenu)walk(i.submenu)}};walk(process.mainModule.require('electron').Menu.getApplicationMenu());},500).unref();true").catch(()=>{});}c.close();}
}
