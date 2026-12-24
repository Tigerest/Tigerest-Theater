// What the window does around the native pages: layers, focus, keys, the one way back, remote control,
// zoom, the startup cover, reloads and the switch. The page and the stage are stand-ins.
const assert=require('node:assert/strict');
const path=require('node:path');
const {execFileSync}=require('node:child_process');
const {setTimeout:delay}=require('node:timers/promises');
const withNative=require('./native_pages_browser.cjs');
const {clientLog}=withNative;
const stage=path.join(__dirname,'fixtures/native-pages/shell/stage.qml');

const page=`<!doctype html><meta charset="utf-8"><title>fixture</title>
<style>html,body{margin:0;background:transparent}body.other{background:#3a6!important;min-height:100vh}#window{position:fixed;left:40px;top:40px;width:200px;height:100px;background:#fff;display:none}</style>
<body><div id="window"></div><script>
let epoch=0,native=null;
const asked=[],covers=[],answers={back:{handled:true}},keys=[];
let moved=0;
document.addEventListener('keydown',event=>keys.push(event.key));
document.addEventListener('mousemove',()=>++moved);
async function start(){
    native=(await window.apiPromise).nativePages;
    await window.TigerestNativePages?.ready;   // the client's own script asks too, and its refusal would end this page's
    window.api.system.hello('fixture');   // a remote's keys go to the page from now on
    native.requested.connect((from,id,method,json)=>{asked.push([method,JSON.parse(json)]);native.answer(from,id,true,JSON.stringify(answers[method]??{}));});
    native.covering.connect((from,on,name)=>{
        covers.push([on,name]);
        for(const node of [document.documentElement,document.body])on?node.style.setProperty('background','transparent','important'):node.style.removeProperty('background');
    });
    const answer=await new Promise(done=>native.attach({protocol:1,kind:'emby',version:'4.9.3.0',origin:location.origin,methods:['open','back','ui']},done));
    epoch=answer.epoch;
    return answer;
}
const say=(topic,data)=>native.publish(epoch,topic,JSON.stringify(data));
function show(name){document.body.className=name==='other'?'other':'';say('view',{seq:++show.seq,name,phase:'shown'});}
show.seq=0;
function open(input=true){document.getElementById('window').style.display='block';say('overlay',{open:true,input,why:'dialog'});}
function close(){document.getElementById('window').style.display='none';say('overlay',{open:false,input:false,why:''});}
</script></body>`;
const routes={'/':{type:'text/html; charset=utf-8',body:page}};
const SIGNED_IN={key:'a|s|u',signedIn:true};
// The keys of the system for a page back and forward; ctrl is Command on a Mac.
const [BACK,FORWARD]=process.platform==='darwin'?[['[','ctrl'],[']','ctrl']]:[['Left','alt'],['Right','alt']];
// Qt::PointingHandCursor, Qt::CrossCursor.
const HAND=13,CROSS=2;
const BLUE='#204060',RED='#c04020',WHITE='#ffffff',GREEN='#33aa66';

async function shell({call,evaluate,native,url,profile,render,process:client}){
    // The answer of a page that goes away may never come: asking again is quicker than the 15 s of call().
    const loadedAnew=async()=>{
        for(const end=Date.now()+20000;Date.now()<end;await delay(50))
            if(await Promise.race([evaluate('!window.old&&document.readyState==="complete"').catch(()=>false),delay(1000).then(()=>false)]))return true;
        return false;
    };
    const asked=()=>evaluate('asked.splice(0)');
    const told=async()=>(await native.evaluate('(() => { const list = asked; asked = []; return list })()')).value;
    const covered=async(name='home')=>{
        const answer=await evaluate('start()');
        assert.equal(answer.accepted,true,JSON.stringify(answer));
        await evaluate(`say('session',${JSON.stringify(SIGNED_IN)});show('${name}')`);
        return native.until(s=>s.active&&s.page===name,name+' is shown');
    };

    // ---- before anybody says anything ----
    let now=await native.state();
    assert.equal(now.enabled,true);
    assert.ok(now.stage,'the stage is there');
    assert.deepEqual([now.covering,now.active,now.web.enabled,now.web.z],[false,false,true,100]);
    const chrome=now.window.chrome;
    now=await native.until(s=>!s.startupCover,'the startup cover goes without a native page');

    // ---- it covers ----
    now=await covered();
    assert.deepEqual([now.web.enabled,now.web.visible,now.web.z,now.web.focus],[false,true,100,false]);
    assert.equal(now.focus.name,'list','the stage has the keyboard');
    assert.deepEqual(await evaluate('covers.splice(0)'),[[true,'home']]);
    assert.equal(await evaluate('document.hidden'),false,'the page goes on running');
    const square=(await native.find('square'))[0];
    assert.deepEqual([square.x,square.y],[40,40+chrome],'right below the title bar');
    const spots=[[60,60+chrome],[600,400]];
    const painted=async(expected,what)=>{
        let seen;
        for(let i=0;i<40;i++,await delay(50))if(String(seen=await native.colours(spots))===String(expected))return;
        assert.deepEqual(seen,expected,what);
    };
    await painted([RED,BLUE],'the native page');
    await native.clickItem('square');
    assert.deepEqual(await told(),['click']);

    // ---- one way back ----
    await native.key('Escape');
    assert.deepEqual(await told(),['back']);
    assert.deepEqual(await asked(),[['back',{}]]);
    await native.evaluate('menuOpen = true');
    await native.key('Escape');
    assert.equal((await native.state()).stage.menuOpen,false);
    assert.deepEqual([await told(),await asked()],[['back'],[]],'what is open in the stage closes first');
    for(const back of [()=>native.key('Backspace'),()=>native.key(...BACK),()=>native.key('Back'),()=>native.click(600,400,'back'),()=>native.host(['back'])]){
        await back();
        assert.deepEqual([await told(),await asked()],[['back'],[['back',{}]]],String(back));
    }
    await native.evaluate('field.forceActiveFocus()');
    await native.type('ab/');
    await native.key('Backspace');
    assert.equal((await native.state()).stage.text,'ab','a text field keeps its keys');
    assert.deepEqual([await told(),await asked()],[[],[]]);
    await native.key('Escape');
    assert.deepEqual([await told(),await asked()],[['back'],[['back',{}]]]);
    await native.evaluate('menuOpen = false, asked = []');
    assert.deepEqual(await evaluate('keys.splice(0)'),[],'the page hears no key');

    // ---- the client's keys, remote control ----
    await native.key(',','ctrl');await native.key('O','ctrl');
    assert.deepEqual(await asked(),[['ui',{open:'settings'}],['ui',{open:'localFiles'}]]);
    await native.evaluate('(list => list.forceActiveFocus())(children[2])');
    await native.key('/');
    await native.host(['left','play_pause','home','search']);
    assert.deepEqual(await told(),['search','left','home','search']);
    assert.deepEqual(await asked(),[['open',{to:'home'}]],'only what the stage left alone');

    // ---- zoom ----
    await native.key('=','ctrl');
    now=await native.until(s=>s.web.zoom===1.1,'Ctrl+= zooms');
    assert.equal(now.stage.zoom,1.1);
    await native.wheel(600,400,-2,'ctrl');
    now=await native.until(s=>s.web.zoom===0.9,'Ctrl+wheel zooms');
    await native.key('0','ctrl');
    await native.until(s=>s.web.zoom===1&&s.stage.zoom===1,'Ctrl+0');

    if(await native.pinch(600,400,1.5)){
        now=await native.until(s=>s.web.zoom>1.4,'two fingers on a touchpad zoom');
        assert.deepEqual([now.web.zoom,now.stage.zoom],[1.5,1.5]);
        await native.pinch(600,400,1/1.5);
        await native.until(s=>s.web.zoom===1&&s.stage.zoom===1,'and back');
        // Fingers that rest between two steps do not throw the page to and fro.
        await native.pinch(600,400,[1.0516]);
        assert.equal((await native.state()).web.zoom,1);
        await native.pinch(600,400,[1.08,1/1.04]);
        assert.equal((await native.state()).web.zoom,1.1);
        await native.key('0','ctrl');
        await native.until(s=>s.web.zoom===1,'Ctrl+0 after the pinch');
        // A mouse button in the middle of one, or after one that the system takes back. Again and again: each leaves its mark in Qt.
        for(const goesOn of [true,true,false,false,true]){
            await native.pinch(600,400,[1.1,1.1,1.1,1.1],'start');
            assert.equal((await native.state()).web.zoom,1.5);
            await native.press(600,400,'right');
            await native.pinch(600,400,[.95,.95,.95,.95,.95],'middle');
            assert.equal((await native.state()).web.zoom,1.5,'the page rests while the button is down');
            await native.move(601,400);
            assert.equal((await native.state()).web.zoom,1.5,'and does not jump when the mouse moves');
            await native.release(600,400,'right');
            assert.equal((await native.state()).web.zoom,1.5);
            if(goesOn)await native.pinch(600,400,[1.02],'rest');
            assert.equal((await native.state()).web.zoom,1.5);
            await native.key('0','ctrl');
            await native.until(s=>s.web.zoom===1,'Ctrl+0 after the button');
        }
        // As far as it goes.
        await native.pinch(600,400,0.1);
        assert.equal((await native.state()).web.zoom,0.25);
        await native.key('0','ctrl');
        await native.until(s=>s.web.zoom===1,'Ctrl+0 after the smallest');
    }else assert.ok(!['win32','darwin'].includes(process.platform),'the pinch was not sent');

    // ---- the pointer in the TV layout ----
    assert.equal((await native.state()).window.pointer,true);
    await native.move(600,400);
    await native.evaluate('pointerRests.interval = 700','nativePointer');
    await evaluate(`say('prefs',{layout:'tv'})`);
    await native.until(s=>!s.window.pointer,'hidden until it is moved, as Emby has it');
    await native.move(604,404);
    assert.equal((await native.state()).window.pointer,false,'a table that shakes is no movement');
    await native.move(640,440);
    assert.equal((await native.state()).window.pointer,true);
    await native.until(s=>!s.window.pointer,'nobody has moved it for a while');
    await evaluate(`say('prefs',{layout:'desktop'})`);
    await native.until(s=>s.window.pointer,'only there');
    await evaluate(`say('prefs',{})`);

    // ---- a window of the page above it ----
    await evaluate('covers.length=0,open()');
    now=await native.until(s=>!s.active,'the window of the page has the input');
    assert.deepEqual([now.covering,now.web.enabled,now.web.z,now.web.focus],[true,true,160,true]);
    assert.deepEqual(await evaluate('covers'),[],'its own pages stay hidden');
    await painted([WHITE,BLUE],'the window over the native page');
    await native.host(['left']);
    assert.deepEqual(await told(),[]);
    await evaluate('close()');
    now=await native.until(s=>s.active,'and gives it back');
    assert.deepEqual([now.web.enabled,now.web.z,now.focus.name],[false,100,'list']);
    await native.move(120,90+chrome);
    await native.until(s=>s.stage.over&&s.window.cursor===HAND,'the pointer is on the square');
    await evaluate('open(false)');
    now=await native.until(s=>s.web.z===160,'a toast is seen');
    assert.deepEqual([now.active,now.web.enabled,now.focus.name],[true,false,'list']);
    // The view lies above the page then, and the pointer is still the page's.
    await native.move(124,92+chrome);await delay(120);
    now=await native.state();
    assert.deepEqual([now.stage.over,now.window.cursor],[true,HAND],'the pointer under a toast');
    await native.move(500,400);await native.until(s=>!s.stage.over&&s.window.cursor!==HAND,'off the square');
    await native.clickItem('square');
    assert.deepEqual(await told(),['click'],'and takes no click');
    await evaluate('close()');
    await native.until(s=>s.web.z===100,'the toast is gone');
    // A window of the page has the pointer all the same.
    await evaluate(`document.documentElement.style.cursor='crosshair';moved=0;open()`);
    await native.until(s=>!s.active,'a window after the toast');
    for(let i=0;i<40&&(await native.state()).window.cursor!==CROSS;i++){await native.move(80+i%2*8,90+chrome);await delay(50);}
    assert.equal((await native.state()).window.cursor,CROSS,'the pointer is the web page\'s');
    assert.ok(await evaluate('moved')>0,'and it hears of it');
    await evaluate(`document.documentElement.style.cursor='';close()`);
    await native.until(s=>s.active,'the native page again');

    const set=(name,value)=>native.evaluate(`hostWindow.${name} = ${value}`,'windowChrome');
    // ---- a local film hides the web view: its old picture is not raised with the next window ----
    await evaluate('window.apiPromise.then(api=>{api.player.setVideoOnlyMode(true);return true})');
    await native.until(s=>!s.web.visible,'only the video');
    assert.equal((await native.evaluate('hostWindow.webStale','windowChrome')).value,true);
    await evaluate('window.apiPromise.then(api=>{api.player.setVideoOnlyMode(false);open();return true})');
    await native.until(s=>s.web.z===160,'the window after it');
    await set('webStale',true);
    now=await native.state();
    assert.deepEqual([now.web.z,now.active,now.web.enabled],[100,false,true],'it waits below, with the keys');
    await set('webStale',false);
    assert.equal((await native.state()).web.z,160);
    await evaluate('close()');
    await native.until(s=>s.active,'and it is gone');

    // ---- playback, professional mode ----
    await set('nativeVideoVisible',true);
    now=await native.state();
    // With a window of its own for the video both pages stay under it; where Qt draws it (on Linux, and as a setting elsewhere) they go.
    const own=(await native.evaluate('video.nativeGpuNext','windowChrome')).value;
    assert.equal(own,process.platform!=='linux'&&render!=='libmpv');
    assert.deepEqual([now.active,now.web.enabled,now.web.visible,(await native.find('square')).length],[false,false,own,own?1:0],'the pages while a video is shown');
    await native.key('Escape');
    assert.deepEqual([await told(),await asked()],[[],[]]);
    await set('nativeVideoVisible',false);
    now=await native.state();
    assert.deepEqual([now.active,now.web.enabled,now.focus.name,now.stage.ring],[true,false,'list',false],'the keyboard comes back after playback');
    // Whoever had started it with the keyboard sees where he is.
    await native.evaluate('marked = true');
    await set('nativeVideoVisible',true);await set('nativeVideoVisible',false);
    assert.equal((await native.state()).stage.ring,true,'with the ring it had');
    await native.evaluate('marked = false');
    await evaluate('covers.length=0');
    await native.evaluate('hostWindow.proVideoRect = Qt.rect(0, 0, 640, 360)','windowChrome');
    await set('proModeActive',true);
    await set('nativeVideoVisible',true);
    now=await native.state();
    assert.deepEqual([now.covering,now.active,now.web.enabled],own?[false,false,true]:[true,false,false],'professional mode is a web page, and needs that window');
    await set('nativeVideoVisible',false);
    await set('proModeActive',false);
    assert.equal((await native.state()).active,true);
    assert.deepEqual(await evaluate('covers'),own?[[false,''],[true,'home']]:[]);

    // ---- a page of the web ----
    await evaluate(`show('other')`);
    now=await native.until(s=>!s.covering,'the page itself');
    assert.deepEqual([now.active,now.web.enabled,now.web.focus],[false,true,true]);
    await painted([GREEN,GREEN],'the page itself');
    for(let i=0;i<20&&(await native.find('square')).length;i++)await delay(50);
    assert.equal((await native.find('square')).length,0,'nothing is left to paint');
    await native.key(...BACK);
    assert.deepEqual([await told(),await asked()],[[],[]],'back is the history of the view here, as ever');
    // Pages a native page opened were never clicked on: Chromium's own Back would leave the document.
    await evaluate(`history.pushState(1,'','#one');history.pushState(2,'','#two')`);
    await native.key(...BACK);
    for(let i=0;i<40&&await evaluate('location.hash')!=='#one';i++)await delay(50);
    assert.equal(await evaluate('location.hash'),'#one');
    await native.key(...FORWARD);
    for(let i=0;i<40&&await evaluate('location.hash')!=='#two';i++)await delay(50);
    assert.equal(await evaluate('location.hash'),'#two');

    // ---- another document ----
    await evaluate(`show('home');window.old=true`);
    await native.until(s=>s.active,'home again');
    const before=(await native.state()).epoch;
    await native.key('F5');
    assert.ok(await loadedAnew());
    now=await native.state();
    assert.deepEqual([now.connected,now.covering,now.active],[false,false,false],'nothing of the old page is left');
    now=await covered('wall');
    assert.equal(now.epoch,before+1);
    // An aborted navigation, such as a download, is no other page.
    // ---- the page's process ends ----
    await evaluate('window.old=true');
    if(process.platform==='linux'){
        // Page.crash leaves the process there, busy for ever. It is a child of a zygote, and that one of the client.
        const below=pid=>{try{return execFileSync('pgrep',['-P',String(pid)],{encoding:'utf8'}).trim().split('\n').map(Number);}catch{return [];}};
        for(const page of below(client.pid).flatMap(below))process.kill(page,'SIGKILL');
    }else call('Page.crash').catch(()=>{});
    await delay(300);
    assert.ok(await loadedAnew(),'it is loaded again');
    assert.match(clientLog(profile),/The web page's process ended/);
    await covered('item');

    // ---- the switch ----
    await evaluate(`window.old=true;api.settings.setValue('main','nativePages',false)`);
    assert.ok(await loadedAnew());
    assert.deepEqual(await evaluate(`start().then(({accepted,reason})=>({accepted,reason}))`),{accepted:false,reason:'off'});
    now=await native.state();
    assert.deepEqual([now.enabled,now.stage,now.covering,now.web.enabled,now.web.z],[false,null,false,true,100]);
    await evaluate(`window.old=true;api.settings.setValue('main','nativePages',true)`);
    assert.ok(await loadedAnew());
    await covered();
    console.log('native pages: the window around them');
}

async function broken({evaluate,native,profile}){
    const now=await native.until(s=>!s.startupCover,'the web page is shown');
    assert.deepEqual([now.enabled,now.stage],[false,null]);
    assert.equal((await evaluate('start()')).reason,'stage');
    const log=clientLog(profile);
    assert.equal(log.match(/Native pages are off, the web pages are used/g)?.length,1);
    console.log('native pages: a stage that does not load leaves the web pages');
}

// The bar is made before the window is full screen, and hears of it after all: the button leaves full screen at once.
async function startedFull({evaluate,native}){
    const full=()=>evaluate('window.apiPromise.then(api=>new Promise(done=>api.window.isFullScreen(done)))');
    await native.until(s=>!s.startupCover&&s.stage,'the bar is there');
    for(const end=Date.now()+5000;!await full()&&Date.now()<end;)await delay(40);
    assert.equal(await full(),true,'the client starts in full screen');
    await native.until(s=>s.stage.full===true,'the button knows it');
    assert.equal((await evaluate('start()')).accepted,true);
    await evaluate(`say('session',${JSON.stringify(SIGNED_IN)});show('home')`);
    await native.until(s=>s.active,'the bar is shown');
    for(const wanted of [false,true]){
        assert.equal(await native.clickItem('bar-full'),true);
        await native.until(s=>s.stage.full===wanted,'the button says '+wanted);
        assert.equal(await full(),wanted,'the window is '+(wanted?'':'not ')+'full screen');
        assert.equal(await native.clickItem('bar-minimize'),wanted&&process.platform!=='darwin','minimized from here in full screen only');
        if(!wanted||process.platform==='darwin')continue;
        for(const end=Date.now()+5000;(await native.evaluate('mainWindow.visibility')).value!==3;await delay(40))assert.ok(Date.now()<end,'minimized');
        await evaluate('window.apiPromise.then(api=>api.window.raiseWindow());0');
        for(const end=Date.now()+5000;!await full();await delay(40))assert.ok(Date.now()<end,'full screen again');
        assert.equal((await native.state()).stage.full,true);
    }
    console.log('native pages: the button of full screen when the client starts in it');
}

(async()=>{
    await withNative(routes,shell,{stage,shots:process.env.TIGEREST_SHELL_SHOTS||''});
    if(process.platform!=='linux')await withNative(routes,browser=>shell({...browser,render:'libmpv'}),{stage,settings:{mpv:{renderBackend:'libmpv'}}});
    await withNative(routes,startedFull,{stage:path.join(__dirname,'fixtures/native-pages/shell/bar.qml'),settings:{home:{startupFullscreen:true}}});
    await withNative(routes,broken,{stage:path.join(__dirname,'fixtures/native-pages/shell/none.qml')});
})().catch(error=>{console.error(error);process.exitCode=1;});
