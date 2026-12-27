// The Qt view over the life of the app: the first server chosen on a fresh install, and leaving and opening it again.
// Clears the debug client's data, so it runs on a disposable emulator only. Nothing leaves loopback.
const assert=require('node:assert/strict'),http=require('node:http');
const {connect,run,delay}=require('./cdp.cjs');
const app='top.tigerest.theater.debug',activity=app+'/top.tigerest.theater.MainActivity';
// Every document of this server asks for the native home, as nativePages.js does on a real one.
const page=`<!doctype html><meta name="viewport" content="width=device-width"><body>Web fallback<script>
window.attached=null;(async()=>{
 if(!window.TigerestNativePages)return;
 await window.TigerestNativePages.ready;
 const native=window.api?.nativePages;
 if(!native){window.attached={accepted:false,reason:'no api'};return;}
 // nativePages.js has asked already, for a page of no known kind. Its question is answered first, and like
 // the real one it ends the handshake for this document when Qt has not answered in time.
 let result;
 for(let i=0;i<60&&!result?.accepted;i++){
  if(i)await new Promise(r=>setTimeout(r,50));
  result=await new Promise(resolve=>native.attach({kind:'emby',protocol:1,origin:location.origin,methods:['home.start','menu','ui','open']},resolve));
 }
 if(result.accepted){
  const feed=(name,body)=>native.publish(result.epoch,name,JSON.stringify(body));
  native.requested.connect((from,id)=>{if(from===result.epoch)native.answer(from,id,true,'{}');});
  feed('session',{signedIn:true,key:'demo',serverName:'离线测试'});feed('prefs',{motion:'off'});feed('view',{name:'home'});
 }
 window.attached=result;
})();</script></body>`;
const launch=()=>run('shell','am','start','-a','android.intent.action.MAIN','-c','android.intent.category.LAUNCHER','-n',activity);
const pid=()=>{try{return run('shell','pidof',app);}catch{return '';}};
const limit=(promise,ms)=>Promise.race([promise,delay(ms).then(()=>{throw Error('no answer in '+ms+' ms');})]);
/** Connects to the client as it is now and waits until the expression is true there. */
async function until(expression,message,ms=25000){
 const end=Date.now()+ms;let last;
 while(Date.now()<end){
  let c;
  try{
   c=await limit(connect(),12000);
   while(Date.now()<end){last=await limit(c.evaluate(expression),8000);if(last===true)return c;await delay(150);}
  }catch(error){last=error.message;}
  c?.close();await delay(200);
 }
 throw Error(message+' ('+JSON.stringify(last)+')');
}
(async()=>{
 assert.match(process.env.ANDROID_SERIAL||'',/^emulator-\d+$/,'Use a disposable Android emulator');
 const server=http.createServer((req,res)=>{res.setHeader('Content-Type','text/html; charset=utf-8');res.end(page);});
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const port=server.address().port,url='http://127.0.0.1:'+port;
 const native=`location.origin===${JSON.stringify(url)}&&!!window.api&&api.system.systemInformation().then(s=>s.nativePagesVisible===true)`;
 let c;
 async function shown(name){
  c=await until(native,'native home after '+name);
  // A queued end of Qt reaches the UI thread only after the first frames.
  await delay(1500);assert.equal(await limit(c.evaluate(native),8000),true,'native home stays after '+name);
 }
 /** Leaves the app, waits until another one is in front, and opens it again as its icon does. */
 async function again(name,leave,{ends=false}={}){
  const old=pid();await leave();c.close();
  for(let i=0;run('shell','dumpsys activity activities | grep topResumedActivity || true').includes(app);i++){assert.ok(i<60,'still in front after '+name);await delay(50);}
  // The process goes with the activity, or it is the same one and still answers.
  if(ends)for(let i=0;pid()===old;i++){assert.ok(i<60,'the process ends with '+name);await delay(50);}
  const from=Date.now();launch();await shown(name);
  if(!ends)assert.equal(pid(),old,'the process stays with '+name);
  console.log(`${name}: native home again after ${Date.now()-from-1500} ms`);
 }
 const back=()=>run('shell','input','keyevent','4'),home=()=>run('shell','input','keyevent','3');
 // Developer options, "Don't keep activities". The number is that of setAlwaysFinish() on Android 15.
 const keepActivities=keep=>run('shell','service','call','activity','43','i32',keep?'0':'1');
 const fontScale=scale=>run('shell','settings','put','system','font_scale',scale);
 try{
  run('reverse','tcp:'+port,'tcp:'+port);
  run('shell','am','force-stop',app);run('shell','pm','clear',app);
  launch();
  c=await until('location.pathname.endsWith("/find-webclient.html")&&!!window.api&&document.readyState==="complete"','the chooser of a fresh install');
  await c.evaluate(`api.system.finishServerSelection(${JSON.stringify(url)},'custom',${JSON.stringify(url+'/')},'')`).catch(error=>{if(!/navigated|closed/.test(error.message))throw error;});
  c.close();await shown('the first server');
  console.log('first server: native home without leaving the app');
  await again('Back',back);await again('Back once more',back);
  await again('exit',()=>c.evaluate('void api.system.exit()').catch(()=>{}),{ends:true});
  assert.equal(run('shell','getprop','ro.build.version.sdk'),'35','setAlwaysFinish() has another number on another Android');
  keepActivities(false);
  try{await again("Home without keeping activities",home,{ends:true});}finally{keepActivities(true);}
  // The font size recreates the activity in the same process, with Qt running.
  let old=pid();c.close();fontScale('1.15');
  try{await delay(1500);await shown('a new font size');}finally{fontScale('1.0');}
  assert.equal(pid(),old,'the process stays with a new font size');c.close();await delay(1500);await shown('the old font size');
  await again('Back after a new font size',back);
  console.log('font size: native home in the recreated activity');
  // Without native pages Qt is not started at all, and the switch brings them without leaving the app.
  await c.evaluate("void api.settings.setValue('main','nativePages',false)").catch(()=>{});c.close();
  c=await until("!!window.api&&!api.nativePages&&document.readyState==='complete'",'web pages after the switch');
  await delay(500);c.close();run('shell','am','force-stop',app);launch();
  c=await until("!!window.api&&!api.nativePages&&document.readyState==='complete'",'web pages after a start');
  // Only root and the app itself may read this file; run-as works on every emulator.
  assert.equal(run('shell',`run-as ${app} grep -c libQt6Core /proc/${pid()}/maps || true`),'0','Qt is not loaded when native pages are off');
  await c.evaluate("void api.settings.setValue('main','nativePages',true)").catch(()=>{});c.close();await shown('switching native pages on');
  console.log('switched on while running: native home without leaving the app');
  await again('Back after the switch',back);
  console.log(JSON.stringify({passed:true}));
 }finally{c?.close();try{run('reverse','--remove','tcp:'+port);}finally{server.closeAllConnections();await new Promise(r=>server.close(r));}}
})().catch(error=>{console.error(error);process.exitCode=1;});
