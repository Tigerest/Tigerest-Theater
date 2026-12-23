// Both halves of the bridge at work: native/nativePages.js as the client injects it, src/ui/NativePages.cpp,
// a stage that stands in for the native pages (fixtures/native-pages/shell) and a page that stands in for Emby.
const assert=require('node:assert/strict'),path=require('node:path');
const {setTimeout:delay}=require('node:timers/promises');
const withNative=require('./native_pages_browser.cjs');
const fixtures=path.join(__dirname,'fixtures/native-pages');
const page=`<!doctype html><meta charset="utf-8"><style>body{margin:0;background:#3a6;color:#eee;font:16px system-ui}.hide{display:none!important}</style><main id="pages"></main><script>
window.TigerestCommunityMessages=undefined;
window.TigerestServer={kind:'emby',version:'4.9.3.0',ready:Promise.resolve('emby'),identity:{name:'测试'},fields:name=>name,itemRoute:id=>'/item?id='+id};
window.TigerestHomeModel={current:{state:'ready'}};</script><script src="/emby.js"></script>`;
const routes={'/':{type:'text/html; charset=utf-8',body:page},'/emby.js':{path:path.join(fixtures,'bridge/emby.js')}};

withNative(routes,async({evaluate,native})=>{
    const until=async(expression,ms=5000)=>{for(const end=Date.now()+ms;;await delay(30)){const value=await evaluate(expression).catch(()=>null);if(value)return value;if(Date.now()>end)throw Error('timed out: '+expression+' '+JSON.stringify(await native.state()));}};
    // Asked in QML; the answer comes the same way back.
    const ask=async(method,args={})=>{
        await native.evaluate(`(asked=[],nativePages.call(${JSON.stringify(method)},${JSON.stringify(args)},(ok,result)=>{asked=[ok,result]}))`);
        for(let i=0;i<250;i++,await delay(20)){const {value}=await native.evaluate('asked');if(value?.length===2)return value;}
        throw Error('no answer to '+method);
    };
    let now=await native.until(s=>s.active&&s.page==='home','the home is covered');
    assert.deepEqual(await evaluate(`[TigerestNativePages.enabled(),TigerestNativePages.active(),TigerestNativePages.page(),document.documentElement.classList.contains('tg-native-cover'),seen(document.querySelector('.stubborn'))]`),[true,true,'home',true,false]);
    const {value:session}=await native.evaluate('nativePages.session');assert.equal(session.signedIn,true);assert.equal(session.kind,'emby');assert.equal(session.serverName,'测试');
    for(const name of ['view','prefs','bar','overlay'])assert.ok((await native.evaluate(`Object.keys(nativePages.${name}).length`)).value,name);
    // Going somewhere, and back.
    let [ok,answer]=await ask('open',{to:'item',id:'show',origin:'detail'});assert.deepEqual([ok,answer.moved],[true,true]);
    now=await native.until(s=>s.active&&s.page==='item','the work');assert.equal(now.view.itemId,'show');
    [ok,answer]=await ask('open',{to:'path',path:'//elsewhere'});assert.deepEqual([ok,answer.code],[false,'invalid']);
    [ok,answer]=await ask('anchors',{detail:{x:1,y:2,w:3,h:4}});assert.equal(ok,true);assert.equal(await evaluate('TigerestNativePages.anchor("detail").w'),3);
    // The comments over it: the page's view comes to the front and takes the keys, then goes behind again.
    await until('document.querySelectorAll("#tigerest-community .tc-card").length===12');
    [ok,answer]=await ask('ui',{open:'comments',id:'show'});assert.deepEqual([ok,answer.opened],[true,true]);
    now=await native.until(s=>s.web.z===160&&!s.active,'the comments are in front');assert.equal(now.covering,true);assert.equal(now.overlay.why,'comments');assert.equal(await evaluate('TigerestNativePages.active()'),false);
    await delay(250);
    // Beside the drawer: the blue of the stage, 60 % darker under the drawer's backdrop.
    const [left]=await native.colours([[300,400]]),parts=[1,3,5].map(at=>parseInt(left.slice(at,at+2),16));
    assert.ok([13,26,38].every((want,index)=>Math.abs(parts[index]-want)<=3),'the native page shows beside the drawer: '+left);
    if(process.env.TIGEREST_SHOTS)await native.grab('comments-over-native');
    // Emby would hear the Escape that closes one of the client's dialogs as Back.
    await evaluate(`window.heard=[];document.addEventListener('keydown',event=>heard.push(event.key));0`);
    await native.key('Escape');now=await native.until(s=>s.active&&s.web.z===100,'the comments are gone');assert.deepEqual(await evaluate('heard'),[]);assert.equal(await evaluate('!!document.getElementById("tigerest-community-drawer")'),false);assert.deepEqual((await native.evaluate('asked')).value.filter(one=>one==='back'),[],'Esc went to the drawer only');
    // The tour over a native page takes the keys of a remote too.
    await evaluate(`Object.assign(TigerestTour.debug,{stepWaitMs:300});TigerestTour.start('replay');0`);await native.until(s=>s.overlay.why==='tour'&&!s.active,'the tour is in front');await until('TigerestTour.current?.id==="welcome"');
    await evaluate('TigerestTour.close()');await native.until(s=>s.active,'the tour is gone');
    [ok,answer]=await ask('back');assert.deepEqual([ok,answer.handled],[true,true]);await native.until(s=>s.active&&s.page==='home','home again');
    // A page that the native side does not draw.
    await evaluate(`go('/other')`);await native.until(s=>!s.covering&&s.web.enabled,'a page of the web');assert.deepEqual(await evaluate(`[TigerestNativePages.covering(),seen(document.querySelector('.view:not(.hide) .stubborn'))]`),[false,true]);
    console.log('native pages: both halves of the bridge');
},{stage:path.join(fixtures,'shell/stage.qml'),shots:process.env.TIGEREST_SHOTS||''}).catch(error=>{console.error(error);process.exitCode=1;});
