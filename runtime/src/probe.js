(() => {
  if (location.protocol !== 'app:' || location.hostname !== 'localhost' || window.top !== window) return {ok:false,reason:'wrong-host'};
  const descriptor = e => e && ({tag:e.tagName,attrs:Object.fromEntries([...e.attributes].filter(a=>/^(id|class|role|contenteditable|data-testid|data-test-id|data-state|data-placeholder|aria-label)$/.test(a.name)).map(a=>[a.name,a.value])),dataAttributes:[...e.attributes].filter(a=>a.name.startsWith('data-')).map(a=>a.name)});
  const editors=[...document.querySelectorAll('[contenteditable=true],textarea')].filter(e=>e.getClientRects().length).map(e=>{const ancestors=[];for(let p=e,i=0;p&&i<6;i++,p=p.parentElement)ancestors.push(descriptor(p));return ancestors;});
  const badge=document.createElement('div');badge.id='claude-glow-compat-probe';badge.textContent='流光插件 · 独立挂载验证';badge.setAttribute('role','status');
  badge.style.cssText='position:fixed;right:20px;top:60px;z-index:2147483647;pointer-events:none;background:#7c3aed;color:white;padding:12px 18px;border-radius:14px;font:14px system-ui';
  document.body.append(badge);
  const report={ok:true,origin:location.origin,editors,styleApplied:getComputedStyle(badge).position==='fixed',csp:[...document.querySelectorAll('meta[http-equiv="Content-Security-Policy"]')].map(e=>e.content),roots:[...document.body.children].map(descriptor)};
  setTimeout(()=>badge.remove(),12000);
  console.log('CLAUDE_GLOW_PROBE '+JSON.stringify(report));
  return report;
})();
