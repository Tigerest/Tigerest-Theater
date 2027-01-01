const assert=require('node:assert/strict'),http=require('node:http');
const {run,delay}=require('./cdp.cjs');
const withBrowser=require('./android_browser.cjs');
(async()=>{
 const target=http.createServer((req,res)=>{if(req.url==='/slow')return;if(req.url==='/broken')res.statusCode=500;res.setHeader('Content-Type','text/html; charset=utf-8');res.end('<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><body><header class="skinHeader"><div class="headerTop"><div class="headerRight"><button class="headerUserButton">账户</button></div></div></header><main>服务器登录页</main><script src="apploader.js" defer></script></body>');});
 await new Promise(r=>target.listen(0,'127.0.0.1',r));const port=target.address().port;
 try {
  run('reverse','tcp:'+port,'tcp:'+port);
  await withBrowser({'/':{type:'text/html',body:'<!doctype html><body>选择服务器</body>'}},async({evaluate,call})=>{
   const url='http://127.0.0.1:'+port;
   // A server's page may not change the address (3.3.4); the bundled chooser hands it to the client, which opens it.
   await assert.rejects(evaluate(`api.settings.setValue('main','userWebClient',${JSON.stringify(url)})`),/连接设置/);
   await call('Page.navigate',{url:'https://appassets.androidplatform.net/assets/shared/find-webclient.html?choose=1'});
   for(let i=0;i<70;i++){await delay(100);if(await evaluate('location.pathname.endsWith("/find-webclient.html")&&!!window.api&&document.readyState==="complete"').catch(()=>false))break;}
   // A server that does not load, one that answers with an error, and one the viewer gives up on
   // lead back to the chooser, which still reaches the client.
   const chooser='location.pathname.endsWith("/find-webclient.html")&&!!window.api&&document.readyState==="complete"&&api.settings.value("main","userWebClient")';
   const saved=await evaluate(chooser);
   for(const [name,address] of [['does not load','http://127.0.0.1:1/'],['answers with an error',url+'/broken'],['is given up on',url+'/slow']]){
    // The chooser hears that its server was taken, or it would report a slow one as failed.
    assert.equal(await evaluate(`window.left=true;api.system.finishServerSelection(${JSON.stringify(new URL(address).origin)},'custom',${JSON.stringify(address)},'')`).catch(e=>{if(address.endsWith('/slow')||!/navigated|closed/.test(e.message))throw e;return true;}),true);
    if(address.endsWith('/slow')){await delay(700);run('shell','input','keyevent','4');}
    let back=false;for(let i=0;i<70&&back===false;i++){await delay(100);back=await evaluate('!window.left&&'+chooser).catch(()=>false);}
    assert.equal(back,saved,'the server in use stays after one that '+name);await delay(600);
    assert.equal(await evaluate(chooser),saved,'and the chooser stays up');
   }
   // The chooser may still be reading its settings: an answer to it after the switch took the client down.
   await evaluate(`(()=>{for(let i=0;i<60;i++)setTimeout(()=>api.settings.value('main','localSearch').catch(()=>{}),i*8);return true})()`);
   assert.equal(await evaluate(`api.system.finishServerSelection(${JSON.stringify(url)},'custom',${JSON.stringify(url+'/')},'')`).catch(e=>{if(!/navigated|closed/.test(e.message))throw e;return true;}),true,'the chooser hands the server over');
   for(let i=0;i<70;i++){await delay(100);if(await evaluate(`location.origin===${JSON.stringify(url)}&&!!window.tigerestAndroidApi&&document.readyState==="complete"`).catch(()=>false))break;}
   assert.equal(await evaluate('!!window.tigerestAndroidApi'),true,'first navigation from server picker must inject the Android bridge');
   const state=await evaluate('({windowButton:!!document.getElementById("tigerest-window-mode-button"),css:[...document.querySelectorAll("style")].some(s=>s.textContent.includes("--tgs-safe-top")),top:getComputedStyle(document.querySelector(".skinHeader")).paddingTop,metrics:tigerestWindowMetrics})');
   assert.equal(state.windowButton,false);assert.equal(state.css,true);assert.ok(parseFloat(state.top)>=state.metrics.safeInsets.top-1);
   console.log(JSON.stringify({passed:true,firstNavigationBridge:true,androidCss:true,noDesktopWindowButton:true}));
  });
 } finally {run('reverse','--remove','tcp:'+port);target.closeAllConnections();await new Promise(r=>target.close(r));}
})().catch(e=>{console.error(e);process.exitCode=1;});
