// The server in use does not answer when the app starts, and is there a moment later. A disposable emulator only: its
// firewall drops the attempts to connect, inside the emulator, as an address does where nobody is any more.
const assert=require('node:assert/strict'),http=require('node:http');
const {connect,run,delay}=require('./cdp.cjs');
const APP='top.tigerest.theater.debug',PAGES=['/','/web/index.html'];
(async()=>{
 assert.match(process.env.ANDROID_SERIAL||'',/^emulator-\d+$/,'Use a disposable Android emulator');
 run('root');await delay(3000);run('wait-for-device');
 let asked=[],hold=0;const began=()=>asked.map(({path,at})=>`${path} ${((at-start)/1000).toFixed(1)}`);let start=0;
 const server=http.createServer((req,res)=>{
  const path=new URL(req.url,'http://fixture').pathname;if(path!=='/favicon.ico')asked.push({path,at:Date.now()});
  if(PAGES.includes(path)){if(hold-->0)return;res.setHeader('Content-Type','text/html; charset=utf-8');res.end('<!doctype html><title>影院</title><script src="apploader.js" defer></script><body>这是首页</body>');}
  else if(/System\/Info\/Public$/.test(path)){res.setHeader('Content-Type','application/json');res.end('{"Id":"fixture","Version":"4.9.1.80","ServerName":"测试影院"}');}
  else{res.statusCode=404;res.end();}
 });
 await new Promise(r=>server.listen(0,'127.0.0.1',r));const port=server.address().port,url='http://127.0.0.1:'+port;
 const rule=on=>{for(const flag of['syn','psh'])run('shell',`iptables -${on?'A':'D'} OUTPUT -o lo -p tcp --dport ${port} --tcp-flags ALL ${flag.toUpperCase()}${flag==='psh'?',ACK':''} -j DROP`);};
 let away=false;const gone=on=>{if(on!==away){away=on;rule(on);}};
 const words=()=>{try{return [...run('exec-out','uiautomator dump /dev/tty').matchAll(/ text="([^"]+)"/g)].map(m=>m[1].replace(/&#10;/g,'\n'));}catch{return[];}};
 const seconds=()=>(Date.now()-start)/1000,main=()=>asked.filter(({path})=>PAGES.includes(path)).length;
 const launch=()=>{run('shell','am','force-stop',APP);asked=[];start=Date.now();run('shell','am','start','-n',APP+'/top.tigerest.theater.MainActivity');};
 const see=async(text,limit)=>{let last=[];while(seconds()<limit){last=words();if(last.some(w=>w.includes(text)))return seconds();await delay(150);}throw Error(`not seen after ${limit} s: ${text}\n${last.join(' | ')}\n${began()}`);};
 // The chooser's page: where it is, and what it says.
 const page=async expression=>{const c=await connect();try{return await c.evaluate(expression);}finally{c.close();}};
 const until=async(expression,limit)=>{while(seconds()<limit){if(await page(expression).catch(()=>false))return seconds();await delay(200);}throw Error(`not so after ${limit} s: ${expression}\n${await page('location.href+" "+document.body.innerText').catch(String)}\n${began()}`);};
 const home=`document.body?.innerText==='这是首页'`,chooser='location.pathname.endsWith("/find-webclient.html")&&!!window.api&&document.readyState==="complete"',result={};
 try{
  run('reverse','tcp:'+port,'tcp:'+port);run('shell','pm','clear',APP);launch();
  await until(chooser,30);
  await page(`api.settings.setValue('main','onboardingTour','off')`);
  await page(`api.system.finishServerSelection(${JSON.stringify(url+'/')},'custom',${JSON.stringify(url+PAGES[1])},'')`).catch(()=>{});
  await until(home,30);

  // Nobody there: said after three seconds, and the way out after ten.
  gone(true);launch();
  result.said=await see('服务器没有回应，正在再试…',9);result.chooser=await until(chooser,25);
  await until(`document.body.innerText.includes('连不上服务器。可能没有开机，或者网络断了。')`,27);
  assert.deepEqual(began(),[],'nothing got through');assert.ok(result.said>=2.8,'not before three seconds');
  // What the chooser goes by when it asks again by itself: the fifth value, the same words as on the desktop.
  const check=`new Promise(done=>{const told=(...values)=>{api.system.serverConnectivityResult.disconnect(told);done(values)};api.system.serverConnectivityResult.connect(told);api.system.checkServerConnectivity(${JSON.stringify(url)},true)})`;
  let asks=Date.now();const none=await page(check);result.checked=(Date.now()-asks)/1000;assert.deepEqual([none[1],none[4]],[false,'no-answer']);assert.ok(result.checked>5&&result.checked<12,'two questions, ten seconds at most');
  gone(false);assert.deepEqual((await page(check)).filter((_,at)=>at!==3),[url,true,url+'/web/index.html','']);gone(true);

  // There again before the ten seconds are over: the page comes, once, and is left alone.
  launch();await see('服务器没有回应，正在再试…',9);gone(false);result.back=await until(home,40);
  assert.equal(main(),1,'the page was asked for once');await delay(75000);
  assert.equal(main(),1,'and is never loaded again');assert.ok(await page(home));result.asked=began();

  // The server answers and its page does not come: once more after a minute.
  gone(true);hold=1;launch();await see('服务器没有回应，正在再试…',9);gone(false);
  result.again=await until(home,100);assert.equal(main(),2);assert.ok(result.again>60,'not before a minute');

  // In the background nobody is asked; whoever comes back finds the page.
  gone(true);launch();await see('服务器没有回应，正在再试…',9);run('shell','input','keyevent','3');await delay(1500);gone(false);asked=[];await delay(20000);
  const meanwhile=began().filter(x=>/Public/.test(x));assert.deepEqual(meanwhile,[],'asked in the background');
  run('shell','am','start','-n',APP+'/top.tigerest.theater.MainActivity');start=Date.now();result.returned=await until(home,30);
  console.log(JSON.stringify({passed:true,...result}));
 }finally{try{gone(false);}catch{}run('reverse','--remove','tcp:'+port);server.closeAllConnections();await new Promise(r=>server.close(r));}
})().catch(e=>{console.error(e);process.exitCode=1;});
