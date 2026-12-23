// Isolated Chromium/QtWebEngine fixture host; never uses an Emby account.
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const http=require('node:http');
const net=require('node:net');
const os=require('node:os');
const {spawn}=require('node:child_process');
const {randomInt}=require('node:crypto');
const {once}=require('node:events');
const {setTimeout:delay}=require('node:timers/promises');
// The Mac client logs under ~/Library/Logs, one folder per profile id; the
// other platforms log inside the profile.
const macLogFolders=profile=>process.platform!=='darwin'||!fs.existsSync(path.join(profile,'profiles'))?[]:
    fs.readdirSync(path.join(profile,'profiles')).filter(id=>/^[0-9a-f]{32}$/.test(id))
        .map(id=>path.join(os.homedir(),'Library/Logs/Tigerest Theater/profiles',id));
const configVersion=JSON.parse(fs.readFileSync(path.resolve(__dirname,'../resources/settings/settings_description.json'),'utf8')).find(section=>section.section==='__meta__').version;

// On Windows the local dynamic range can include e.g. 2049. Chromium
// and fetch both reject that port, even for a loopback-only fixture.
async function listenLocal(server) {
    for (let attempt=0;;attempt++) {
        try {
            server.listen(randomInt(49152,65536),'127.0.0.1');
            await once(server,'listening');
            return server.address().port;
        } catch (error) {
            if (attempt>=15 || !['EADDRINUSE','EACCES'].includes(error.code)) throw error;
        }
    }
}

// Two clients of one profile name are one client: the second hands over and goes ("browser exited (0)"). Each checkout
// has a name of its own and each test in it another; TIGEREST_FIXTURE_PROFILE=MessagesFixture2 is for the checkout's.
const short=(text,length)=>require('node:crypto').createHash('sha1').update(text.toLowerCase()).digest('hex').slice(0,length);
const PROFILE=(process.env.TIGEREST_FIXTURE_PROFILE||'MessagesFixture-'+short(path.resolve(__dirname),8))+'-'+short(path.basename(process.argv[1]||''),4);

module.exports=async function withBrowser(routes,work,{settings={},gpu=false,visible=false,prepareProfile,startupTimeout,args:extraArgs=[],maximized=false}={}){
    if(process.env.TIGEREST_ANDROID_FIXTURE) return require('../android/tests/android_browser.cjs')(routes,work,{settings});
    const executable=process.argv[2]?path.resolve(process.argv[2]):null,webengine=process.argv.includes('--webengine');
    assert.ok(executable&&fs.existsSync(executable),'supply a browser executable');
    const server=http.createServer((req,res)=>{
        const route=routes[new URL(req.url,'http://fixture').pathname];
        if(!route){res.writeHead(404);res.end();return;}
        res.setHeader('Content-Type',route.type||'text/javascript; charset=utf-8');
        for(const [name,value] of Object.entries(route.headers||{}))res.setHeader(name,value);
        res.end(route.path?fs.readFileSync(route.path):route.body);
    });
    const url='http://127.0.0.1:'+await listenLocal(server);
    const profile=fs.mkdtempSync(path.join(os.tmpdir(),'tigerest-messages-'));
    let child,socket;
    try{
    if(webengine){
        const id=require('node:crypto').randomUUID().replaceAll('-','');
        const folder=path.join(profile,'profiles',id);fs.mkdirSync(folder,{recursive:true});
        fs.writeFileSync(path.join(folder,'profile.json'),JSON.stringify({name:PROFILE}));
        // Match CMakeModules/NameConfiguration.cmake on each native platform.
        const settingsFile=path.join(folder,['win32','darwin'].includes(process.platform)?'Tigerest Theater.conf':'tigerest-theater.conf');
        // The first-run usage tour stays off unless a test asks for it, and so does the movement of
        // windows and lists: a check reads the page right after an action. The native pages are asked for
        // with native_pages_browser.cjs; everything else here checks the web pages.
        fs.writeFileSync(settingsFile,JSON.stringify({version:configVersion,sections:{
            ...settings,appearance:{motion:'off',...settings.appearance},main:{onboardingTour:'off',nativePages:false,...settings.main,enableWindowsTrayIcon:false},path:{...settings.path,startupurl_desktop:url}}}));
        // Restore maximized; keys mirror WindowManager::configKeyPrefix for multi-screen setups.
        if(maximized)fs.writeFileSync(path.join(folder,'storage.json'),JSON.stringify({version:configVersion,sections:{state:Object.fromEntries([2,3,4].map(n=>[n+' screens: Window-Maximized',true]))}}));
        if(prepareProfile)await prepareProfile(profile,folder,settingsFile);
    }
    const listener=net.createServer();
    const port=await listenLocal(listener);
    await new Promise(r=>listener.close(r));
    // QML parse errors are warnings; include them in captured startup failures.
    const args=webengine?['--config-dir',profile,'--profile',PROFILE,'--log-level','warn',...(gpu?[]:['--disable-gpu']),...extraArgs,'--remote-debugging-port','127.0.0.1:'+port]
        :[...(visible?[]:['--headless']),...(gpu?[]:['--disable-gpu']),
            '--no-first-run','--no-default-browser-check',...extraArgs,
            '--remote-debugging-port='+port,'--user-data-dir='+profile,url];
    // Edge's compatibility launcher can exit while a second process keeps
    // the fixture profile locked. Keep the process we spawn responsible for it.
    const skipRelaunch='--edge-skip-compat-layer-relaunch';
    if(!webengine && process.platform==='win32' && path.basename(executable).toLowerCase()==='msedge.exe' &&
        !extraArgs.includes(skipRelaunch)) args.unshift(skipRelaunch);
    child=spawn(executable,args,{stdio:['ignore','pipe','pipe'],windowsHide:!visible,cwd:path.dirname(executable)});
    let startup='';child.stdout.on('data',d=>startup=(startup+d).slice(-2000));child.stderr.on('data',d=>startup=(startup+d).slice(-2000));
        // On macOS Qt can start DevTools well before the first page appears.
        // Keep the port and the page on one budget, separate from UI assertions.
        if(startupTimeout===undefined)startupTimeout=webengine&&process.platform==='darwin'?30000:12000;
        const started=Date.now(),startupDeadline=started+startupTimeout;
        let devToolsReady;
        while(Date.now()<startupDeadline){
            assert.ok(child.exitCode===null&&child.signalCode===null,'browser exited ('+(child.signalCode??child.exitCode)+'): '+startup);
            try{
                await fetch('http://127.0.0.1:'+port+'/json/list');devToolsReady=Date.now()-started;break;
            }catch{await delay(100);}
        }
        let page;
        while(Date.now()<startupDeadline){
            const pages=await(await fetch('http://127.0.0.1:'+port+'/json/list')).json();
            page=pages.find(p=>p.type==='page');if(page)break;await delay(100);
        }
        assert.ok(page,`browser page available: elapsed ${Date.now()-started}ms, DevTools ${devToolsReady===undefined?'unavailable':devToolsReady+'ms'}\n`+startup);
        socket=new WebSocket(page.webSocketDebuggerUrl);
        await new Promise((r,j)=>{socket.addEventListener('open',r,{once:true});socket.addEventListener('error',j,{once:true});});
        let id=0;const pending=new Map();
        socket.addEventListener('message',e=>{
            const m=JSON.parse(e.data),entry=pending.get(m.id);
            if(entry){pending.delete(m.id);m.error?entry.reject(Error(m.error.message)):entry.resolve(m.result);}
        });
        const call=(method,params={})=>new Promise((resolve,reject)=>{
            const current=++id,timer=setTimeout(()=>{pending.delete(current);reject(Error(method+' timeout'));},15000);
            pending.set(current,{resolve:v=>{clearTimeout(timer);resolve(v);},reject:e=>{clearTimeout(timer);reject(e);}});
            socket.send(JSON.stringify({id:current,method,params}));
        });
        const evaluate=async expression=>{
            if(process.env.TIGEREST_BROWSER_TRACE) console.log('fixture evaluate:',expression);
            const r=await call('Runtime.evaluate',{expression,awaitPromise:true,returnByValue:true});
            if(r.exceptionDetails)throw Error(JSON.stringify(r.exceptionDetails));
            return r.result.value;
        };
        await call('Page.navigate',{url});
        for(let i=0;i<100;i++){if(await evaluate('document.readyState==="complete"'))break;await delay(50);}
        // Native macOS windows launched directly can remain behind the runner's
        // desktop. Give the fixture a foreground WebContents before testing
        // animation frames and short asynchronous bridge callbacks.
        await call('Page.bringToFront');
        await call('Emulation.setFocusEmulationEnabled',{enabled:true});
        await work({url,call,evaluate,webengine,process:child,profile,port});
    }finally{
        socket?.close();
        if(child&&child.exitCode===null&&child.signalCode===null){const exited=new Promise(r=>child.once('exit',r));child.kill();const hard=setTimeout(()=>child.kill('SIGKILL'),10000);await exited;clearTimeout(hard);}
        server.closeAllConnections();
        await new Promise(r=>server.close(r));await delay(150);
        assert.equal(path.dirname(path.resolve(profile)),path.resolve(os.tmpdir()));
        assert.ok(path.basename(profile).startsWith('tigerest-messages-'));
        // This run's log folders would otherwise pile up in the user's Logs.
        for(const folder of macLogFolders(profile))fs.rmSync(folder,{recursive:true,force:true});
        fs.rmSync(profile,{recursive:true,force:true,maxRetries:10,retryDelay:200});
    }
};
// Frame-precise motion checks need a hardware GPU. A software renderer (CI under
// Xvfb) runs at a handful of frames per second, so the transitions take their
// designed late-target fallback depending on timing. Such runs report CTest's
// skip code instead of a result.
module.exports.SKIP_CODE=77;
// The page as 动态效果 = level makes it: a stand-in for what liveMotion.js says and writes, also where that is not
// loaded. Without a level the page has its own again. liveMotion.js hears of the system's switch some frames after
// Emulation.setEmulatedMedia and writes its own answer then: the level that is set here is put back at once.
module.exports.setMotion=(evaluate,level='')=>evaluate(`(()=>{
    window.motionBefore??={own:window.TigerestMotion};const own=motionBefore.own,level=${JSON.stringify(level)};
    window.TigerestMotion=level?{...own,level:()=>level}:own;
    window.motionHeld?.disconnect();window.motionHeld=null;
    const name='data-tigerest-motion',root=document.documentElement,hold=()=>{if(root.getAttribute(name)!==level)root.setAttribute(name,level);};
    if(level){hold();(window.motionHeld=new MutationObserver(hold)).observe(root,{attributes:true,attributeFilter:[name]});}
    else{document.documentElement.removeAttribute('data-tigerest-motion');own?.refresh();delete window.motionBefore;}
})()`);
// Everything the client under test has logged so far.
module.exports.clientLog=profile=>[...fs.readdirSync(profile,{recursive:true}).map(file=>path.join(profile,file)),
    ...macLogFolders(profile).map(folder=>path.join(folder,'Tigerest Theater.log'))]
    .filter(file=>['Tigerest Theater.log','tigerest-theater.log'].includes(path.basename(file))&&fs.existsSync(file))   // the second on Linux
    .map(file=>fs.readFileSync(file,'utf8')).join('\n');
module.exports.softwareRenderer=async evaluate=>{
    const renderer=await evaluate(`(()=>{const gl=document.createElement('canvas').getContext('webgl');if(!gl)return 'no WebGL';
        const info=gl.getExtension('WEBGL_debug_renderer_info');return String(gl.getParameter(info?info.UNMASKED_RENDERER_WEBGL:gl.RENDERER));})()`);
    console.log('renderer: '+renderer);
    return /SwiftShader|llvmpipe|softpipe|lavapipe|Software|no WebGL/i.test(renderer)?renderer:null;
};
