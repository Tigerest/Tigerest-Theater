// Real settings renderer/controllers; Emby navigation and native persistence are boundary doubles.
const assert=require('node:assert/strict'),fs=require('node:fs'),path=require('node:path');
const withBrowser=require('./community_browser.cjs');
const shell=fs.readFileSync(path.resolve(__dirname,'../native/nativeshell.js'),'utf8');
const renderer=shell.slice(shell.indexOf('function createRifeExtensionPanel('),shell.indexOf('window.tigerestMountSettings ='))
 +'\n'+shell.slice(shell.indexOf('let clientMenu ='),shell.indexOf('function onClientMenuPointer('));
const catalog=JSON.parse(fs.readFileSync(path.resolve(__dirname,'../resources/settings/settings_description.json'),'utf8'));
const sections=catalog.filter(s=>!s.hidden && s.order && s.values);
const descriptions={},defaults={};
// Optional local copy of Emby's own font, for screenshots without a live server.
const iconFont=process.env.TIGEREST_SETTINGS_ICON_FONT;
for(const section of sections){
 const values=section.values.filter(v=>!v.hidden && (!v.platforms || v.platforms.includes('windows')) && !v.platforms_excluded?.includes('windows'));
 descriptions[section.section]=values.map(v=>({key:v.value,displayName:v.display_name||v.value,help:v.help||'',inputType:v.input_type,options:v.possible_values?.map(o=>({value:o[0],title:String(o[1])}))}));
 defaults[section.section]=Object.fromEntries(values.map(v=>[v.value,v.default]));
}
withBrowser({
 ...(iconFont?{'/emby-material-icons.woff2':{type:'font/woff2',path:path.resolve(iconFont)}}:{}),
 '/':{type:'text/html',body:`<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><style>
 body{margin:0;background:#141414;color:#eee;font:16px system-ui}#origin{margin:20px}#host{margin:30px auto;max-width:1100px}.view{margin-left:260px}
 .mainDrawer{position:fixed;inset:0 auto 0 0;width:260px;overflow:auto;background:#202020}.navMenuOption{display:block;width:100%;padding:0;border:0;color:inherit;background:none;text-align:left;font:inherit;cursor:pointer}.listItem-content{display:flex;align-items:center;padding:14px 20px}.navMenuOption-selected{color:#ffbe38;background:#ffffff09}
 /* Emby 4.10.0.40 modules/navdrawer/navdrawer.css: preserve the actual cascade. */
 .navMenuOption-listItem-content{-webkit-padding-start:.6em!important;padding-inline-start:.6em!important}.navMenuOption-listItem-content-reduceleftpadding{-webkit-padding-start:.25em!important;padding-inline-start:.25em!important}.navDrawerListItemImageContainer{width:1.8em!important;height:1.8em!important;flex-shrink:0}.navDrawerListItemBody{padding:.19em .5em!important}
 ${iconFont?'@font-face{font-family:"Material Symbols Rounded";font-style:normal;font-weight:400;src:url(/emby-material-icons.woff2) format("woff2")}':''}
 .md-icon{font-family:'Material Symbols Rounded'!important;font-weight:400;font-style:normal;line-height:1;letter-spacing:normal;text-transform:none;display:inline-block;white-space:nowrap;overflow-wrap:normal;-webkit-font-smoothing:antialiased;text-rendering:optimizelegibility;font-feature-settings:'liga';font-variation-settings:"FILL" 0,"wght" 400,"GRAD" 0,"opsz" 24;overflow:hidden;vertical-align:middle}
 @media(max-width:760px){.mainDrawer{display:none;z-index:1000;box-shadow:0 0 0 100vmax #0008}.mainDrawer.drawer-open{display:block}.view{margin-left:0}}
 </style><script src="/homeData.js"></script><body><aside class="mainDrawer"><div class="mainDrawerScrollSlider"><div class="navDrawerCollapseSection"><button class="navDrawerCollapseButton"><h3 class="navMenuHeader">Tigerest Theater 设置</h3></button><div class="navDrawerItemsContainer itemsContainer" data-listindex="0"></div></div></div></aside><div class="view"><button id="origin">设置</button><div id="host" class="readOnlyContent"></div></div><script>
 // The injected Qt shell must finish wiring native settings before this fixture replaces its boundary.
 window.fixtureReady=Promise.resolve(window.initCompleted).then(()=>{
 window.saves=[];window.resets=[];window.confirm=()=>true;window.initCompleted=Promise.resolve();
 const defaults=${JSON.stringify(defaults)};defaults.appearance.motion='off';
 window.jmpInfo={sections:${JSON.stringify(sections.map(s=>({key:s.section,order:s.order})))},settingsDescriptions:${JSON.stringify(descriptions)},settings:{},mpvConfigMode:'embedded',mpvConfigDir:'内置配置'};
 for(const section of Object.keys(defaults))jmpInfo.settings[section]=new Proxy({...defaults[section]},{set(target,key,value){saves.push([section,key,value]);target[key]=value;return true}});
 const shortcut=(id,group,title,defaults,more)=>({id,group,title,help:'',command:id,defaults,keys:[...defaults],custom:false,requires:'',available:true,...more});
 window.shortcutState={platform:'windows',reserved:['Alt+F4'],groups:[{id:'playback',title:'播放'},{id:'seek',title:'跳转'},{id:'audio',title:'声音'},{id:'interface',title:'界面'}],
  actions:[shortcut('pause','playback','暂停 / 继续',['SPACE','p']),shortcut('stop','playback','停止并返回媒体库',['ESC','q','Q'],{help:'播放器菜单打开时，Esc 先关闭菜单。'}),
   shortcut('seek-back','seek','后退 5 秒',['LEFT'],{seek:{back:true,seconds:5,exact:false,defaultSeconds:5,defaultExact:false,minimum:0.1,maximum:3600}}),
   shortcut('mute','audio','静音',['m']),shortcut('audio-next','audio','切换音轨',['SHARP']),
   shortcut('menu','interface','打开播放器菜单',[],{requires:'uosc',available:false})],
  customPath:'D:/profile/mpv/input-custom.conf',customExists:false,customBindings:[],customProblems:[]};
 window.opens=[];window.customChanged=new Set();
 window.api={player:{mpvDiagnostics:async()=>({renderBackend:'gpu-next-native',rife:{runtimeAvailable:true,state:0,status:'可用'}}),shortcutState:async()=>shortcutState,
  shortcutOpenCustomFile:async()=>{opens.push(shortcutState.customPath);return {ok:true,path:shortcutState.customPath}},
  customShortcutsChanged:{connect:f=>customChanged.add(f),disconnect:f=>customChanged.delete(f)}},settings:{resetToDefault:async section=>{resets.push(section);Object.assign(jmpInfo.settings[section],defaults[section]);}}};
 window.tigerestOpenOfflineLibrary=()=>{};
 });
 </script><script src="/shortcutEditor.js"></script><script src="/settings.js"></script></body>`},
 '/settings.js':{body:renderer},
 '/shortcutEditor.js':{path:path.resolve(__dirname,'../native/shortcutEditor.js')},
 '/homeData.js':{path:path.resolve(__dirname,'../native/homeData.js')}
},async({evaluate,call})=>{
 const assertDrawerAlignment = async layout => {
  const positions=await evaluate(`(()=>{const position=row=>({icon:row.querySelector('.navDrawerListItemIcon').getBoundingClientRect().left,text:row.querySelector('.listItemBodyText').getBoundingClientRect().left});return {native:position(document.querySelector('.mainDrawer .navMenuOption')),categories:[...document.querySelectorAll('.mainDrawer [data-settings-category]')].map(row=>({category:row.dataset.settingsCategory,...position(row)}))}})()`);
  assert.equal(positions.categories.length,9);
  for(const category of positions.categories){
   assert.ok(Math.abs(category.icon-positions.native.icon)<1,`${layout}: ${category.category} icon must align with native General (${JSON.stringify(positions)})`);
   assert.ok(Math.abs(category.text-positions.native.text)<1,`${layout}: ${category.category} text must align with native General (${JSON.stringify(positions)})`);
  }
 };
 await call('Emulation.setDeviceMetricsOverride',{width:1280,height:900,deviceScaleFactor:1,mobile:false});
 await evaluate('window.fixtureReady');
 // A signed-in Emby account with three libraries, for the home library list.
 await evaluate(`window.fixtureConnectionManager={currentApiClient:()=>({serverId:()=> 'fixture-server',getCurrentUserId:()=> 'fixture-user',
  getUserViews:async()=>({Items:[{Id:'movies',Name:'电影'},{Id:'shows',Name:'剧集'},{Id:'anime',Name:'动漫'}]})})}`);
 await evaluate(`window.NativeShell={AppHost:{}};window.settingsModules=new Map();window.define=(id,deps,factory)=>settingsModules.set(id,{deps,factory});window.tigerestMountSettings=mountTigerestSettings;window.tigerestSettingsCategories=getTigerestSettingsCategories;window.tigerestInstallSettingsMenu=installTigerestSettingsMenu;`);
 await evaluate(fs.readFileSync(path.resolve(__dirname,'../native/embycompat.js'),'utf8'));
 await evaluate(fs.readFileSync(path.resolve(__dirname,'fixtures/settings_navigation.js'),'utf8'));
 if(iconFont){
  await evaluate('document.fonts.ready');
  assert.equal(await evaluate('document.fonts.check(\'16px "Material Symbols Rounded"\')'),true,'local native icon font loaded');
 }
 await evaluate('openSettingsCategory("appearance")');
 assert.equal(await evaluate('document.querySelector("#tigerest-settings-overlay .tgs-section.active")?.dataset.section'),'appearance','the Emby appearance route mounts its settings controller');
 // The window covers Emby's page and its menu; the route beneath only holds the place in the history.
 assert.deepEqual(await evaluate(`(()=>{const box=document.querySelector('#tigerest-settings-overlay').getBoundingClientRect(),at=document.elementFromPoint(20,200);
  return [box.left,box.top,box.width===innerWidth,box.height===innerHeight,!!at.closest('#tigerest-settings-overlay'),document.querySelector('#host').childElementCount]})()`),[0,0,true,true,true,0]);
 assert.deepEqual(await evaluate(`[...document.querySelectorAll('.tgs-nav-title')].map(node=>node.textContent+':'+[...node.nextElementSibling.children].map(item=>item.dataset.section).join(','))`),
  ['界面:appearance,home','播放:video,audio,subtitles,danmaku,mpv,shortcuts','账号与客户端:main'],'the window lists every page in its groups');
 assert.equal(await evaluate('document.querySelector(".tgs-nav-item[aria-current=page]").dataset.section'),'appearance');
 const selectedAccent=()=>evaluate(`document.querySelector('.tgs-section.active .tgs-accent [aria-checked="true"]')?.getAttribute('aria-label')`);
 assert.equal(await selectedAccent(),'日光橙');
 assert.equal(await evaluate('document.querySelectorAll(".tgs-accent input").length'),0,'the accent is one of the presets; there is no colour picker');
 assert.equal(await evaluate('new Set([...document.querySelectorAll(".tgs-accent [role=radio]")].map(node=>node.getAttribute("aria-label"))).size'),12);
 await evaluate(`document.querySelector('.tgs-section.active .tgs-accent [aria-label="薄荷青"]').click()`);
 assert.deepEqual(await evaluate('saves.at(-1)'),['appearance','accent','#5CDEC6'],'the selected preset is saved');
 assert.equal(await evaluate('getComputedStyle(document.documentElement).getPropertyValue("--tgs-accent").trim()'),'#5CDEC6','the new accent takes effect immediately');
 await evaluate('openSettingsCategory("home")');
 await evaluate('openSettingsCategory("appearance")');
 assert.equal(await selectedAccent(),'薄荷青','the selection survives returning to appearance');
 await evaluate('document.querySelector(".tgs-section.active .tgs-accent-reset").click()');
 assert.deepEqual(await evaluate('saves.at(-1)'),['appearance','accent','#FFB638'],'restore default persists the original accent');
 assert.equal(await selectedAccent(),'日光橙');
 await evaluate('openSettingsCategory("main")');
 assert.equal(await evaluate(`document.querySelector('[data-setting="main.playbackFullscreen"] input')?.checked`),true,'videos open in full screen unless somebody turns it off');
 await evaluate(`document.querySelector('[data-setting="main.playbackFullscreen"] input').click()`);
 assert.deepEqual(await evaluate('saves.at(-1)'),['main','playbackFullscreen',false],'the switch for playback in the window is saved');
 await evaluate('openSettingsCategory("home")');
 assert.equal(await evaluate(`document.querySelector('[data-setting="main.fullscreen"]')`),null,'runtime fullscreen is not an editable startup setting');
 assert.equal(await evaluate(`document.querySelector('[data-setting="home.startupFullscreen"] input')?.checked`),false,'new home startup preference defaults to windowed');
 await evaluate(`document.querySelector('[data-setting="home.startupFullscreen"] input').click()`);
 assert.deepEqual(await evaluate('saves.at(-1)'),['home','startupFullscreen',true],'home startup toggle persists its independent preference');
 assert.match(await evaluate('document.querySelector("#tigerest-settings-overlay .tgs-status").textContent'),/已保存；此项将在重启后生效。/,'startup preference confirms next-launch application');
 // Emby's theme songs follow this switch; it starts on, as Emby's own default.
 assert.equal(await evaluate(`document.querySelector('[data-setting="home.themeSongs"] input')?.checked`),true,'theme songs default to on');
 await evaluate(`document.querySelector('[data-setting="home.themeSongs"] input').click()`);
 assert.deepEqual(await evaluate('saves.at(-1)'),['home','themeSongs',false],'the theme song switch is saved');
 // Home media folders: shown or hidden, and their order, for this server and account.
 const folderHelp=await evaluate(`document.querySelector('.tgs-home-libraries .fieldDescription').textContent`);
 assert.doesNotMatch(folderHelp,/首页左侧/,'the banner grid has no left-hand library column');
 assert.match(folderHelp,/右键.*长按.*横幅/,'the settings page points to both banner controls');
 const libraryRows=`[...document.querySelectorAll('.tgs-library-row')].map(row=>(row.querySelector('input').checked?'':'!')+row.querySelector('.tgs-library-name').textContent)`;
 const savedLayout=`JSON.parse(saves.filter(save=>save[1]==='libraryLayout').at(-1)[2])['fixture-server/fixture-user']`;
 const libraryButton=(label)=>`document.querySelector('[aria-label="${label}"]')`;
 for(let i=0;i<40&&!(await evaluate(`document.querySelectorAll('.tgs-library-row').length===4`));i++)await new Promise(r=>setTimeout(r,25));
 assert.deepEqual(await evaluate(libraryRows),['电影','剧集','动漫','我的收藏'],'every candidate, in the server order, starts shown');
 assert.equal(await evaluate(`${libraryButton('上移：电影')}.disabled&&${libraryButton('下移：我的收藏')}.disabled`),true);
 await evaluate(`document.querySelectorAll('.tgs-library-row input')[1].click()`);
 assert.deepEqual(await evaluate(savedLayout),['movies','!shows','anime','tigerest-continue'],'hiding a folder saves at once');
 await evaluate(`${libraryButton('上移：动漫')}.click()`);
 assert.deepEqual(await evaluate(libraryRows),['电影','动漫','!剧集','我的收藏']);
 assert.deepEqual(await evaluate(savedLayout),['movies','anime','!shows','tigerest-continue']);
 assert.equal(await evaluate(`document.activeElement.getAttribute('aria-label')`),'上移：动漫','the moved folder keeps the keyboard');
 await evaluate(`${libraryButton('上移：动漫')}.click()`);
 assert.equal(await evaluate(`document.activeElement.closest('.tgs-library-row').querySelector('.tgs-library-name').textContent`),'动漫','at the top, focus falls back to the folder itself');
 for(const index of [0,1,2,3])await evaluate(`(()=>{const box=document.querySelectorAll('.tgs-library-row input')[${index}];if(box.checked)box.click()})()`);
 assert.deepEqual(await evaluate(libraryRows),['!动漫','!电影','!剧集','我的收藏'],'the last shown folder cannot be hidden');
 assert.equal(await evaluate('document.querySelector("#tigerest-settings-overlay .tgs-status").textContent'),'首页至少保留一个媒体夹。');
 await evaluate(`[...document.querySelectorAll('.tgs-home-libraries button')].find(b=>b.textContent==='恢复服务器默认顺序').click()`);
 assert.equal(await evaluate(`saves.filter(save=>save[1]==='libraryLayout').at(-1)[2]`),'','restoring clears this server layout');
 assert.deepEqual(await evaluate(libraryRows),['电影','剧集','动漫','我的收藏']);
 // The summary selector controls the first row, independently of the banner.
 const choose=value=>evaluate(`(()=>{const select=document.querySelector('[data-setting="home.summaryEntry"] select');select.value=String(jmpInfo.settingsDescriptions.home.find(s=>s.key==='summaryEntry').options.findIndex(o=>o.value==='${value}'));select.dispatchEvent(new Event('change'))})()`);
 assert.equal(await evaluate(`document.querySelector('[data-setting="home.summaryEntry"] select').selectedOptions[0].textContent`),'继续观看','Continue Watching is the default');
 await evaluate(`${libraryButton('上移：我的收藏')}.click()`);
 await evaluate(`document.querySelectorAll('.tgs-library-row input')[2].click()`);
 assert.deepEqual(await evaluate(savedLayout),['movies','shows','!tigerest-continue','anime']);
 await choose('favorites');
 assert.deepEqual(await evaluate(`saves.filter(save=>save[1]==='summaryEntry').at(-1)`),['home','summaryEntry','favorites']);
 assert.deepEqual(await evaluate(libraryRows),['电影','剧集','!我的收藏','动漫'],'the banner stays hidden when switching the first row');
 await choose('continue');
 assert.deepEqual(await evaluate(libraryRows),['电影','剧集','!我的收藏','动漫']);
 await evaluate(`[...document.querySelectorAll('.tgs-home-libraries button')].find(b=>b.textContent==='恢复服务器默认顺序').click()`);
 assert.deepEqual(await evaluate(libraryRows),['电影','剧集','动漫','我的收藏']);
 if(process.env.TIGEREST_SETTINGS_SCREENSHOTS){
  fs.mkdirSync(process.env.TIGEREST_SETTINGS_SCREENSHOTS,{recursive:true});
  fs.writeFileSync(path.join(process.env.TIGEREST_SETTINGS_SCREENSHOTS,'settings-home.png'),Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));
 }
 await evaluate('openSettingsCategory("audio")');
 assert.equal(await evaluate('document.querySelectorAll("#tigerest-settings-overlay .tgs-tabs, #tigerest-settings-overlay [role=tablist]").length'),0,
  'content has no duplicate category navigation');
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".mainDrawer [data-settings-category]")].map(row=>row.dataset.settingsCategory)'),
  ['appearance','home','main','video','audio','subtitles','mpv','danmaku','shortcuts'],'all supported categories are in Emby left navigation');
 // Emby's app group becomes the library group; player categories get their own.
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".mainDrawer .navMenuHeader")].map(node=>node.textContent)'),
  ['媒体库设置','播放器设置'],'settings drawer groups library and player settings');
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".mainDrawer .tigerest-player-settings [data-settings-category]")].map(row=>row.dataset.settingsCategory)'),
  ['main','video','audio','subtitles','mpv','danmaku','shortcuts'],'player settings group holds the player categories in order');
 // Emby collapses .collapseContent unless it has an explicit height.
 assert.equal(await evaluate('document.querySelector(".mainDrawer .tigerest-player-settings-items").style.height'),'auto','player group starts expanded');
 await evaluate('document.querySelector(".mainDrawer .tigerest-player-settings .navDrawerCollapseButton").click()');
 assert.equal(await evaluate('document.querySelector(".mainDrawer .tigerest-player-settings-items").style.height'),'0px','player group collapses');
 await evaluate('document.querySelector(".mainDrawer .tigerest-player-settings .navDrawerCollapseButton").click()');
 assert.equal(await evaluate('document.querySelector(".mainDrawer .tigerest-player-settings-items").style.height'),'auto','player group expands again');
 // The phone layout reaches settings through Emby's settings page, which renders the same rows.
 await evaluate('renderSettingsPage()');
 await new Promise(resolve=>setTimeout(resolve,50));
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".dynamicRoutes .navMenuHeader h3")].map(node=>node.textContent)'),
  ['媒体库设置','播放器设置'],'settings page groups library and player settings');
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".dynamicRoutes .tigerest-player-settings-page [data-settings-category]")].map(row=>row.dataset.settingsCategory)'),
  ['main','video','audio','subtitles','mpv','danmaku','shortcuts'],'settings page player group holds the player categories in order');
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".dynamicRoutes .listItemBodyText")].filter(node=>node.offsetParent).map(node=>node.textContent).slice(0,3)'),
  ['General','外观','首页设置'],'settings page library group keeps the library categories');
 await evaluate('document.querySelector(".dynamicRoutes .tigerest-player-settings-page [data-settings-category=video]").click()');
 await new Promise(resolve=>setTimeout(resolve,80));
 assert.equal(await evaluate('document.querySelector("#tigerest-settings-overlay .tgs-section.active")?.dataset.section'),'video','a grouped page row opens its category');
 await evaluate('document.querySelector(".dynamicRoutes").remove()');
 await evaluate('openSettingsCategory("audio")');
 const playbackCategoryTitle=await evaluate('window.tigerestAndroidApi ? "播放器" : "MPV 画质与插件"');
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".mainDrawer .listItemBodyText")].filter(node=>node.offsetParent).map(node=>node.textContent)'),
  ['General','外观','首页设置','客户端','视频','音频','字幕',playbackCategoryTitle,'弹幕样式','快捷键'],'native menu has categories without a redundant parent entry');
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".mainDrawer [data-settings-category] .md-icon")].map(node=>node.textContent.codePointAt(0))'),
  [0xe40a,0xe88a,0xe30c,0xe04b,0xe050,0xe01c,0xe024,0xe0b7,0xe312],'native rows render each semantic category icon instead of arrows');
 await assertDrawerAlignment('desktop');
 await evaluate(`document.querySelectorAll('.mainDrawer .listItem-content').forEach(node=>node.classList.replace('navMenuOption-listItem-content','navMenuOption-listItem-content-reduceleftpadding'))`);
 await assertDrawerAlignment('TV wrapper');
 await evaluate(`document.querySelectorAll('.mainDrawer .listItem-content').forEach(node=>node.classList.replace('navMenuOption-listItem-content-reduceleftpadding','navMenuOption-listItem-content'))`);
 assert.ok(await evaluate('document.querySelectorAll(".tgs-setting").length>70'),'all supported setting definitions render');
 assert.equal(await evaluate('[...document.querySelectorAll(".tgs-setting input,.tgs-setting select,.tgs-setting textarea")].every(input=>input.labels?.length===1)'),true,'every input is associated with its visible form label');
 await evaluate(`(()=>{const search=document.querySelector('.tgs-search');search.value='透明度';search.dispatchEvent(new Event('input'))})()`);
 // The search goes through every page.
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".tgs-setting")].filter(row=>row.offsetHeight>0).map(row=>row.dataset.setting)'),['subtitles.background_transparency','danmaku.opacity'],'search finds the settings of other pages');
 assert.match(await evaluate('document.querySelector(".tgs-found").textContent'),/2 项/);
 assert.equal(await evaluate('document.querySelector(".tgs-empty").hidden'),true);
 await evaluate(`(()=>{const search=document.querySelector('.tgs-search');search.value='没有这一项';search.dispatchEvent(new Event('input'))})()`);
 assert.equal(await evaluate('document.querySelector(".tgs-empty").hidden'),false);
 await evaluate(`(()=>{const search=document.querySelector('.tgs-search');search.value='透明度';search.dispatchEvent(new Event('input'))})()`);
 await evaluate(`document.querySelector('.tgs-section.has-matches[data-section=danmaku] .tgs-open-section').click()`);
 assert.equal(await evaluate('document.querySelector(".tgs-search").value'),'','opening the page of a match ends the search');
 assert.deepEqual(await evaluate('[...document.querySelectorAll(".tgs-section")].filter(group=>group.offsetHeight>0).map(group=>group.dataset.section)'),['danmaku']);
 await evaluate(`const opacity=document.querySelector('[data-setting="danmaku.opacity"] select');opacity.value=String(jmpInfo.settingsDescriptions.danmaku.find(s=>s.key==='opacity').options.findIndex(o=>o.value===0.5));opacity.dispatchEvent(new Event('change'))`);
 assert.deepEqual(await evaluate('saves.at(-1)'),['danmaku','opacity',0.5],'selected values reach persistence immediately');
 await evaluate(`document.querySelector('[data-section="danmaku"] .tgs-reset').click();new Promise(resolve=>setTimeout(resolve,50))`);
 // The page asks in its own dialog; a native confirm() could freeze the page.
 assert.match(await evaluate('document.querySelector(".tgs-confirm-modal")?.textContent||""'),/恢复“弹幕样式”的默认设置/);
 // Refused with Escape: the button that asked has the focus again, so the next Escape is still the window's own.
 const danmakuReset=`document.querySelector('[data-section="danmaku"] .tgs-reset')`;
 const refused=await evaluate(`(()=>{document.querySelector('.tgs-confirm-modal button').click();${danmakuReset}.focus();${danmakuReset}.click();
  const asked=document.querySelector('.tgs-confirm-modal:not(.tg-leaving)').contains(document.activeElement);
  document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}));
  return {asked,focus:document.activeElement===${danmakuReset},open:!!document.querySelector('#tigerest-settings-overlay')};})()`);
 assert.deepEqual(refused,{asked:true,focus:true,open:true});
 await evaluate(`new Promise(resolve=>setTimeout(resolve,300)).then(()=>{${danmakuReset}.click();return new Promise(resolve=>setTimeout(resolve,50))})`);
 await evaluate(`[...document.querySelectorAll('.tgs-confirm-modal button')].find(b=>b.textContent==='恢复默认').click();new Promise(resolve=>setTimeout(resolve,50))`);
 assert.deepEqual(await evaluate('resets'),['danmaku']);
 assert.equal(await evaluate('jmpInfo.settings.danmaku.opacity'),0.7,'reset restores defaults');
 assert.equal(await evaluate('document.querySelectorAll("#tigerest-settings-style").length'),1,'reset releases prior style and controls');
 // 弹幕服务地址: tidied before it is saved; an unusable address is refused with its reason.
 const apiServer=`document.querySelector('[data-setting="danmaku.apiServer"] input')`;
 const typeApiServer=value=>evaluate(`(()=>{const input=${apiServer};input.value=${JSON.stringify(value)};input.dispatchEvent(new Event('change'));return true})()`);
 assert.equal(await evaluate(`${apiServer}.placeholder`),'留空使用大河弹幕服务','the empty provider address names the default');
 const savesBefore=await evaluate('saves.length');
 await typeApiServer(' HTTPS://Danmu.Example.test/token/ |自建， http://192.168.1.5:7768#备用 ');
 assert.deepEqual(await evaluate('saves.at(-1)'),['danmaku','apiServer','https://danmu.example.test/token|自建,http://192.168.1.5:7768#备用'],
  'providers are saved in order with paths and notes, Chinese commas accepted');
 assert.equal(await evaluate(`${apiServer}.value`),'https://danmu.example.test/token|自建,http://192.168.1.5:7768#备用');
 assert.match(await evaluate('document.querySelector(".tgs-status").textContent'),/重新打开视频后生效/);
 for(const rejected of ['danmu.example.test/token','https://user:pass@danmu.example.test','https://danmu.example.test/?token=1','ftp://danmu.example.test']){
  await typeApiServer(`https://ok.example.test,${rejected}`);
  assert.equal(await evaluate('saves.length'),savesBefore+1,`unusable address is not saved: ${rejected}`);
  assert.match(await evaluate('document.querySelector(".tgs-status").textContent'),/不是可用的弹幕服务地址/);
  assert.equal(await evaluate(`${apiServer}.getAttribute('aria-invalid')`),'true','the field is marked invalid');
 }
 await typeApiServer('  ');
 assert.deepEqual(await evaluate('saves.at(-1)'),['danmaku','apiServer',''],'clearing returns to our service');
 assert.equal(await evaluate(`${apiServer}.hasAttribute('aria-invalid')`),false);
 // 快捷键: the shared editor saves only the actions whose keys differ from the defaults.
 await evaluate('openSettingsCategory("shortcuts")');
 for(let i=0;i<40&&!(await evaluate(`document.querySelectorAll('[data-section="shortcuts"] .tsc-row').length===7`));i++)await new Promise(r=>setTimeout(r,25));
 assert.deepEqual(await evaluate(`[...document.querySelectorAll('[data-section="shortcuts"] .tsc-group > h3')].map(node=>node.textContent)`),['播放','跳转','声音','界面','自定义按键文件'],
  'groups without actions are left out; the user key file comes last');
 const keysOf=id=>evaluate(`[...document.querySelectorAll('.tsc-row[data-action="${id}"] kbd')].map(node=>node.textContent)`);
 const rowText=id=>evaluate(`document.querySelector('.tsc-row[data-action="${id}"]').textContent`);
 const bindings=()=>evaluate(`saves.filter(save=>save[0]==='shortcuts').at(-1)?.[2]`);
 const shortcutSaves=()=>evaluate(`saves.filter(save=>save[0]==='shortcuts').length`);
 // Pressed on the focused button, so the settings page's own Esc handler would see it too.
 const pressKey=(key,code,modifiers={})=>evaluate(`document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:${JSON.stringify(key)},code:${JSON.stringify(code)},bubbles:true,cancelable:true,...${JSON.stringify(modifiers)}}))`);
 const record=async(id,key,code,modifiers)=>{
  await evaluate(`document.querySelector('.tsc-row[data-action="${id}"] .tsc-add').click()`);
  assert.equal(await evaluate('document.activeElement.textContent'),'按下新按键…');
  await pressKey(key,code,modifiers);
 };
 assert.deepEqual(await keysOf('pause'),['空格','P']);
 assert.match(await rowText('menu'),/未设置/);
 assert.match(await rowText('menu'),/启用 uosc 界面/,'an action whose script is off says so');
 await record('mute','k','KeyK');
 assert.deepEqual(await keysOf('mute'),['M','K']);
 assert.equal(await bindings(),JSON.stringify({version:1,actions:{mute:['m','k']}}),'a new key is saved at once');
 assert.match(await evaluate('document.querySelector(".tgs-status").textContent'),/「静音」加上 K/);
 await record('mute',' ','Space');
 assert.match(await rowText('mute'),/空格 已用于「暂停 \/ 继续」/,'a key another action has is only moved when asked');
 assert.equal(await shortcutSaves(),1);
 await evaluate(`[...document.querySelectorAll('.tsc-row[data-action="mute"] button')].find(b=>b.textContent==='改给这一项').click()`);
 assert.deepEqual(await keysOf('pause'),['P']);
 assert.deepEqual(await keysOf('mute'),['M','K','空格']);
 assert.equal(await bindings(),JSON.stringify({version:1,actions:{pause:['p'],mute:['m','k','SPACE']}}));
 await record('stop','Escape','Escape');
 assert.equal(await evaluate('!!document.querySelector("#tigerest-settings-overlay .tgs-section.active[data-section=shortcuts]")'),true,
  'Esc pressed while recording is the key being recorded, not the page closing');
 assert.match(await rowText('stop'),/Esc 已经是这一项的按键/);
 await record('pause','F4','F4',{altKey:true});
 assert.match(await rowText('pause'),/Alt \+ F4 留给关闭窗口/);
 await record('pause','Shift','ShiftLeft',{shiftKey:true});
 assert.equal(await evaluate('document.activeElement.textContent'),'按下新按键…','a modifier alone keeps waiting');
 await evaluate('document.activeElement.blur()');
 assert.equal(await evaluate(`document.querySelector('.tsc-row[data-action="pause"] .tsc-add').textContent`),'＋ 按键','leaving the button stops recording');
 assert.equal(await shortcutSaves(),2,'refused and cancelled keys save nothing');
 await evaluate(`document.querySelector('[aria-label="「静音」去掉 K"]').click()`);
 assert.deepEqual(await keysOf('mute'),['M','空格']);
 await evaluate(`document.querySelector('.tsc-row[data-action="pause"] [aria-label^="「暂停 / 继续」恢复默认"]').click()`);
 assert.deepEqual(await keysOf('pause'),['空格','P']);
 assert.deepEqual(await keysOf('mute'),['M'],'restoring a default takes its key back');
 assert.equal(await bindings(),'','nothing differs from the defaults any more');
 assert.equal(await evaluate(`document.querySelectorAll('[data-section="shortcuts"] .tsc-changed').length`),0);
 await evaluate(`(()=>{const search=document.querySelector('.tgs-search');search.value='静音';search.dispatchEvent(new Event('input'))})()`);
 assert.deepEqual(await evaluate(`[...document.querySelectorAll('[data-section="shortcuts"] .tsc-row')].filter(row=>row.offsetHeight>0).map(row=>row.dataset.action)`),['mute'],
  'the page search finds shortcuts');
 await evaluate(`(()=>{const search=document.querySelector('.tgs-search');search.value='';search.dispatchEvent(new Event('input'))})()`);
 // A seek action's step: seconds and exactness, saved beside the keys.
 const stepField=`document.querySelector('.tsc-row[data-action="seek-back"] [data-control=seconds]')`;
 const stepExact=`document.querySelector('.tsc-row[data-action="seek-back"] [data-control=exact]')`;
 const typeStep=value=>evaluate(`(()=>{const field=${stepField};field.focus();field.value=${JSON.stringify(value)};field.dispatchEvent(new Event('input',{bubbles:true}));field.dispatchEvent(new Event('change',{bubbles:true}))})();new Promise(resolve=>setTimeout(resolve,20))`);
 assert.equal(await evaluate(`${stepField}.value`),'5');
 const stepSaves=await shortcutSaves();
 await typeStep('0');
 assert.equal(await evaluate(`${stepField}.value`),'5','a step the player cannot take is put back');
 assert.match(await evaluate('document.querySelector(".tgs-status").textContent'),/0\.1 到 3600/);
 assert.equal(await shortcutSaves(),stepSaves,'and saves nothing');
 await typeStep('3');
 assert.equal(await bindings(),JSON.stringify({version:1,actions:{},seek:{'seek-back':{seconds:3,exact:false}}}));
 assert.match(await evaluate('document.querySelector(".tgs-status").textContent'),/「后退 5 秒」改为「后退 3 秒」/);
 assert.equal(await evaluate(`document.activeElement===${stepField}`),true,'the field keeps the focus when its row is drawn again');
 await evaluate(`${stepExact}.click();new Promise(resolve=>setTimeout(resolve,20))`);
 assert.equal(await bindings(),JSON.stringify({version:1,actions:{},seek:{'seek-back':{seconds:3,exact:true}}}));
 await record('mute','ArrowLeft','ArrowLeft');
 assert.match(await rowText('mute'),/← 已用于「后退 3 秒（精确）」/,'other rows name the action by its step');
 await evaluate(`[...document.querySelectorAll('.tsc-row[data-action="mute"] button')].find(b=>b.textContent==='不改').click()`);
 await evaluate(`document.querySelector('.tsc-row[data-action="seek-back"] [title^="恢复默认：后退 5 秒，←"]').click()`);
 assert.equal(await bindings(),'','restoring a row restores its step');
 assert.equal(await evaluate(`${stepField}.value+${stepExact}.checked`),'5false');
 await record('audio-next','a','KeyA');
 assert.equal(await bindings(),JSON.stringify({version:1,actions:{'audio-next':['SHARP','a']}}));
 await evaluate(`document.querySelector('[data-section="shortcuts"] .tgs-reset').click();new Promise(resolve=>setTimeout(resolve,50))`);
 assert.match(await evaluate('document.querySelector(".tgs-confirm-modal")?.textContent||""'),/把全部快捷键恢复为默认按键/);
 await evaluate(`[...document.querySelectorAll('.tgs-confirm-modal button')].find(b=>b.textContent==='恢复默认').click();new Promise(resolve=>setTimeout(resolve,50))`);
 assert.equal(await bindings(),'','the page reset clears the hidden bindings setting');
 assert.deepEqual(await keysOf('audio-next'),['#']);
 assert.deepEqual(await evaluate('resets'),['danmaku'],'the generic reset, which keeps hidden settings, is not used');
 // input-custom.conf: the page shows it and opens it in a text editor; only the user writes it.
 const custom=`document.querySelector('[data-section="shortcuts"] .tsc-custom')`;
 assert.match(await evaluate(`${custom}.textContent`),/用 mpv 的 input\.conf 写法绑定任意命令.*input-custom\.conf/);
 assert.equal(await evaluate(`${custom}.querySelector('.tsc-button').textContent`),'新建并编辑');
 await evaluate(`${custom}.querySelector('.tsc-button').click();new Promise(resolve=>setTimeout(resolve,20))`);
 assert.deepEqual(await evaluate('opens'),['D:/profile/mpv/input-custom.conf']);
 // Saved in the editor: the player reads it again and says so.
 await evaluate(`Object.assign(shortcutState,{customExists:true,customBindings:[{key:'1',command:'set window-scale 1.0',line:2},{key:'m',command:'cycle deband',line:3}],
  customProblems:[{line:5,text:'MBTN_LEFT cycle pause',reason:'认不出按键「MBTN_LEFT」，这里只能用键盘按键'}]});customChanged.forEach(f=>f());new Promise(resolve=>setTimeout(resolve,50))`);
 assert.equal(await evaluate(`${custom}.querySelector('.tsc-button').textContent`),'编辑文件');
 assert.deepEqual(await evaluate(`[...${custom}.querySelectorAll('.tsc-lines > *')].map(node=>node.textContent)`),['1','set window-scale 1.0','M','cycle deband']);
 assert.match(await evaluate(`${custom}.textContent`),/第 5 行没有生效：认不出按键「MBTN_LEFT」/);
 assert.match(await evaluate(`document.querySelector('.tsc-row[data-action="mute"] .tsc-key.tsc-taken')?.title||''`),/自定义按键文件第 3 行用了 M/,
  'a key the file takes is struck through on its action');
 const customSaves=await shortcutSaves();
 await record('pause','m','KeyM');
 assert.match(await rowText('pause'),/M 写在自定义按键文件第 3 行，那里优先/);
 assert.equal(await shortcutSaves(),customSaves,'a key the file binds is not given to an action');
 await evaluate(`(()=>{const search=document.querySelector('.tgs-search');search.value='window-scale';search.dispatchEvent(new Event('input'))})()`);
 assert.equal(await evaluate(`${custom}.querySelector('.tsc-row').offsetHeight>0`),true,'the page search finds the file\'s commands');
 await evaluate(`(()=>{const search=document.querySelector('.tgs-search');search.value='';search.dispatchEvent(new Event('input'))})()`);
 await evaluate(`Object.assign(shortcutState,{customBindings:[],customProblems:[]});customChanged.forEach(f=>f());new Promise(resolve=>setTimeout(resolve,50))`);
 assert.equal(await evaluate(`document.querySelectorAll('[data-section="shortcuts"] .tsc-taken').length`),0);
 if(process.env.TIGEREST_SETTINGS_SCREENSHOTS){
  fs.mkdirSync(process.env.TIGEREST_SETTINGS_SCREENSHOTS,{recursive:true});
  fs.writeFileSync(path.join(process.env.TIGEREST_SETTINGS_SCREENSHOTS,'settings-shortcuts.png'),Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));
 }
 await evaluate('openSettingsCategory("danmaku")');
 await evaluate('renderSettingsDrawer();new Promise(resolve=>setTimeout(resolve,20))');
 assert.equal(await evaluate('document.querySelectorAll(".mainDrawer [data-settings-category]").length'),9,'rerender does not duplicate native menu entries');
 assert.equal(await evaluate('document.querySelector(".tgs-section.active").dataset.section'),'danmaku','a redrawn drawer leaves the open page');
 await evaluate(`(()=>{const container=document.querySelector('.navDrawerItemsContainer');const rowItems=new Map([...container.children].map((row,index)=>[row,container.items[index]]));container.getItemFromElement=row=>rowItems.get(row);container.items=null;container.getItem=()=>null;for(const row of container.children){delete row.dataset.index;row.querySelector('.listItemBodyText').textContent=rowItems.get(row).Name;}window.virtualRowItems=rowItems;})()`);
 assert.equal(await evaluate('document.querySelectorAll(".mainDrawer [data-settings-category]").length'),9,'virtualized native rows resolve through getItemFromElement');
 await call('Emulation.setDeviceMetricsOverride',{width:360,height:740,deviceScaleFactor:1,mobile:true});
 await evaluate('new Promise(resolve=>requestAnimationFrame(()=>requestAnimationFrame(resolve)))');
 assert.equal(await evaluate('document.documentElement.scrollWidth<=innerWidth'),true,'phone has no document overflow');
 assert.equal(await evaluate('document.querySelectorAll(".tgs-tabs").length'),0,'phone has no horizontal category strip');
 await evaluate('document.querySelector(".mainDrawer").classList.add("drawer-open");document.querySelector("[data-settings-category=video]").focus()');
 await assertDrawerAlignment('phone drawer');
 assert.equal(await evaluate('document.activeElement.dataset.settingsCategory'),'video','native category accepts focus');
 await call('Input.dispatchKeyEvent',{type:'keyDown',key:'Enter',code:'Enter',windowsVirtualKeyCode:13,nativeVirtualKeyCode:13,text:'\r'});
 await call('Input.dispatchKeyEvent',{type:'keyUp',key:'Enter',code:'Enter',windowsVirtualKeyCode:13,nativeVirtualKeyCode:13});
 await evaluate('new Promise(resolve=>setTimeout(resolve,60))');
 assert.equal(await evaluate('document.querySelector(".tgs-section.active").dataset.section'),'video','native menu remains keyboard activatable');
 assert.equal(await evaluate('document.querySelector(".mainDrawer").classList.contains("drawer-open")'),false,'native navigation action can close the mobile drawer');
 await evaluate('settingsController.onPause({});settingsController.onResume({});new Promise(resolve=>setTimeout(resolve,50))');
 assert.equal(await evaluate('document.querySelector(".tgs-section.active").dataset.section'),'video','cached route resumes the same category');
 // In a wide window the settings stay centered beside the list.
 await call('Emulation.setDeviceMetricsOverride',{width:2560,height:1440,deviceScaleFactor:1,mobile:false});
 const wide=await evaluate(`(async()=>{await new Promise(r=>requestAnimationFrame(()=>requestAnimationFrame(r)));
  const page=document.querySelector('.tgs-section.active').getBoundingClientRect(),content=document.querySelector('.tgs-content'),box=content.getBoundingClientRect();return {left:page.left-box.left,right:box.left+content.clientWidth-page.right,width:page.width}})()`);
 assert.ok(wide.left>100&&Math.abs(wide.left-wide.right)<=2&&wide.width>700,'wide window centers the settings '+JSON.stringify(wide));
 await call('Emulation.setDeviceMetricsOverride',{width:1280,height:900,deviceScaleFactor:1,mobile:false});
 if(process.env.TIGEREST_SETTINGS_SCREENSHOTS){
  fs.mkdirSync(process.env.TIGEREST_SETTINGS_SCREENSHOTS,{recursive:true});
  fs.writeFileSync(path.join(process.env.TIGEREST_SETTINGS_SCREENSHOTS,'settings-phone.png'),Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));
  await evaluate('document.querySelector(".mainDrawer").classList.add("drawer-open")');
  fs.writeFileSync(path.join(process.env.TIGEREST_SETTINGS_SCREENSHOTS,'settings-phone-drawer.png'),Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));
  await call('Emulation.setDeviceMetricsOverride',{width:1280,height:900,deviceScaleFactor:1,mobile:false});
  fs.writeFileSync(path.join(process.env.TIGEREST_SETTINGS_SCREENSHOTS,'settings-desktop.png'),Buffer.from((await call('Page.captureScreenshot',{format:'png'})).data,'base64'));
 }
 // Return leaves the route, and the window goes when the next page shows.
 assert.equal(await evaluate('window.tigerestClientMenuBack()'),true,'the system Back is the window\'s own return');
 await evaluate('new Promise(resolve=>setTimeout(resolve,320))');
 assert.equal(await evaluate('window.returned'),true,'the return leaves the Emby route');
 assert.equal(await evaluate('!!document.querySelector("#tigerest-settings-overlay")'),false);
 assert.equal(await evaluate('window.tigerestClientMenuBack()'),false,'Back belongs to the router again');
 assert.equal(await evaluate('document.querySelectorAll("#tigerest-settings-style").length'),0);
 await evaluate('document.querySelector("#origin").focus();mountTigerestSettings(null,"audio").then(value=>window.mount=value)');
 assert.equal(await evaluate('document.querySelector("#tigerest-settings-overlay [role=dialog]")?.getAttribute("aria-modal")'),'true');
 assert.equal(await evaluate('document.activeElement.getAttribute("role")'),'dialog','the window opens without a ring around the search field');
 await evaluate(`document.activeElement.dispatchEvent(new KeyboardEvent('keydown',{key:'t',bubbles:true}))`);
 assert.equal(await evaluate('document.activeElement.classList.contains("tgs-search")'),true,'typing goes to the search');
 // A phone has one thing at a time: the page asked for, then the list of pages.
 const phoneView=()=>evaluate(`(()=>{const shown=selector=>!!document.querySelector('#tigerest-settings-overlay '+selector)?.getClientRects().length;
  return {list:shown('.tgs-nav'),page:shown('.tgs-content'),title:[...document.querySelectorAll('.tgs-header h1')].find(node=>node.getClientRects().length).textContent,active:document.querySelector('.tgs-section.active').dataset.section}})()`);
 await call('Emulation.setDeviceMetricsOverride',{width:390,height:844,deviceScaleFactor:1,mobile:true});
 assert.deepEqual(await phoneView(),{list:false,page:true,title:'音频',active:'audio'},'a page asked for by name opens first');
 await evaluate('document.querySelector(".tgs-all").click()');
 assert.deepEqual(await phoneView(),{list:true,page:false,title:'设置',active:'audio'});
 await evaluate(`document.querySelector('.tgs-nav-item[data-section="home"]').click()`);
 assert.deepEqual(await phoneView(),{list:false,page:true,title:'首页设置',active:'home'});
 await evaluate('document.querySelector(".tgs-close").click()');
 assert.equal((await phoneView()).list,true,'the return goes back to the list first');
 await call('Emulation.setDeviceMetricsOverride',{width:1280,height:900,deviceScaleFactor:1,mobile:false});
 await evaluate(`window.heard=[];addEventListener('keydown',event=>heard.push(event.key),{once:true});document.activeElement.blur();
  document.body.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))`);
 assert.equal(await evaluate('!!document.querySelector("#tigerest-settings-overlay")'),false);
 assert.deepEqual(await evaluate('heard'),[],'an Escape that closes the window is no Back for the page below, also when nothing had the focus');
 assert.equal(await evaluate('document.activeElement.id'),'origin','fallback closes and restores focus');
 // A phone or tablet opens the settings with the dialog focused: a focused search
 // field would raise the on-screen keyboard over the lower half of the page.
 for(const flag of ['tigerestAndroidApi','tigerestIPadApi']){
  await evaluate(`window.${flag}={};mountTigerestSettings(null,"audio").then(value=>window.mount=value)`);
  assert.deepEqual(await evaluate(`(()=>{const dialog=document.querySelector('#tigerest-settings-overlay [role=dialog]');
   return {dialog:document.activeElement===dialog,search:document.activeElement.classList.contains('tgs-search'),tab:dialog.tabIndex,
    ring:dialog.matches(':focus-visible')?getComputedStyle(dialog).outlineStyle:'no focus ring to hide'};})()`),
   {dialog:true,search:false,tab:-1,ring:'none'},flag+' opens the settings without the keyboard or a ring around the page');
  await evaluate(`window.mount.dispose();delete window.${flag}`);
  assert.equal(await evaluate('!!document.querySelector("#tigerest-settings-overlay")'),false);
 }
 // Use the actual Android player entry script. A reset builds its page again in
 // the same window, so the native video surface stays behind it throughout.
 const activity=fs.readFileSync(path.resolve(__dirname,'../android/app/src/main/java/top/tigerest/theater/MainActivity.kt'),'utf8');
 const playerScript=activity.match(/fun showWebSettings\([\s\S]*?evaluateJavascript\("([^"]+)"/)[1];
 const backScript=activity.match(/web\.evaluateJavascript\("([^"]*tigerestClosePlayerSettings[^"]*)"/)[1];
 const openPlayerSettings=section=>evaluate(playerScript.replace('${JSONObject.quote(section)}',JSON.stringify(section)));
 const playerState=()=>evaluate(`({section:document.querySelector('#tigerest-settings-overlay .tgs-section.active')?.dataset.section||null,
  returned:window.videoRestores,confirm:!!document.querySelector('.tgs-confirm-modal'),overflow:document.body.style.overflow})`);
 const resetOverlaySection=()=>evaluate(`document.querySelector('#tigerest-settings-overlay .tgs-section.active .tgs-reset').click();
  document.querySelector('.tgs-confirm-modal button:last-child').click()`);
 const holdMount=()=>evaluate(`window.resumeMount=null;window.originalDiagnostics=api.player.mpvDiagnostics;
  api.player.mpvDiagnostics=()=>new Promise(resolve=>{window.resumeMount=()=>{api.player.mpvDiagnostics=originalDiagnostics;resolve({});}});void 0`);
 await evaluate(`window.videoRestores=0;window.tigerestAndroidApi={player:{setVideoOnlyMode:on=>{if(on)videoRestores++}}}`);
 const before=await playerState();
 assert.equal(await openPlayerSettings('video'),true);
 await holdMount();
 await resetOverlaySection();
 const inVideo={...before,section:'video',overflow:'hidden'};
 assert.deepEqual(await playerState(),inVideo,'the window stays while the player is asked again after a reset');
 await evaluate('resumeMount()');
 assert.deepEqual(await playerState(),inVideo,'reset keeps the active player section');
 assert.equal(await evaluate("document.querySelectorAll('#tigerest-settings-overlay .tgs-section[data-section=video]').length"),1);
 await resetOverlaySection();
 await evaluate("document.querySelector('#tigerest-settings-overlay .tgs-close').click()");
 assert.deepEqual(await playerState(),{...before,returned:1},'closing after repeated resets restores native playback exactly once');
 const closed={...before,returned:1};
 // Native Back restores video itself. Closing the web session must be silent
 // even if a late diagnostics result arrives during a subsequent visit.
 await holdMount();
 await openPlayerSettings('video');
 await evaluate(backScript);
 await evaluate('api.player.mpvDiagnostics=originalDiagnostics;void 0');
 await openPlayerSettings('danmaku');
 await evaluate('resumeMount()');
 assert.deepEqual(await playerState(),{...closed,section:'danmaku',overflow:'hidden'},'a late first mount cannot replace or close a new session');
 await evaluate("document.querySelector('#tigerest-settings-overlay .tgs-section.active .tgs-reset').click()");
 assert.equal((await playerState()).confirm,true);
 await evaluate(backScript);
 assert.deepEqual(await playerState(),closed,'system Back also removes an in-page confirmation');
 await openPlayerSettings('video');
 await holdMount();
 await resetOverlaySection();
 await evaluate(backScript);
 await evaluate('resumeMount()');
 assert.deepEqual(await playerState(),closed,'system Back during reset leaves no replacement behind');
 await openPlayerSettings('video');
 await evaluate(`document.querySelector('#tigerest-settings-overlay .tgs-nav-item[data-section=appearance]').click()`);
 await resetOverlaySection();
 assert.deepEqual(await playerState(),{...closed,section:'appearance',overflow:'hidden'},'reset keeps the category chosen after entering from video');
 await evaluate(backScript);
 assert.deepEqual(await playerState(),closed,'system Back after a reset closes the window silently');
 await openPlayerSettings('danmaku');
 await evaluate(`window.saveReset=api.settings.resetToDefault;api.settings.resetToDefault=async()=>{throw Error('offline')};void 0`);
 await resetOverlaySection();
 assert.equal(await evaluate("document.querySelector('#tigerest-settings-overlay .tgs-section.active .tgs-reset').disabled"),false,'failed reset allows retry');
 await evaluate(`api.settings.resetToDefault=()=>new Promise(resolve=>{window.finishReset=resolve});void 0`);
 await resetOverlaySection();
 await evaluate("document.querySelector('#tigerest-settings-overlay .tgs-close').click()");
 await evaluate('api.settings.resetToDefault=saveReset;finishReset()');
 assert.deepEqual(await playerState(),{...before,returned:2},'a late reset reply cannot reopen a closed overlay');
 await openPlayerSettings('video');
 await evaluate('document.dispatchEvent(new KeyboardEvent("keydown",{key:"Escape",bubbles:true}))');
 assert.deepEqual(await playerState(),{...before,returned:3},'Escape closes the current player session once');
 await evaluate('mountTigerestSettings(null,"audio").then(panel=>window.mount=panel)');
 await openPlayerSettings('video');
 assert.deepEqual(await playerState(),{...before,section:'audio',returned:4,overflow:'hidden'},'an unavailable overlay returns to playback without taking ownership of another entry');
 await evaluate('window.mount.dispose()');
 assert.deepEqual(await playerState(),{...before,returned:4},'a non-player overlay cannot trigger a player return');
 const overlayStyles=()=>evaluate(`[...document.head.querySelectorAll('style')].filter(s=>s.textContent.includes('#tigerest-settings-overlay {')).length`);
 const stylesBefore=await overlayStyles();
 await evaluate('window.videoDescriptions=jmpInfo.settingsDescriptions.video;jmpInfo.settingsDescriptions.video={};void 0');
 await openPlayerSettings('video');
 await evaluate('new Promise(resolve=>setTimeout(resolve,20))');
 await evaluate('jmpInfo.settingsDescriptions.video=videoDescriptions;void 0');
 assert.deepEqual(await playerState(),{...before,returned:5},'a window that cannot be filled returns to the player once');
 assert.equal(await overlayStyles(),stylesBefore,'a failed mount cannot leak styles');
 await evaluate('delete window.tigerestAndroidApi');
 assert.equal(await openPlayerSettings('video'),false,'a page without the Android bridge declines the session for native fallback');
 console.log('Android settings JS: delayed reset, repeated resets, system Back, stale mount, Escape and failed entry passed');
 // Jellyfin has no Emby settings route: its user menu opens the overlay, which
 // reads the account from the connection manager the Jellyfin plugin received.
 await evaluate(fs.readFileSync(path.resolve(__dirname,'../native/jellyfinPlugin.js'),'utf8'));
 await evaluate(`(()=>{const account=(server,user,names)=>({serverId:()=>server,getCurrentUserId:()=>user,
  getUserViews:async()=>({Items:names.map((Name,index)=>({Id:server+'-'+index,Name}))})});
  window.jellyfinAccounts={alice:account('jf-a','alice',['电影','剧集']),bob:account('jf-b','bob',['纪录片']),signedOut:account('jf-b',null,[])};
  window.jellyfinAccount=jellyfinAccounts.alice;
  // The embedded client also injects the community and watch-together plugins. They need
  // the native bridge this fixture replaced, and the settings do not use them.
  const unrelated={_communityPlugin:window._communityPlugin,_watchTogetherPlugin:window._watchTogetherPlugin};
  window._communityPlugin=window._watchTogetherPlugin=undefined;
  try{window.jellyfinPlugin=new _tigerestJellyfinPlugin({events:{on(){}},appRouter:{show(){}},ServerConnections:{currentApiClient:()=>jellyfinAccount}});}
  finally{Object.assign(window,unrelated);}})()`);
 const overlayLibraries=async account=>{
  const message=`document.querySelector('#tigerest-settings-overlay .tgs-home-libraries > .tgs-help:not(.fieldDescription)')`;
  await evaluate(`jellyfinAccount=jellyfinAccounts.${account};openTigerestSettings('home').then(value=>window.mount=value)`);
  for(let i=0;i<40&&!(await evaluate(`!!${message}&&${message}.textContent!=='正在读取媒体夹…'`));i++)await new Promise(r=>setTimeout(r,25));
  const shown=await evaluate(`({rows:[...document.querySelectorAll('#tigerest-settings-overlay .tgs-library-name')].map(node=>node.textContent),message:${message}.textContent})`);
  await evaluate(`document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))`);
  assert.equal(await evaluate('!!document.querySelector("#tigerest-settings-overlay")'),false);
  return shown;
 };
 // The switch of the native pages says when they cannot be drawn here, and nothing when they are only off.
 const nativeNote=async reason=>{
  await evaluate(`window.TigerestNativePages={refused:()=>${JSON.stringify(reason)}};openTigerestSettings("main")`);
  const text=await evaluate(`document.querySelector('.tgs-section.active [data-setting="main.nativePages"]').textContent`);
  await evaluate(`delete window.TigerestNativePages;document.dispatchEvent(new KeyboardEvent('keydown',{key:'Escape',bubbles:true}))`);
  return text;
 };
 assert.match(await nativeNote('stage'),/当前不可用，正在使用网页版/);assert.doesNotMatch(await nativeNote('off'),/当前不可用/);
 assert.deepEqual(await overlayLibraries('alice'),{rows:['电影','剧集','我的收藏'],message:''},'Jellyfin overlay lists the signed-in account folders');
 assert.deepEqual(await overlayLibraries('bob'),{rows:['纪录片','我的收藏'],message:''},'a server or account switch shows the new account');
 assert.deepEqual(await overlayLibraries('signedOut'),{rows:[],message:'登录服务器后，可以在这里选择首页显示的媒体夹。'},'signed out keeps no old account');
 // The non-player Android Back path goes to WebView history or closes the
 // activity when this expression returns false. Neither may happen under a dialog.
 const normalBack=fs.readFileSync(path.resolve(__dirname,'../android/app/src/main/java/top/tigerest/theater/WebHost.kt'),'utf8').match(/view\.evaluateJavascript\("([^"]*tigerestClientMenuBack[^"]*)"/)[1];
 const systemBack=()=>evaluate(normalBack);
 await evaluate(`window.tigerestAndroidApi={};window.savedMotion=window.TigerestHomeMotion;
  window.underlyingBacks=0;window.TigerestHomeMotion={handleNativeBack(){underlyingBacks++;return false}};
  jellyfinAccount=jellyfinAccounts.alice;document.getElementById("origin").focus()`);
 const idle=await playerState();
 await evaluate('openTigerestSettings("main")');
 assert.equal(await systemBack(),true,'Android Back closes Jellyfin client settings before navigating away');
 assert.deepEqual(await playerState(),idle,'Back cleans up the non-player overlay without showing video');
 assert.equal(await evaluate('document.activeElement.id'),'origin');
 await evaluate('openTigerestSettings("mpv")');
 const active=await playerState();
 const priorResets=await evaluate('resets.length');
 await evaluate("document.querySelector('#tigerest-settings-overlay .tgs-section.active .tgs-reset').click()");
 assert.equal((await playerState()).confirm,true);
 assert.equal(await systemBack(),true,'first Back cancels only the confirmation');
 assert.deepEqual(await playerState(),active);
 assert.equal(await evaluate('resets.length'),priorResets,'Back never confirms a reset');
 assert.equal(await systemBack(),true,'second Back closes settings');
 assert.deepEqual(await playerState(),idle);
 await holdMount();
 await evaluate('window.pendingSettings=openTigerestSettings("mpv");void 0');
 assert.equal(await systemBack(),true,'Back can cancel a pending client settings entry');
 await evaluate('api.player.mpvDiagnostics=originalDiagnostics;void 0');
 await evaluate('openTigerestSettings("main")');
 await evaluate('resumeMount();pendingSettings');
 assert.deepEqual(await playerState(),{...idle,section:'main',overflow:'hidden'},'a late entry cannot replace the new overlay');
 await evaluate("document.querySelector('#tigerest-settings-overlay .tgs-nav-item[data-section=mpv]').click()");
 await holdMount();
 await resetOverlaySection();
 assert.equal(await systemBack(),true,'Back closes the window during a reset');
 await evaluate('resumeMount()');
 assert.deepEqual(await playerState(),idle,'a reset that ends late never reopens settings');
 await evaluate('openTigerestSettings("appearance")');
 await resetOverlaySection();
 assert.equal((await playerState()).section,'appearance');
 assert.equal(await systemBack(),true,'the window still owns Back after a reset');
 assert.deepEqual(await playerState(),idle);
 await evaluate('openTigerestSettings("mpv")');
 await evaluate("document.querySelector('#tigerest-settings-overlay .tgs-close').click()");
 assert.equal(await evaluate('underlyingBacks'),0,'Back did not navigate the underlying library');
 assert.equal(await systemBack(),false,'Back resumes normal routing once settings close');
 assert.equal(await evaluate('underlyingBacks'),1);
 await evaluate('window.TigerestHomeMotion=savedMotion;delete window.tigerestAndroidApi');
 console.log('Android Jellyfin settings: system Back, confirmation, stale entry, reset cancellation, remount and normal routing passed');
 await evaluate('jellyfinPlugin.home.destroy()');
 console.log('settings UI: native category routes without redundant parent, desktop/TV/phone native alignment, single pane, search/reset/persistence, drawer rerender, keyboard activation, phone layout, cached route resume, fallback cleanup and Jellyfin overlay accounts passed');
// Qt does not tick animation frames when launched with windowsHide, even while document.hidden is false.
},{visible:true}).catch(error=>{console.error(error);process.exitCode=1});
