import WebSocket from 'ws';
import http from 'node:http';
import {execFile} from 'node:child_process';
import {promisify} from 'node:util';
const exec=promisify(execFile);
export async function connect(port=6665){
 const {stdout}=await exec('/usr/sbin/lsof',['-nP',`-iTCP:${port}`,'-sTCP:LISTEN','-Fpn']);
 const pids=[...new Set([...stdout.matchAll(/^p(\d+)$/gm)].map(m=>m[1]))];
 if(pids.length!==1)throw Error('Expected exactly one Claude listener');
 const command=(await exec('/bin/ps',['-p',pids[0],'-o','comm='])).stdout.trim();
 if(command!=='/Applications/Claude.app/Contents/MacOS/Claude')throw Error('Listener is not the official Claude process');
 if([...stdout.matchAll(/^n(.+)$/gm)].some(m=>!/^127\.0\.0\.1:|^\[::1\]:/.test(m[1])))throw Error('Inspector is not loopback-only');
 const targets=await new Promise((resolve,reject)=>{const q=http.get({hostname:'127.0.0.1',port,path:'/json/list',timeout:3000},r=>{let body='';if(r.statusCode!==200){r.resume();reject(Error('Inspector discovery failed'));return;}r.on('data',b=>{body+=b;if(body.length>65536)q.destroy(Error('Discovery too large'))});r.on('end',()=>{try{resolve(JSON.parse(body))}catch(e){reject(e)}})});q.on('timeout',()=>q.destroy(Error('Discovery timeout')));q.on('error',reject)});
 if(targets.length!==1||targets[0].type!=='node')throw Error('Unexpected inspector targets');
 const u=new URL(targets[0].webSocketDebuggerUrl);
 if(u.protocol!=='ws:'||u.hostname!=='127.0.0.1'||+u.port!==port||u.username||u.password||!/^\/[\da-f-]+$/i.test(u.pathname))throw Error('Unexpected inspector socket');
 const ws=new WebSocket(u),pending=new Map();let id=0;
 await new Promise((res,rej)=>{const timer=setTimeout(()=>{ws.close();rej(Error('Inspector connect timeout'))},4000);ws.addEventListener('open',()=>{clearTimeout(timer);res()},{once:true});ws.addEventListener('error',()=>{clearTimeout(timer);rej(Error('Inspector connection failed'))},{once:true});});
 ws.addEventListener('message',e=>{const m=JSON.parse(e.data),p=pending.get(m.id);if(p){pending.delete(m.id);clearTimeout(p.timer);m.error?p.reject(Error(m.error.message)):p.resolve(m.result)}});
 ws.addEventListener('close',()=>{for(const p of pending.values()){clearTimeout(p.timer);p.reject(Error('Inspector closed'))}pending.clear()});
 const call=(method,params={},timeout=20000)=>new Promise((resolve,reject)=>{const n=++id,timer=setTimeout(()=>{pending.delete(n);reject(Error(method+' timeout'))},timeout);pending.set(n,{resolve,reject,timer});ws.send(JSON.stringify({id:n,method,params}))});
 const evaluate=async expression=>{const r=await call('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});if(r.exceptionDetails)throw Error(r.exceptionDetails.exception?.description||r.exceptionDetails.text);return r.result?.value};
 return {call,evaluate,close:()=>ws.close()};
}
