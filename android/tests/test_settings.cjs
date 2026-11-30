const assert=require('node:assert/strict'),withBrowser=require('./android_browser.cjs');
const {run,connect,delay}=require('./cdp.cjs');
withBrowser({'/':{type:'text/html',body:'<!doctype html><meta name="viewport" content="width=device-width,initial-scale=1"><body style="background:#101010;color:white">设置验收</body>'}},async({evaluate,call,url})=>{
 const original=await evaluate('api.settings.value("danmaku","opacity")');
 try{
  // A tap first, as when a menu entry opens the settings: a search field focused then raises the keyboard over the lower half of the page.
  const height=await evaluate('innerHeight');await call('Input.dispatchTouchEvent',{type:'touchStart',touchPoints:[{x:60,y:400}]});await call('Input.dispatchTouchEvent',{type:'touchEnd',touchPoints:[]});await delay(300);
  await evaluate('tigerestMountSettings(null,"danmaku")');await delay(1500);
  assert.deepEqual(await evaluate('({tapped:navigator.userActivation.hasBeenActive,focus:document.activeElement.getAttribute("role"),search:document.activeElement.classList.contains("tgs-search"),height:innerHeight})'),{tapped:true,focus:'dialog',search:false,height},'the settings open without the keyboard');
  assert.ok(!/mInputShown=true/.test(run('shell','dumpsys input_method | grep mInputShown= || true')),'no input method is showing');
  const info=await evaluate('({text:document.getElementById("tigerest-settings-overlay").innerText,rows:document.querySelectorAll(".tgs-setting").length})');assert.ok(info.rows>30);assert.ok(!info.text.includes('NVIDIA RIFE'));assert.ok(!info.text.includes('uosc_danmaku'));
  await evaluate('(()=>{const input=document.querySelector("[data-setting=\\"danmaku.opacity\\"] select");const options=jmpInfo.settingsDescriptions.danmaku.find(s=>s.key==="opacity").options;input.value=String(options.findIndex(o=>Number(o.value)===0.5));input.dispatchEvent(new Event("change"));return true})()');
  await delay(200);assert.equal(await evaluate('api.settings.value("danmaku","opacity")'),.5);
  await evaluate('(()=>{const s=document.querySelector(".tgs-search");s.value="透明度";s.dispatchEvent(new Event("input"));return true})()');assert.ok(await evaluate('document.querySelector("[data-setting=\\"danmaku.opacity\\"]").offsetHeight>0'));
  run('shell','am','force-stop','top.tigerest.theater.debug');run('shell','am','start','-n','top.tigerest.theater.debug/top.tigerest.theater.MainActivity','--es','url',url);
  const c=await connect();try{
   for(let i=0;i<80;i++){if(await c.evaluate('!!window.api'))break;await delay(100);}
   assert.equal(await c.evaluate('api.settings.value("danmaku","opacity")'),.5);
   assert.ok(await c.evaluate('api.settings.setValue("video","aiRife",true).then(()=>false,()=>true)'),'unsupported settings reject');
   await c.evaluate('api.settings.resetToDefault("danmaku")');assert.equal(await c.evaluate('api.settings.value("danmaku","opacity")'),.7);
   // 恢复本页默认值 on the client page keeps what the page does not show: the server, the remembered servers, the tour's progress.
   const hidden=['userWebClient','serverConnectionMode','knownServers','onboardingTour'],main=()=>c.evaluate(`Promise.all(${JSON.stringify(hidden)}.map(key=>api.settings.value("main",key)))`);
   const kept=await main(),updates=await c.evaluate('api.settings.value("main","checkForUpdates")');assert.equal(kept[0].replace(/\/$/,''),url,'the fixture server is the saved one');assert.equal(kept[3],'off');
   await c.evaluate('api.settings.setValue("main","checkForUpdates",false)');await c.evaluate('api.settings.resetToDefault("main")');
   const after=await main(),shown=await c.evaluate('api.settings.value("main","checkForUpdates")');
   for(let i=0;i<hidden.length;i++)if(after[i]!==kept[i])await c.evaluate(`api.settings.setValue("main",${JSON.stringify(hidden[i])},${JSON.stringify(kept[i])})`);
   await c.evaluate(`api.settings.setValue("main","checkForUpdates",${updates})`);
   assert.equal(shown,true,'a shown setting returns to its default');assert.deepEqual(after,kept,'restoring the client page keeps its hidden settings');
   await c.evaluate(`api.settings.setValue("danmaku","opacity",${original})`);
  }finally{c.close();}
  console.log(JSON.stringify({passed:true,rows:info.rows,persistence:true,reset:true,hiddenKept:true,keyboardStaysDown:true}));
 }catch(e){await evaluate(`api.settings.setValue("danmaku","opacity",${original})`).catch(()=>{});throw e;}
}).catch(e=>{console.error(e);process.exitCode=1;});
