function installClaudeAdapter({React,createRoot},dsh){
 const h=React.createElement,{configStore,QuickDrawer,ClaudeSettingsPage,ClaudeEffortPopover,useResolvedTheme}=dsh;
 const doc=document,win=window,abort=new AbortController(),cards=new Map();
 const EDITOR='[data-testid="chat-input"][contenteditable="true"][data-composer-editor]';
 const config=configStore.getSnapshot;
 const EFFORT_NAMES={low:'轻度',medium:'中',high:'高',xhigh:'极高',max:'Ultra',ultra:'Ultra',off:'关闭',none:'无'};
 const pendingEfforts=new WeakSet();
 function nativePicker(editor){
  const card=editor?.closest('[data-tap-focuses-field]'),button=card?.querySelector('[data-testid="model-selector-dropdown"]');
  if(!button||button.matches(':disabled,[aria-disabled="true"]'))return null;
  const key=Object.keys(button).find(k=>k.startsWith('__reactFiber$'));
  for(let f=key&&button[key],depth=0;f&&depth<64;f=f.return,depth++){
   const props=f.memoizedProps,state=props?.state;
   if(!state?.model||!state?.thinking?.effort||!Array.isArray(props?.catalog?.models)||typeof props.onStateChange!=='function'||props.disabled||props.loading)continue;
   const model=props.catalog.models.find(m=>m.id===state.model);
   const options=model?.thinking?.effort_options?.filter(o=>typeof o.id==='string'&&!o.disabled&&!o.disabled_reason);
   if(!model||model.disabled||!options||options.length<2||!options.some(o=>o.id===state.thinking.effort))continue;
   const label=button.getAttribute('aria-label')||'';
   const currentName=options.find(o=>typeof o.name==='string'&&label.endsWith(' '+o.name))?.name;
   const visibleModel=currentName&&label.endsWith(' '+currentName)?label.slice(0,-currentName.length-1):label;
   return {button,props,state,options,identity:state.model+'|'+visibleModel};
  }
  return null;
 }
 async function commitNativeEffort(editor,identity,effort){
  const n=nativePicker(editor);
  if(!n||n.identity!==identity||!n.options.some(o=>o.id===effort))return '模型或可用档位已变化，请重新选择';
  if(n.state.thinking.effort===effort)return '已是当前档位';
  if(pendingEfforts.has(editor))return '正在切换档位…';
  pendingEfforts.add(editor);
  try{
   const transition={kind:'effort',effort};
   const next={...n.state,thinking:{...n.state.thinking,effort},thinking_by_model:n.state.thinking_by_model?.map(m=>m.id===n.state.model?{...m,thinking:{...m.thinking,effort}}:m)};
   const allowed=await n.props.onBeforeStateChange?.(next,transition);
   if(allowed===false)return 'Claude 取消了本次切换';
   if(disposed||!editor.isConnected||nativePicker(editor)?.identity!==identity)return '模型已变化，未执行过期切换';
   await n.props.onStateChange(next,transition);
   for(let attempt=0;attempt<60&&!disposed&&editor.isConnected;attempt++){
    const confirmed=nativePicker(editor);
    if(confirmed?.identity===identity&&confirmed.state.thinking.effort===effort)return '已更新为 '+(EFFORT_NAMES[effort]||effort)+(effort==='max'?'（Claude Max）':'');
    await new Promise(r=>setTimeout(r,50));
   }
   return 'Claude 未确认切换，请使用原生模型菜单';
  }catch(e){return '切换失败：'+(e?.message||'请使用原生模型菜单');}finally{pendingEfforts.delete(editor);schedule();}
 }
 function InlineEffort({editor,native}){
  const cfg=React.useSyncExternalStore(configStore.subscribe,config),dark=useResolvedTheme(cfg.themeMode);
  const [busy,setBusy]=React.useState(false),[status,setStatus]=React.useState(''),[revision,setRevision]=React.useState(0);
  const alive=React.useRef(true);React.useEffect(()=>()=>{alive.current=false},[]);
  const current={provider:'claude-desktop',model:native.identity,reasoningEffort:native.state.thinking.effort};
  const reasoning={efforts:native.options.map(o=>({id:o.id,name:EFFORT_NAMES[o.id]||o.name,nativeName:o.name}))};
  async function select({model,reasoningEffort}){if(pendingEfforts.has(editor))return;setBusy(true);setStatus('正在切换…');const message=await commitNativeEffort(editor,model,reasoningEffort);if(alive.current){setBusy(false);setStatus(message);if(!message.startsWith('已更新'))setRevision(v=>v+1)}}
  return h(ClaudeEffortPopover,{key:revision,inline:true,current,reasoning,select,busy,dark,status,onClose:openSettings});
 }

 let disposed=false,scheduled=0,path=location.pathname,theme;
 const rootStyle=doc.documentElement.style;
 const previousVars=new Map([...rootStyle].filter(n=>n.startsWith('--dcs-')).map(n=>[n,[rootStyle.getPropertyValue(n),rootStyle.getPropertyPriority(n)]]));
 const bodyAttrs=new Map(['data-dcs-composer-beautify','data-dcs-composer-dark'].map(n=>[n,doc.body.getAttribute(n)]));
 const style=doc.createElement('style');style.dataset.plugin='claude-baili';
 style.textContent=dsh.visualCss.replaceAll('[data-composer-seat] > *','[data-baili-dsh-seat] > [data-baili-dsh-card]').replaceAll('[data-composer-seat]','[data-baili-dsh-seat]').replaceAll('[data-composer-card]','[data-baili-dsh-card]').replaceAll('[data-composer-input]','[data-baili-dsh-editor]').replace('body[data-dcs-composer-beautify="1"] [data-baili-dsh-seat] {\n  position: relative;\n}', '')+`
  .baili-dsh-inline-mount{display:flex;flex:0 1 auto;min-width:0;align-self:center;margin-inline-end:4px}
  .baili-dsh-inline-effort{position:relative;display:grid;gap:2px;width:clamp(132px,19vw,184px);min-width:0;padding:3px 5px 1px;box-sizing:border-box;border:1px solid color-mix(in srgb,var(--accent) 27%,transparent);border-radius:10px;background:color-mix(in srgb,var(--accent) 7%,var(--color-background-composer-surface,transparent));direction:ltr}
  .baili-dsh-inline-effort .dcs-track-container{height:18px;touch-action:none;cursor:ew-resize}
  .baili-dsh-inline-effort .dcs-thumb:not(.is-art){width:18px;height:18px}
  .baili-dsh-inline-effort .dcs-thumb:not(.is-art) .dcs-thumb-body{transform:scale(.72)}
  .baili-dsh-inline-effort .dcs-thumb-art{height:32px!important;width:auto!important;max-width:38px}
  .baili-dsh-inline-effort .dcs-tier-buttons{margin:0;display:grid;grid-auto-columns:minmax(0,1fr);grid-auto-flow:column;gap:1px}
  .baili-dsh-inline-effort .dcs-tier-btn{padding:1px 0;height:13px;font-weight:600;font-size:9px;line-height:11px;white-space:nowrap;color:var(--color-text-secondary,#564a69)}
  .baili-dsh-inline-effort .dcs-tier-btn.is-active{font-weight:750}
  .baili-dsh-inline-effort :focus-visible,.baili-dsh-panel button:focus-visible{outline:2px solid var(--accent,#a78bfa);outline-offset:2px}
  .baili-dsh-inline-effort .baili-dsh-effort-status{position:absolute;width:1px;height:1px;overflow:hidden;clip-path:inset(50%);pointer-events:none}

 #root [data-baili-dsh-card][data-cb-composer-alpha]{background-color:rgba(var(--dcs-m-surface-light-rgb,250,248,255),var(--cb-composer-alpha,.85))!important;background-image:none!important}
 body[data-dcs-composer-dark="1"] #root [data-baili-dsh-card][data-cb-composer-alpha]{background-color:rgba(var(--dcs-m-surface-dark-rgb,24,22,34),var(--cb-composer-alpha,.85))!important}
 [data-baili-dsh-card]{position:relative}
 [data-baili-dsh-card]>.dcs-prism-rim-cv{inset:0!important;width:100%!important;height:100%!important;pointer-events:none}
 [data-baili-dsh-seat]>.dcs-pet-stage{z-index:12}
 .baili-dsh-panel{box-sizing:border-box;position:fixed;margin:auto;inset:0;width:min(490px,calc(100vw - 32px));max-height:calc(100dvh - 40px);padding:15px;border-radius:22px;overflow:auto;font:13px/1.45 system-ui;color:#201832;background:rgba(249,246,255,.94);border:1px solid #d7c6f6;box-shadow:0 20px 90px #28134e55}
 .baili-dsh-panel.is-dark{color:#f7f2ff;background:rgba(25,21,39,.96);border-color:#514269}
 .baili-dsh-panel::backdrop{background:#17112358}
 .baili-dsh-panel .baili-dsh-bar{display:flex;align-items:center;gap:6px;margin-bottom:10px}
 .baili-dsh-panel .baili-dsh-bar strong{margin-right:auto;font-size:14px}
 .baili-dsh-panel .baili-dsh-bar button{font:inherit;color:inherit;background:transparent;border:1px solid #9e85c066;border-radius:9px;padding:5px 9px;cursor:pointer}
 .baili-dsh-panel .baili-dsh-bar button[aria-pressed=true]{background:#8b5cf62b}
 .baili-dsh-panel .dcs-settings-page{padding:0;max-width:none}.baili-dsh-panel .dcs-quick-drawer{max-height:min(54vh,440px)}
 .cb-generation{position:absolute;top:-2px;left:12px;right:12px;height:3px;border-radius:99px;overflow:hidden;pointer-events:none;z-index:13;opacity:0;transition:opacity .25s;background:color-mix(in srgb,var(--dcs-m-primary) 12%,transparent)}
 .cb-generation[data-active=true]{opacity:1}.cb-generation::after{content:'';position:absolute;inset:0;background:linear-gradient(90deg,transparent,#4285f4,#9b72cb,#ea4335,#fbbc04,transparent);transform:translateX(-100%);animation:cb-sweep var(--cb-speed,1.8s) linear infinite;filter:drop-shadow(0 0 4px #9b72cb)}
 .cb-generation[data-state=completed]::after{animation:none;transform:none;background:linear-gradient(90deg,#4285f4,#9b72cb,#fbbc04)}
 @keyframes cb-sweep{to{transform:translateX(100%)}}@media(prefers-reduced-motion:reduce){.cb-generation::after{animation:none;transform:none}.baili-dsh-panel *{animation:none!important;transition:none!important}}
 `;
 doc.head.append(style);
 const panel=doc.createElement('dialog');panel.className='baili-dsh-panel';panel.setAttribute('aria-label','流光输入框设置');doc.body.append(panel);const rr=createRoot(panel);
 function Settings(){const cfg=React.useSyncExternalStore(configStore.subscribe,config);const dark=useResolvedTheme(cfg.themeMode);const [general,setGeneral]=React.useState(cfg.enabled===false);React.useLayoutEffect(()=>{panel.classList.toggle('is-dark',dark);},[dark]);return h('div',{className:dark?'dark':'light',style:{'--accent':cfg.accentColor,'--glass-opacity':cfg.glassOpacity}},h('header',{className:'baili-dsh-bar'},h('strong',null,'流光外观设置'),h('button',{type:'button','aria-pressed':general,onClick:()=>setGeneral(!general)},general?'动效与外观':'常规'),h('button',{type:'button','aria-label':'关闭',onClick:()=>panel.close()},'×')),general?h(ClaudeSettingsPage):h(QuickDrawer,{config:cfg,dark,onClose:()=>panel.close()}),h('label',{style:{display:'flex',gap:8,marginTop:12}},h('input',{type:'checkbox',checked:cfg.generationGlow!==false,onChange:e=>configStore.update({generationGlow:e.target.checked})}),'生成进度流光条'),h('label',{style:{display:'flex',gap:8,marginTop:8}},h('input',{type:'checkbox',checked:cfg.reasoningSlider!==false,onChange:e=>configStore.update({reasoningSlider:e.target.checked})}),'显示推理档位滑条'),h('p',{style:{fontSize:11,opacity:.65}},'推理滑条使用 Claude 原生档位；Ultra 对应当前模型的 Max。生成进度条是独立状态提示。'));}
 function openSettings(){if(disposed)return;rr.render(h(Settings));if(!panel.open)panel.showModal();}
 panel.addEventListener('close',()=>{if(!disposed)rr.render(null)},{signal:abort.signal});
 panel.addEventListener('click',e=>{if(e.target===panel){const r=panel.getBoundingClientRect();if(e.clientX<r.left||e.clientX>r.right||e.clientY<r.top||e.clientY>r.bottom)panel.close()}},{signal:abort.signal});
 const button=doc.createElement('button');button.type='button';button.id='claude-baili-effects';button.textContent='流光 / 桌宠';button.onclick=openSettings;
 (doc.querySelector('#baili-controls')||doc.body).append(button);
 const effect=dsh.installComposerBeautifier({get:()=>undefined});
 const visible=e=>!!e&&e.getClientRects().length>0&&getComputedStyle(e).visibility!=='hidden';
 function isStop(b){return b.matches('[data-testid="chat-input-stop"]')||/^(stop(?: task| response| generating| generation)?|停止(?:任务|生成|回答|响应)?|取消生成)$/i.test((b.getAttribute('aria-label')||'').trim());}
 function clear(item){if(item.alphaOriginal?.[0])item.card.style.setProperty('--cb-composer-alpha',...item.alphaOriginal);else item.card.style.removeProperty('--cb-composer-alpha');item.sliderRoot?.unmount();item.sliderMount?.remove();for(const [node,name,old] of item.attrs){old===null?node.removeAttribute(name):node.setAttribute(name,old)}item.progress.remove();item.card.querySelector(':scope>[data-dcs-composer-rim]')?.remove();item.seat.querySelectorAll(':scope>[data-dcs-pet-stage],:scope>[data-dcs-composer-aura]').forEach(n=>n.remove());}
 function mark(item,node,name){item.attrs.push([node,name,node.getAttribute(name)]);node.setAttribute(name,'');}
 function setState(item,state){if(item.state===state)return;item.state=state;item.changedAt=performance.now();item.history.push({state,at:Math.round(item.changedAt)});if(item.history.length>20)item.history.shift();const running=state==='submitting'||state==='streaming';item.card.toggleAttribute('data-baili-dsh-running',running);item.card.toggleAttribute('data-baili-dsh-aborted',state==='aborted'||state==='error'||state==='unknown');item.progress.dataset.state=state;item.progress.setAttribute('aria-valuetext',({idle:'空闲',submitting:'正在提交',streaming:'正在生成',completed:'生成结束',aborted:'已停止',error:'生成失败',unknown:'等待宿主确认'})[state]);}
 function sync(){scheduled=0;if(disposed)return;const live=new Set();const now=performance.now();if(location.pathname!==path){path=location.pathname;for(const i of cards.values())setState(i,'idle');}
 for(const editor of doc.querySelectorAll(EDITOR)){if(!visible(editor)||editor.closest('[role=dialog]'))continue;const card=editor.closest('[data-tap-focuses-field]');const seat=card?.closest('[data-composer-card-holder]');if(!card||!seat||card.parentElement!==seat)continue;live.add(editor);let item=cards.get(editor);if(item?.card!==card){if(item)clear(item);const progress=doc.createElement('div');progress.className='cb-generation';progress.setAttribute('role','progressbar');progress.setAttribute('aria-label','Claude 生成状态');item={editor,card,seat,progress,attrs:[],state:'idle',changedAt:0,stopMissing:0,history:[],cancelled:false};for(const [n,k] of [[editor,'data-baili-dsh-editor'],[card,'data-baili-dsh-card'],[seat,'data-baili-dsh-seat']])mark(item,n,k);for(const k of ['data-baili-dsh-running','data-baili-dsh-aborted','data-baili-dsh-waiting','data-cb-composer-alpha'])item.attrs.push([card,k,card.getAttribute(k)]);item.alphaOriginal=[card.style.getPropertyValue('--cb-composer-alpha'),card.style.getPropertyPriority('--cb-composer-alpha')];card.append(progress);item.sliderMount=doc.createElement('div');item.sliderMount.className='baili-dsh-inline-mount';item.sliderRoot=createRoot(item.sliderMount);item.signature=null;cards.set(editor,item);}
 const native=config().enabled!==false&&config().reasoningSlider!==false?nativePicker(editor):null;
 if(native){const anchor=native.button.parentElement?.tagName==='SPAN'?native.button.parentElement:native.button;if(item.sliderMount.nextElementSibling!==anchor)anchor.before(item.sliderMount);const signature=JSON.stringify([native.identity,native.state.thinking.effort,native.options.map(o=>[o.id,o.name])]);if(signature!==item.signature){item.signature=signature;item.sliderRoot.render(h(InlineEffort,{key:native.identity,editor,native}));}}
 else if(item.signature!==null){item.signature=null;item.sliderRoot.render(null);item.sliderMount.remove();}
 const stop=[...card.querySelectorAll('button')].some(b=>visible(b)&&isStop(b));
 if(stop&&!item.cancelled){item.stopMissing=0;setState(item,'streaming');}else if(!stop&&item.state==='streaming'){if(!item.stopMissing)item.stopMissing=now;else if(now-item.stopMissing>400)setState(item,item.cancelled?'aborted':'completed');}else if(item.state==='submitting'&&now-item.changedAt>15000)setState(item,'unknown');
 if(!stop)item.cancelled=false;
 const cfg=config();const alpha=Math.max(0,Math.min(1,Number.isFinite(cfg.composerSurfaceOpacity)?cfg.composerSurfaceOpacity:.85));card.toggleAttribute('data-cb-composer-alpha',cfg.enabled!==false);if(card.style.getPropertyValue('--cb-composer-alpha')!==String(alpha))card.style.setProperty('--cb-composer-alpha',String(alpha));
 const control=doc.querySelector('#baili-controls input[aria-label="输入框不透明度"]');if(control){control.value=String(Math.round(alpha*100));control.disabled=cfg.enabled===false;if(control.nextElementSibling)control.nextElementSibling.textContent=control.value+'%';}
 const on=cfg.enabled!==false&&cfg.generationGlow!==false&&(['submitting','streaming'].includes(item.state)||(item.state==='completed'&&now-item.changedAt<900));item.progress.dataset.active=String(on);item.progress.hidden=!on;item.progress.style.setProperty('--cb-speed',String(1.8/Math.max(.2,Number(cfg.speedMultiplier)||1))+'s');
 }
 for(const [key,item]of cards)if(!live.has(key)){clear(item);cards.delete(key);}
 }
 function schedule(){if(!disposed&&!scheduled)scheduled=requestAnimationFrame(sync);}
 const observer=new MutationObserver(records=>{if(records.some(r=>!r.target.closest?.('#baili-controls,#baili-skin-frame,.baili-dsh-panel,[data-dcs-composer-rim],[data-dcs-pet-stage],.cb-generation,.baili-dsh-inline-mount')))schedule();});observer.observe(doc.querySelector('#root')||doc.body,{subtree:true,childList:true,attributes:true,attributeFilter:['aria-label','disabled','aria-disabled','contenteditable','data-testid']});
 const interval=setInterval(()=>{if(!doc.hidden)sync()},250),unsubscribe=configStore.subscribe(schedule);
 doc.addEventListener('click',e=>{const b=e.target.closest?.('button');if(!b)return;for(const item of cards.values()){if(!item.card.contains(b))continue;if(isStop(b)){item.cancelled=true;setState(item,'aborted');}else if(b.matches('[data-testid="chat-input-send"]')&&!b.disabled){item.cancelled=false;setState(item,'submitting');}}},{capture:true,passive:true,signal:abort.signal});
 doc.addEventListener('keydown',e=>{if(e.key!=='Enter'||e.shiftKey||e.isComposing||e.keyCode===229)return;const item=cards.get(e.target.closest?.(EDITOR));if(!item)return;const b=item.card.querySelector('[data-testid="chat-input-send"]');if(b&&!b.disabled){item.cancelled=false;setState(item,'submitting');}},{capture:true,passive:true,signal:abort.signal});
 win.addEventListener('keydown',e=>{if(!e.repeat&&e.ctrlKey&&e.altKey&&e.code==='KeyG'){e.preventDefault();panel.open?panel.close():openSettings()}},{signal:abort.signal});
 const api={openSettings,configStore,status:()=>({composers:cards.size,composerSurfaces:[...cards.values()].map(i=>({alpha:Number(i.card.style.getPropertyValue('--cb-composer-alpha')),background:getComputedStyle(i.card).backgroundColor,editorOpacity:getComputedStyle(i.editor).opacity})),states:[...cards.values()].map(i=>({state:i.state,history:i.history})),nativeSliders:[...cards.values()].map(i=>{const n=nativePicker(i.editor);return n?{mounted:i.sliderMount.isConnected,pending:pendingEfforts.has(i.editor),effort:n.state.thinking.effort,choices:n.options.map(o=>o.id)}:null}),rims:doc.querySelectorAll('[data-dcs-composer-rim]').length,pets:doc.querySelectorAll('[data-dcs-pet-stage]').length}),dispose(){if(disposed)return;disposed=true;abort.abort();observer.disconnect();clearInterval(interval);cancelAnimationFrame(scheduled);unsubscribe();effect();dsh.disposeAudio();panel.close();rr.unmount();panel.remove();button.remove();for(const item of cards.values())clear(item);cards.clear();style.remove();for(const [k,v]of previousVars)rootStyle.setProperty(k,...v);for(const [k,v]of bodyAttrs)v===null?doc.body.removeAttribute(k):doc.body.setAttribute(k,v);if(win.__bailiDsh===api)delete win.__bailiDsh;}};
 win.__bailiDsh=api;sync();return api;
}
