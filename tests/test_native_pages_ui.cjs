// native/nativePages.js in a real browser, with a fake native side and a fake Emby: what is hidden and what
// stays visible under a native page, windows told the moment they open, the comments as a drawer, and the
// first-run tour on places that the native page tells. The page's own scripts are loaded by the fixture
// (after the client's, in the client); nothing here talks to a server.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const {setTimeout:delay}=require('node:timers/promises');
const withBrowser=require('./community_browser.cjs');

const page=`<!doctype html><html style="background:#102030"><meta charset="utf-8"><style>body{margin:0;background:#203040;color:#eee;font:16px system-ui}.stubborn{visibility:visible}.hide{display:none!important}</style>
<header class="skinHeader"><button>顶栏</button></header><main id="pages"></main>
<script src="/setup.js"></script><script src="/liveMotion.js"></script><script src="/communityClient.js"></script><script src="/communityPublicClient.js"></script><script src="/communityPlugin.js"></script><script src="/nativePages.js"></script><script src="/onboardingTour.js"></script><script src="/emby.js"></script><script src="/start.js"></script>`;
const setup=`
for(const name of ['TigerestNativePages','TigerestTour','TigerestMotion','_communityPlugin','_nativePagesPlugin','TigerestCommunityAccount','TigerestCommunityMessages'])delete window[name];
window.jmpInfo||={settings:{main:{},appearance:{motion:'off'}},settingsUpdate:[]};
const signal=()=>{const list=[];return {connect:fn=>list.push(fn),disconnect(){},emit:(...args)=>list.forEach(fn=>fn(...args))};};
window.native={requested:signal(),cancelled:signal(),covering:signal(),sent:[],answers:{},attach:(info,done)=>setTimeout(()=>done({accepted:true,epoch:3}),0),
 publish(epoch,topic,json){this.sent.push([topic,JSON.parse(json)]);},answer(epoch,id,ok,json){this.answers[id]={ok,data:JSON.parse(json)};}};
window.apiPromise=Promise.resolve({nativePages:native,player:{windowVisible:signal()}});window.api=undefined;
window.TigerestServer={kind:'emby',version:'4.9.3',ready:Promise.resolve('emby'),identity:{name:'测试'},fields:name=>name,itemRoute:id=>'/item?id='+id};
window.TigerestHomeModel={current:{state:'ready'}};`;
const start=`
window.cover=name=>native.covering.emit(3,!!name,name||'');window.overlay=()=>native.sent.filter(([topic])=>topic==='overlay').at(-1)?.[1];
let count=0;window.ask=async(name,args)=>{const id='q'+ ++count;native.requested.emit(3,id,name,JSON.stringify(args||{}));for(let i=0;i<200&&!native.answers[id];i++)await new Promise(done=>setTimeout(done,20));return native.answers[id];};
window.started=true;`;
const scripts=['liveMotion','communityClient','communityPublicClient','communityPlugin','nativePages','onboardingTour'];
const routes={'/':{type:'text/html',body:page},'/setup.js':{body:setup},'/start.js':{body:start},'/emby.js':{path:path.join(__dirname,'fixtures/native-pages/bridge/emby.js')},...Object.fromEntries([...scripts,'webAppearance','ambientBackdrop'].map(name=>['/'+name+'.js',{path:path.join(__dirname,'../native',name+'.js')}]))};

withBrowser(routes,async({call,evaluate})=>{
    const until=async(expression,ms=6000)=>{for(const end=Date.now()+ms;;await delay(30)){const value=await evaluate(expression).catch(()=>null);if(value)return value;if(Date.now()>end)throw Error('timed out: '+expression+'\n'+JSON.stringify(await evaluate('({overlay:overlay(),tour:window.TigerestTour?.current,asked,panel:document.querySelector(".tc-status")?.textContent,cards:document.querySelectorAll(".tc-card").length})')));}};
    const key=async(name,code)=>{for(const type of ['rawKeyDown','keyUp'])await call('Input.dispatchKeyEvent',{type,key:name,code:name,windowsVirtualKeyCode:code,nativeVirtualKeyCode:code});};
    const shot=async name=>{if(!process.env.TIGEREST_SHOTS)return;const {data}=await call('Page.captureScreenshot',{format:'png'});fs.writeFileSync(path.join(process.env.TIGEREST_SHOTS,name+'.png'),Buffer.from(data,'base64'));};
    await call('Emulation.setDeviceMetricsOverride',{width:1280,height:720,deviceScaleFactor:1,mobile:false});
    await until('window.started&&TigerestNativePages.enabled()&&native.sent.some(([topic])=>topic==="view")');

    // Hidden, but measured as before; nothing of the page lies under the native one.
    assert.deepEqual(await evaluate(`(()=>{const text=document.querySelector('.stubborn'),before=text.getBoundingClientRect().width,own=getComputedStyle(document.body).backgroundColor;cover('home');const style=getComputedStyle(document.documentElement);
        const now=[seen(text),seen(document.querySelector('.skinHeader button')),text.getBoundingClientRect().width===before,style.backgroundColor,getComputedStyle(document.body).backgroundColor];cover('');return [...now,seen(text),getComputedStyle(document.body).backgroundColor===own];})()`),
        [false,false,true,'rgba(0, 0, 0, 0)','rgba(0, 0, 0, 0)',true,true]);
    // A window is told before the next frame, and is the only thing to see.
    assert.deepEqual(await evaluate(`(async()=>{cover('home');const dialog=document.createElement('dialog');dialog.innerHTML='<button>好</button>';document.body.append(dialog);dialog.showModal();const focused=document.activeElement===dialog.firstChild;await Promise.resolve();await Promise.resolve();
        const open=[focused,overlay(),seen(dialog),seen(dialog.firstChild),seen(document.querySelector('.stubborn'))];dialog.close();await new Promise(done=>setTimeout(done,20));open.push(overlay());dialog.remove();return open;})()`),
        [true,{open:true,input:true,why:'dialog'},true,true,false,{open:false,input:false,why:''}]);
    // The settings' question whether to reset is a box of its own (confirmInPage in nativeshell.js): Enter has to answer it.
    assert.deepEqual(await evaluate(`(async()=>{cover('home');const shade=document.createElement('div');shade.className='tgs-confirm-modal';shade.innerHTML='<div role="alertdialog" aria-modal="true"><button>好</button></div>';document.body.append(shade);const button=shade.querySelector('button');button.focus();
        const open=[document.activeElement===button,seen(button)];await new Promise(done=>setTimeout(done,20));open.push(overlay().open);shade.remove();await new Promise(done=>setTimeout(done,20));open.push(overlay().open);return open;})()`),[true,true,true,false]);
    // One that a script keeps inside its page is seen although the page around it is not.
    assert.deepEqual(await evaluate(`(async()=>{const dialog=document.createElement('dialog');dialog.textContent='里面的窗口';document.querySelector('.view').append(dialog);dialog.showModal();await new Promise(done=>setTimeout(done,20));
        const open=[overlay().open,seen(dialog)];dialog.close();await new Promise(done=>setTimeout(done,20));open.push(overlay().open);dialog.remove();return open;})()`),[true,true,false]);

    // The comments of the work on show: the page's own panel moves over and goes back, with what was typed.
    await evaluate(`go('/item',{id:'show'});cover('item')`);await until('document.querySelectorAll("#tigerest-community .tc-card").length===12&&!document.querySelector("#tigerest-community textarea").disabled');
    await evaluate(`window.panel=document.getElementById('tigerest-community');panel.querySelector('textarea').value='没写完的话'`);
    assert.deepEqual((await evaluate(`ask('ui',{open:'comments',id:'show'})`)),{ok:true,data:{opened:true}});
    assert.deepEqual(await evaluate(`(()=>{const drawer=document.getElementById('tigerest-community-drawer'),box=drawer.getBoundingClientRect();return [overlay(),drawer.contains(panel),seen(panel.querySelector('textarea')),panel.querySelector('textarea').value,box.right,box.top,box.height,getComputedStyle(panel.querySelector('h2')).display,drawer.querySelector('p').textContent];})()`),
        [{open:true,input:true,why:'comments'},true,true,'没写完的话',1280,0,720,'none','某部番']);
    await shot('comments-drawer');
    await evaluate(`ask('ui',{open:'comments',id:'show'})`);assert.equal(await evaluate('document.querySelectorAll("#tigerest-community-drawer").length'),1);
    // The page's sections change underneath; the panel stays where it is read.
    await evaluate(`document.querySelector('.itemView:not(.hide) .details-additionalContent').append(Object.assign(document.createElement('div'),{className:'verticalSection peopleSection'}))`);await delay(60);assert.equal(await evaluate('document.getElementById("tigerest-community-drawer").contains(panel)'),true);
    await key('Escape',27);await until('!document.getElementById("tigerest-community-drawer")');
    assert.deepEqual(await evaluate(`[overlay().open,document.querySelector('.itemView:not(.hide)').contains(panel),panel.nextElementSibling?.className,panel.querySelector('textarea').value,seen(panel)]`),[false,true,'verticalSection peopleSection','没写完的话',false]);

    // Of another item, from the same page: its own discussion, then the page's again.
    const known=await evaluate('asked.length');await evaluate(`ask('ui',{open:'comments',id:'episode'})`);await until('document.querySelector("#tigerest-community-drawer [data-scope=episode][aria-pressed=true]")&&!document.querySelector("#tigerest-community-drawer textarea").disabled');
    assert.equal(await evaluate('document.querySelector("#tigerest-community-drawer p").textContent'),'某部番 · 第三集');assert.ok((await evaluate('asked.length'))>known);assert.equal(await evaluate('document.querySelectorAll("#tigerest-community").length'),1);
    await evaluate(`document.querySelector('#tigerest-community-drawer .tc-drawer-close').click()`);await until('!document.getElementById("tigerest-community-drawer")&&document.querySelectorAll(".itemView:not(.hide) #tigerest-community .tc-card").length===12');
    assert.deepEqual(await evaluate(`(()=>{const panel=document.getElementById('tigerest-community');return [panel.querySelector('textarea').value,panel.querySelectorAll('[data-scope]').length,community.state.item.Id];})()`),['没写完的话',1,'show']);
    // A click beside the drawer closes it, one inside does not.
    await evaluate(`ask('ui',{open:'comments',id:'show'})`);const click=async(x,y)=>{for(const type of ['mousePressed','mouseReleased'])await call('Input.dispatchMouseEvent',{type,x,y,button:'left',clickCount:1});};
    await click(1000,650);assert.equal(await evaluate('!!document.getElementById("tigerest-community-drawer")'),true);await click(200,300);await until('!document.getElementById("tigerest-community-drawer")');
    // A message that points into a discussion opens it here.
    await evaluate(`community.openDiscussion({location:{media:{mediaType:'tv',tmdbId:'100',scope:'work'},topicId:'work-topic',canNavigate:true,rootId:'c4',commentId:'c4'}})`);await until('document.querySelector("#tigerest-community-drawer .tc-highlight")?.dataset.commentId==="c4"');
    // Leaving the page takes the drawer along.
    await evaluate(`go('/home')`);await until('!document.getElementById("tigerest-community-drawer")&&!document.getElementById("tigerest-community")&&!overlay().open');
    await evaluate(`community.openDiscussion({location:{media:{mediaType:'tv',tmdbId:'100',scope:'work'},topicId:'work-topic',canNavigate:true,rootId:'c2',commentId:'c2'}})`);await until('document.querySelector("#tigerest-community-drawer .tc-highlight")?.dataset.commentId==="c2"');
    // With movement: on its way out it is seen, lets every click through, and the panel is back when it is gone.
    if(await evaluate(`(()=>{try{jmpInfo.settings.appearance.motion='full';}catch{}return TigerestMotion.level()==='full'&&!document.hidden;})()`)){
        const [leaving,state,open]=await evaluate(`(()=>{const drawer=document.getElementById('tigerest-community-drawer');community.closeDrawer();return new Promise(done=>setTimeout(()=>done([drawer.classList.contains('tg-leaving'),overlay(),drawer.open]),40));})()`);
        assert.deepEqual([leaving,state.open,state.input,open],[true,true,false,false]);await until('!document.getElementById("tigerest-community-drawer")&&!overlay().open&&!!document.querySelector(".itemView:not(.hide) #tigerest-community")');
        // Asked for again before it is gone.
        assert.deepEqual(await evaluate(`(async()=>{await ask('ui',{open:'comments',id:'show'});community.closeDrawer();await ask('ui',{open:'comments',id:'show'});await new Promise(done=>setTimeout(done,400));const all=document.querySelectorAll('#tigerest-community-drawer');return [all.length,all[0].contains(document.getElementById('tigerest-community')),all[0].open];})()`),[1,true,true]);
        await evaluate('community.closeDrawer()');await until('!document.getElementById("tigerest-community-drawer")');
    }

    // The tour: the native page tells its places, those it does not have are left out.
    await evaluate(`(()=>{try{jmpInfo.settings.appearance.motion='off';}catch{}go('/home');cover('home');Object.assign(TigerestTour.debug,{stepWaitMs:250,pageWaitMs:3000,environment:{platform:'windows',touch:false,windowControls:true,interpolation:false}});
        native.publish=function(epoch,topic,json){const data=JSON.parse(json);this.sent.push([topic,data]);if(topic==='overlay'&&data.why==='tour')tell();};
        window.places={home:{libraries:{x:20,y:200,w:200,h:300},hero:{x:300,y:40,w:900,h:300,id:'show'},rail:{x:300,y:400,w:900,h:200}},item:{detail:{x:100,y:300,w:300,h:44},comments:{x:100,y:400,w:120,h:36},client:{x:1100,y:10,w:140,h:40,radius:20},settings:{x:1100,y:10,w:40,h:40,radius:20}}};
        window.tell=()=>ask('anchors',places[TigerestNativePages.page()]);TigerestTour.start('replay');})()`);
    const sought=()=>evaluate(`native.sent.filter(([topic])=>topic==='tour').map(([,data])=>data.at)`);
    const at=id=>until(`TigerestTour.current?.id===${JSON.stringify(id)}`),spot=()=>evaluate(`(()=>{const box=document.querySelector('#tigerest-tour .tgt-spot').getBoundingClientRect();return [box.left,box.top,box.width,box.height].map(Math.round);})()`),next=()=>evaluate('TigerestTour.next()');
    await at('welcome');assert.equal((await evaluate('overlay()')).why,'tour');await next();await at('libraries');assert.deepEqual(await spot(),[12,192,216,316]);await shot('tour-libraries');
    // It follows a place that moves.
    await evaluate('places.home.libraries.y=220,tell()');await until('Math.round(document.querySelector("#tigerest-tour .tgt-spot").getBoundingClientRect().top)===212');
    await next();await at('hero');await next();await at('rail');await next();
    // No 窗口与全屏 there. The work on the poster is opened through the bridge.
    await until('router.shown==="show"');await evaluate('cover("item"),tell()');await at('detail');assert.deepEqual(await spot(),[92,292,316,60]);await next();await at('comments');await next();await at('client');assert.equal(await evaluate('document.querySelector("#tigerest-tour").textContent.includes("最右边的头像")'),true);assert.equal(await evaluate('getComputedStyle(document.querySelector("#tigerest-tour .tgt-spot")).borderTopLeftRadius'),'20px');
    for(const id of ['player','pro','end']){await next();await at(id);}
    assert.deepEqual(await spot(),[1092,2+2,56,54],'the last step shows the gear it speaks of');await next();await until('!TigerestTour.active&&!overlay().open');
    assert.deepEqual(await sought(),['libraries','hero','rail','window','hero','detail','watch','comments','client','messages','settings'],'each stop is asked into sight, the poster again before it is opened');
    // A phone has no shortcuts, and its menu has less in it.
    for(const [platform,menu] of [['ios','账户、切换服务器和离线媒体'],['android','账户和切换服务器']]){
        await evaluate(`(()=>{router.shown='';go('/home');cover('home');TigerestTour.debug.environment={platform:'${platform}',touch:true,windowControls:false,interpolation:false};TigerestTour.start('replay');})()`);
        for(const id of ['welcome','libraries','hero','rail']){await at(id);await next();}
        await until('router.shown==="show"');await evaluate('cover("item"),tell()');
        for(const id of ['detail','comments']){await at(id);await next();}
        await at('client');assert.equal(await evaluate('TigerestTour.current.body'),`齿轮是设置。最右边的头像里有${menu}。`);
        for(const id of ['player','end']){await next();await at(id);}
        await next();await until('!TigerestTour.active&&!overlay().open');
    }
    await evaluate('cover("")');assert.equal(await evaluate('seen(document.querySelector(".itemView:not(.hide) .stubborn"))'),true);
    // The client's own sheets make things visible with !important: a page that comes in, the drawn ground (Mac).
    await evaluate(`(async()=>{for(const name of ['webAppearance','ambientBackdrop'])await new Promise((done,fail)=>document.head.append(Object.assign(document.createElement('script'),{src:'/'+name+'.js',onload:done,onerror:fail})));})()`);
    await until('document.getElementById("tigerest-appearance-style")');
    assert.deepEqual(await evaluate(`(()=>{const root=document.documentElement,view=document.querySelector('.view'),text=view.querySelector('.stubborn'),ground=document.createElement('div');
        ground.className='backgroundContainer tigerest-ambient-prepared';ground.innerHTML='<canvas class="tigerest-ambient-canvas"></canvas>';document.body.prepend(ground);
        const canvas=ground.firstChild,classes=['tigerest-page-enter','tigerest-page-pending'],look=()=>[canvas,view,text].map(node=>getComputedStyle(node).visibility).join(' ');
        view.classList.add(classes[0]);const open=look();cover('home');const under=[look()];
        view.classList.replace(...classes);under.push(look());root.setAttribute('data-tigerest-motion','off');under.push(look());root.removeAttribute('data-tigerest-motion');
        const left=[...document.querySelectorAll('body *')].flatMap(node=>[null,'::before','::after'].filter(part=>getComputedStyle(node,part).visibility==='visible'&&(!part||getComputedStyle(node,part).content!=='none')).map(part=>node.localName+(part||'')));
        view.classList.remove(classes[1]);cover('');ground.remove();return [open.includes('visible visible'),new Set(under).size,under[0],left];})()`),[true,1,'hidden hidden hidden',[]]);
    console.log('native pages in the browser: all checks passed');
}).catch(error=>{console.error(error);process.exitCode=1;});
