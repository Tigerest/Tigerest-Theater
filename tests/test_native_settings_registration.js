const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');

test('a new or previously visited server reads the current home layout before reordering', async () => {
    const shell=fs.readFileSync(__dirname+'/../native/nativeshell.js','utf8');
    const bootstrap=shell.slice(shell.indexOf('let rawSettings ='),shell.indexOf('window.initCompleted = new Promise'));
    const home={libraryLayout:'',summaryEntry:'continue',displayOrder:'resume',themeSongs:true};
    const cache=new Map();
    const open=async origin=>{
        const context={console,sessionStorage:{getItem:key=>cache.get(origin+key),setItem:(key,value)=>cache.set(origin+key,value)},
            jmpInfo:{settings:{main:{},home:{libraryLayout:'',summaryEntry:'continue',displayOrder:'resume',themeSongs:true}}},
            createApi:async()=>({settings:{value:async(section,key)=>section==='home'?home[key]:''}})};
        context.window=context;
        vm.runInNewContext(bootstrap,context);
        vm.runInNewContext(fs.readFileSync(__dirname+'/../native/homeData.js','utf8'),context);
        await context.apiPromise;
        const current=JSON.parse(cache.get(origin+'settings')).home;
        assert.deepEqual(current,home);
        return {save:entries=>{
            home.libraryLayout=context.TigerestHomeData.writeLayout(origin+'/user',entries.map(id=>({library:{Id:id},visible:true})));
        }};
    };
    (await open('a')).save(['drama','movies']);
    Object.assign(home,{displayOrder:'recent',summaryEntry:'favorites',themeSongs:false});
    (await open('b')).save(['anime','movies']);
    (await open('a')).save(['movies','drama']);
    assert.deepEqual(JSON.parse(home.libraryLayout),{'b/user':['anime','movies'],'a/user':['movies','drama']});
    home.libraryLayout='';
    await open('a');
});

test('native page choice follows the host after switching servers, including pre-3.5.0 snapshots', async () => {
    const shell = fs.readFileSync(__dirname + '/../native/nativeshell.js', 'utf8');
    const bootstrap = shell.slice(shell.indexOf('let rawSettings ='), shell.indexOf('window.initCompleted = new Promise'));
    for (const stale of [{}, {nativePages: false}]) {
        const context = {jmpInfo: {settings: {main: {nativePages: true}}},
            sessionStorage: {getItem: key => key === 'settings' ? JSON.stringify({main: stale}) : null, setItem() {}},
            createApi: async () => ({settings: {value: async (_, key) => key === 'nativePages' ? true : ''}})};
        context.window = context;
        vm.runInNewContext(bootstrap, context);
        await context.apiPromise;
        assert.equal(context.jmpInfo.settings.main.nativePages, true);
    }
});

test('every setting follows the client on a server visited before, and survives a host that lacks one', async () => {
    const shell = fs.readFileSync(__dirname + '/../native/nativeshell.js', 'utf8');
    const bootstrap = shell.slice(shell.indexOf('let rawSettings ='), shell.indexOf('window.initCompleted = new Promise'));
    const host = {main: {}, video: {default_playback_speed: 1.5, force_transcode_hdr: true}, mpv: {config: 'deband=yes'}, appearance: {accent: '#112233', motion: 'reduced'}};
    const old = {main: {}, video: {default_playback_speed: 1, force_transcode_hdr: false}, mpv: {config: ''}, appearance: {accent: '#445566', motion: 'full'}};
    let stored = JSON.stringify(old);
    // The page is given what the client started with; new is a setting this origin has not seen yet.
    const context = {tigerestAccentValue: value => value.toUpperCase(), jmpInfo: {settings: {...structuredClone(old), danmaku: {apiServer: 'kept'}, video: {...old.video, added: 7}}},
        sessionStorage: {getItem: key => key === 'settings' ? stored : null, setItem: (key, value) => { stored = value; }},
        createApi: async () => ({settings: {value: async (section, key) => {
            if (section === 'danmaku') throw Error('unknown');
            return host[section][key] ?? null;
        }}})};
    context.window = context;
    vm.runInNewContext(bootstrap, context);
    await context.apiPromise;
    const expected = {...host, video: {...host.video, added: 7}, appearance: {accent: '#112233', motion: 'reduced'}, danmaku: {apiServer: 'kept'}};
    assert.deepEqual(JSON.parse(stored), expected);
    assert.deepEqual(JSON.parse(JSON.stringify(context.jmpInfo.settings)), expected);
});

function modules(accountPages) {
    const registrations = new Map();
    // Drive the route list from the shared catalog so a newly exposed page
    // cannot silently lack a controller. Also emulate the retired other page.
    const sections = require('../resources/settings/settings_description.json')
        .filter(group => group.values && !group.hidden)
        .map(({section:key,order}) => ({key,order}));
    sections.push({key:'other',order:99});
    const context = {console, AbortController, setInterval:()=>1, clearInterval(){}, setTimeout:()=>1,
        location:{origin:'http://test.invalid'}, TigerestEmbySettings:accountPages, jmpInfo:{version:'test',sections,
            settingsDescriptions:Object.fromEntries(sections.map(({key})=>[key,[]]))}, NativeShell:{AppHost:{}}};
    context.window = context; context.globalThis = context;
    const shell=fs.readFileSync(__dirname+'/../native/nativeshell.js','utf8');
    const categoriesStart=shell.indexOf('function getTigerestSettingsCategories(');
    if(categoriesStart>=0){
        vm.runInNewContext(shell.slice(categoriesStart,shell.indexOf('function installTigerestSettingsMenu(',categoriesStart)),context);
        context.tigerestSettingsCategories=context.getTigerestSettingsCategories;
    }
    vm.runInNewContext(fs.readFileSync(__dirname+'/../native/embycompat.js','utf8'), context);
    context.define=(id,deps,factory)=>registrations.set(id,{deps,factory});
    return {context,registrations};
}

// Both Emby's drawer and settings overview use this route filter.
const menuRoutes = routes => routes.filter(route=>route.type==='settings' && route.settingsType!=='user');

test('legacy settings URL remains routable without adding a menu entry', () => {
    const {context,registrations}=modules();
    assert.ok(context.appStartInfo.plugins.includes('tigerest/settings.js'));
    const plugin = new (registrations.get('tigerest/settings.js').factory())();
    const route = plugin.getRoutes().find(route=>route.path==='settings.html');
    assert.ok(route);
    assert.equal(menuRoutes([route]).length,0,'legacy parent must be absent from both native settings menus');
    assert.equal(route.contentPath,'none');
    assert.equal(route.templateType,'settings');
    assert.equal(route.settingsTheme,true,'the integrated page retains the Emby settings drawer');
    assert.equal(route.title,'播放器设置');
    assert.ok(registrations.has(route.controller));
});

test('settings pages load on Emby 4.10 and on Emby 4.9, which replaces plugin route content', () => {
    const {context,registrations}=modules();
    const blobs=new Map();
    context.Blob=class { constructor(parts,options){ this.text=parts.join(''); this.type=options.type; } };
    context.URL={createObjectURL:blob=>{ const address=`blob:https://media.example:23333/${blobs.size}`; blobs.set(address,blob); return address; }};
    const plugin=new (registrations.get('tigerest/settings.js').factory())();
    const mapPath=route=>'tigerest/'+route.path;
    // Emby 4.10 pluginmanager.js: route.contentPath||(route.contentPath=pluginManager.mapPath(plugin,route.path))
    for(const route of plugin.getRoutes()){
        route.contentPath||(route.contentPath=mapPath(route));
        assert.equal(Object.assign({},route).contentPath,'none',route.path);
    }
    assert.equal(blobs.size,0,'Emby 4.10 builds the settings frame itself');
    // Emby 4.9 pluginmanager.js: route.contentPath=pluginManager.mapPath(plugin,route.path)
    const routes=plugin.getRoutes();
    for(const route of routes){
        route.contentPath=mapPath(route);
        // approuter.js loadContentUrl() and the Alameda text loader.
        let url=Object.assign({},route).contentPath;
        assert.ok(url.includes('://'),`${route.path} is loaded as given, not from the web client folder`);
        url+=(url.indexOf('?')===-1?'?':'&')+'v=4.9.3.0';
        const requested=new URL(url); requested.hash='';
        const page=blobs.get(requested.href);
        assert.ok(page,`${route.path} requests the frame without the cache argument`);
        assert.equal(page.type,'text/html');
        // The frame Emby 4.10 approuter.js builds for templateType 'settings'.
        assert.equal(page.text,'<div is="emby-scroller" class="view flex flex-direction-column scrollFrameY flex-grow" data-mousewheel="true" data-horizontal="false" data-forcescrollbar="true" data-focusscroll="true" data-bindheader="true">'
            +'<div class="scrollSlider flex-grow flex-direction-column padded-left padded-left-page padded-right padded-top-page padded-bottom-page settingsContainer"><div class="readOnlyContent auto-center padded-top">'
            +'</div></div></div>');
    }
    assert.equal(blobs.size,1,'all settings routes share one frame');
});

test('only supported categories appear once in native settings menus', () => {
    const {context,registrations}=modules();
    const plugin=new (registrations.get('tigerest/settings.js').factory())();
    const routes=menuRoutes(plugin.getRoutes());
    // 2.9.4 merged the former "other" page into the mpv.conf editor.
    assert.deepEqual(Array.from(routes,route=>route.tigerestSettingsSection),
        ['main','appearance','home','audio','video','subtitles','mpv','danmaku','shortcuts']);
    for(const route of routes){
        assert.equal(route.type,'settings');
        assert.equal(route.settingsTheme,true);
        assert.ok(route.order>=25 && route.order<26);
        assert.ok(registrations.has(route.controller),`missing controller for ${route.path}: ${route.controller}`);
    }
    context.tigerestAndroidApi={};
    context.jmpInfo.sections=context.jmpInfo.sections.filter(section=>section.key!=='other');
    const androidRoutes=menuRoutes(plugin.getRoutes());
    assert.equal(androidRoutes.some(route=>route.title==='客户端设置'),false);
    assert.equal(androidRoutes.filter(route=>route.title==='客户端').length,1);
    assert.equal(plugin.getRoutes().some(route=>route.tigerestSettingsSection==='other'),false,
        'unsupported categories are not exposed');
    assert.equal(plugin.getRoutes().find(route=>route.tigerestSettingsSection==='mpv').title,'播放器');
});

test('category routes use semantic Emby material icons from shared category metadata', () => {
    const {context,registrations}=modules();
    const plugin=new (registrations.get('tigerest/settings.js').factory())();
    // Verified against Emby 4.10's mi_2024_05 font cmap: desktop_windows,
    // volume_up, videocam, closed_caption, high_quality, chat and tune;
    // keyboard for the shortcuts page.
    const icons={main:'&#xe30c;',appearance:'&#xe40a;',home:'&#xe88a;',audio:'&#xe050;',video:'&#xe04b;',subtitles:'&#xe01c;',
        mpv:'&#xe024;',danmaku:'&#xe0b7;',shortcuts:'&#xe312;',other:'&#xe429;'};
    for(const android of [false,true]){
        context.tigerestAndroidApi=android?{}:null;
        const categories=context.tigerestSettingsCategories();
        for(const route of menuRoutes(plugin.getRoutes())){
            assert.equal(route.icon,icons[route.tigerestSettingsSection]);
            assert.equal(route.icon,categories.find(section=>section.key===route.tigerestSettingsSection).icon,
                'the category metadata supplies the native route icon on every platform');
            assert.notEqual(route.icon,'&#xe5cc;','category icons are not hierarchy arrows');
        }
    }
});

test('default MPV shortcut selects its category while legacy deep links remain supported', async () => {
    const {context,registrations}=modules();
    const routes=new (registrations.get('tigerest/settings.js').factory())().getRoutes();
    for(const route of routes)route.path='/plugins/tigerest-native-settings/'+route.path;
    const shown=[];
    const router={getRoutes:()=>routes,show:path=>shown.push(path)};
    context.Emby={importModule:async()=>router};
    const shell=fs.readFileSync(__dirname+'/../native/nativeshell.js','utf8');
    context.mountTigerestSettings=async()=>({activate(){}});
    vm.runInNewContext(shell.slice(shell.indexOf('let settingsWindow = null;'),shell.indexOf('window.tigerestMountSettings =')),context);
    await context.openTigerestSettings();
    await context.openTigerestSettings('main');
    assert.deepEqual(shown,['/plugins/tigerest-native-settings/settings/mpv.html','/plugins/tigerest-native-settings/settings/main.html']);
    router.getRoutes=()=>routes.filter(route=>route.path.endsWith('/settings.html'));
    await context.openTigerestSettings('subtitles');
    assert.equal(shown.at(-1),'/plugins/tigerest-native-settings/settings.html?section=subtitles');
});

test('Jellyfin settings overlay reads the signed-in account each time it opens', async () => {
    const {context}=modules();
    const shell=fs.readFileSync(__dirname+'/../native/nativeshell.js','utf8');
    vm.runInNewContext(shell.slice(shell.indexOf('function currentSessionApiClient('),shell.indexOf('window.tigerestMountSettings =')),context);
    const opened=[];
    context.mountTigerestSettings=async(host,section,onReturn,signal,options)=>{opened.push({host,section,options});return {dispose(){}};};
    const alice={getCurrentUserId:()=>'alice'},bob={getCurrentUserId:()=>'bob'};
    let current=alice;
    // Jellyfin has no Emby router; its plugin keeps the connection manager here.
    context.tigerestSessionConnections={currentApiClient:()=>current};
    await context.openTigerestSettings('home');
    assert.equal(opened[0].host,null,'Jellyfin opens the overlay');
    assert.equal(opened[0].section,'home');
    const account=opened[0].options.apiProvider;
    assert.equal(account(),alice);
    current=bob;
    assert.equal(account(),bob,'a server or account switch is read when the overlay loads, not kept');
    current=null;
    assert.equal(account(),null,'signed out');
    delete context.tigerestSessionConnections;
    await context.openTigerestSettings('main');
    assert.equal(opened[1].options.apiProvider(),null,'first-run pages have no account');
});

test('a settings route opens the window at its page, and again at the page that was open', async () => {
    const {context,registrations}=modules();
    const plugin=new (registrations.get('tigerest/settings.js').factory())();
    const route=plugin.getRoutes().find(route=>route.tigerestSettingsSection==='video');
    assert.ok(route,'video is a native settings route');
    const calls=[];
    context.tigerestSettingsWindow={prepare:request=>calls.push(['prepare',request.section]),
        open:request=>{calls.push(['open',request.section]);context.request=request;return {ready:Promise.resolve()};},
        release:owner=>{calls.push(['release',owner===controller]);return 'audio';}};
    function Base(){} Base.prototype.onResume=function(){};Base.prototype.onPause=function(){};
    const left=[],router={back:()=>left.push('back'),goHome:()=>left.push('home'),canGoBack:()=>router.can,can:true};
    const Controller=registrations.get(route.controller).factory({default:Base},{default:router});
    const controller=new Controller({},{});
    controller.onResume({});controller.onPause({});controller.onResume({});
    assert.deepEqual(calls,[['prepare','video'],['open','video'],['release',true],['open','audio']]);
    assert.equal(context.request.owner,controller);
    context.request.onReturn();router.can=false;context.request.onReturn();
    assert.deepEqual(left,['back','home'],'a settings page that was opened first returns to the home');
});

test('Emby\'s own settings pages open the window once their options are in it', () => {
    const pages=['settings','appgeneral','display','homescreen','appplayback','playback','subtitles','profile','notifications'].map(page=>`settings/${page}.js`);
    assert.deepEqual(pages.filter(page=>modules().registrations.has(page)),[],'without the account pages Emby keeps its own');
    const {context,registrations}=modules({}),opened=[];
    context.tigerestSettingsWindow={prepare:request=>opened.push(request.section)};
    for(const page of pages)new (registrations.get(page).factory({default:function Base(){}},{default:{}}))({},{});
    assert.deepEqual(opened,[undefined,'appearance','appearance','home','playback','playback','subtitles','account','notifications']);
});

test('the settings window goes with its route and stays for the next one', async () => {
    const {context}=modules(),shell=fs.readFileSync(__dirname+'/../native/nativeshell.js','utf8');
    const shown=new Set(),mounts=[],activated=[];
    Object.assign(context,{matchMedia:()=>({matches:true}),clearTimeout(){},
        document:{getElementById:()=>null,addEventListener:(type,listener)=>shown.add(listener),removeEventListener:(type,listener)=>shown.delete(listener)},
        mountTigerestSettings:(host,section,leave,signal)=>new Promise(resolve=>mounts.push({section,leave,signal,
            finish:()=>resolve({section,activate:next=>activated.push(next),node:{contains:()=>true},focus(){}})}))});
    vm.runInNewContext(shell.slice(shell.indexOf('let settingsWindow = null;'),shell.indexOf('async function openTigerestSettings(')),context);
    const view=context.tigerestSettingsWindow,nextPage=()=>{for(const listener of [...shown])listener();};
    const first={},second={};
    // Left before it was ready.
    view.prepare({section:'video'});
    view.open({section:'video',owner:first});
    assert.equal(mounts.length,1,'the route takes the window that was already there');
    view.release(first);
    assert.equal(mounts[0].signal.aborted,false,'the window covers the page until the next one shows');
    nextPage();
    assert.equal(mounts[0].signal.aborted,true);
    // From one settings route to another: the same window turns the page.
    const current=view.open({section:'video',owner:first});
    mounts[1].finish();await current.ready;
    assert.equal(view.release(first),'video','the route keeps the page for coming back');
    view.open({section:'audio',owner:second});
    nextPage();
    assert.deepEqual([mounts.length,activated.join(),mounts[1].signal.aborted],[2,'audio',false]);
    assert.equal(view.release(first),null,'a route that was left no longer owns it');
    view.release(second);nextPage();
    assert.equal(mounts[1].signal.aborted,true);
});
