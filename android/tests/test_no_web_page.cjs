// A server that answers its interface and keeps its web page shut: the chooser says so, and the server in use before
// stays. A disposable emulator only.
const assert=require('node:assert/strict'),http=require('node:http');
const {connect,run,delay}=require('./cdp.cjs');
const APP='top.tigerest.theater.debug',SHUT='这台服务器没有开放网页端，暂时打不开。大河影院正在更新这一块，日后会支持。';
(async()=>{
 assert.match(process.env.ANDROID_SERIAL||'',/^emulator-\d+$/,'Use a disposable Android emulator');
 let shut=false;
 const kinds={good:res=>res.end(shut?'':'<!doctype html><title>影院</title><script src="apploader.js" defer></script><body>这是首页</body>'),empty:res=>res.end(),missing:res=>{res.statusCode=404;res.end('<h1>404 Not Found</h1>');},
  closed:(res,req)=>req.socket.destroy(),broken:res=>{res.statusCode=502;res.end('<h1>502</h1>');}};
 const server=http.createServer((req,res)=>{
  const [,kind,...rest]=new URL(req.url,'http://fixture').pathname.split('/'),path='/'+rest.join('/');
  if(/System\/Info\/Public$/.test(path)){res.setHeader('Content-Type','application/json');res.end(JSON.stringify({Id:'fixture-'+kind,Version:'4.9.1.80',ServerName:kind}));}
  else if(kinds[kind]&&(path==='/'||path==='/web/index.html')){res.setHeader('Content-Type','text/html; charset=utf-8');kinds[kind](res,req);}
  else{res.statusCode=404;res.end();}
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const port=server.address().port,at=kind=>`http://127.0.0.1:${port}/${kind}/`;
 const page=async expression=>{const c=await connect();try{return await c.evaluate(expression);}finally{c.close();}};
 const until=async(expression,what)=>{for(let i=0;i<100;i++){if(await page(expression).catch(()=>false))return;await delay(200);}throw Error(`not so: ${what}\n${await page('location.href+" "+document.body.innerText').catch(String)}`);};
 const start=()=>{run('shell','am','force-stop',APP);run('shell','am','start','-n',APP+'/top.tigerest.theater.MainActivity');};
 const chooser='location.pathname.endsWith("/find-webclient.html")&&!!window.api&&document.readyState==="complete"',home=`document.body?.innerText==='这是首页'`;
 const line=`document.getElementById('choice-description')?.textContent`;
 const choose=async kind=>{await until(chooser,'the chooser');await page(`(async()=>{await window.initCompleted;chooseMode('custom');document.getElementById('address').value=${JSON.stringify(at(kind))};document.getElementById('connect-form').requestSubmit();})()`).catch(()=>{});};
 const saved=()=>page(`window.jmpInfo.settings.main.userWebClient`),servers=()=>page(`JSON.parse(window.jmpInfo.settings.main.knownServers||'{"servers":[]}').servers.map(s=>s.address)`);
 try{
  run('reverse','tcp:'+port,'tcp:'+port);run('shell','pm','clear',APP);start();
  await until(chooser,'the first start');await page(`api.settings.setValue('main','onboardingTour','off')`);
  // Nothing is in use yet.
  await choose('empty');await until(`${chooser}&&${line}===${JSON.stringify(SHUT)}`,'an empty page is told of');
  assert.equal(await saved(),'');assert.deepEqual(await servers(),[]);
  await choose('good');await until(home,'a server with a page opens');
  for(const kind of ['empty','missing','closed','broken']){
   await page('void window.tigerestSwitchServer()').catch(()=>{});
   await choose(kind);const words=kind==='broken'?'服务器网页加载失败，请重新选择服务器并检查地址。':SHUT;
   await until(`${chooser}&&${line}===${JSON.stringify(words)}`,kind);
   assert.equal(await saved(),at('good'),kind+': the server in use stays');assert.deepEqual(await servers(),[at('good')],kind+': it is not remembered');
   await page('location.reload()').catch(()=>{});start();await until(home,kind+': the next start opens the server in use');
  }
  // Its owner shuts it later. The start says it at the server, once.
  shut=true;start();
  await until(`${chooser}&&[...document.querySelectorAll('.saved-server-status')].some(x=>!x.hidden&&x.textContent===${JSON.stringify(SHUT)})`,'the server in use says it on its card');
  await delay(6000);assert.ok(await page(chooser),'and stays there');assert.equal(await saved(),at('good'));
  require('node:fs').writeFileSync(process.env.SHOT||require('node:path').resolve(__dirname,'../test-artifacts/no-web-page.png'),require('node:child_process').execFileSync(process.env.ADB||'adb',['-s',process.env.ANDROID_SERIAL,'exec-out','screencap','-p'],{maxBuffer:1<<26}));
  console.log(JSON.stringify({passed:true}));
 }finally{run('reverse','--remove','tcp:'+port);server.closeAllConnections();await new Promise(r=>server.close(r));}
})().then(()=>process.exit(0),e=>{console.error(e);process.exit(1);});
