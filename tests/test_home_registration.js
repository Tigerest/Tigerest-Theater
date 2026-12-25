const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
function modules(){
 const registrations=new Map(),calls=[];
 const context={console,AbortController,Date,setTimeout:()=>1,clearTimeout(){},setInterval:()=>1,clearInterval(){},location:{origin:'http://other.invalid'},jmpInfo:{version:'test'},NativeShell:{AppHost:{}},
  TigerestHomeGallery:class {constructor(view,options){calls.push(['mount',view,options]);}start(options){calls.push(['start',options]);return Promise.resolve();}stop(){calls.push(['stop']);}destroy(){calls.push(['destroy']);}scrollToBeginning(){calls.push(['scroll']);}}};
 context.window=context;context.globalThis=context;
 vm.runInNewContext(fs.readFileSync(__dirname+'/../native/embycompat.js','utf8'),context);
 context.define=(id,deps,factory)=>registrations.set(id,{deps,factory});
 return {registrations,calls,context};
}
test('original home controller is replaced while the original favorites controller is retained',()=>{
 const {registrations}=modules();assert.ok(registrations.has('home/hometab.js'),'take over the original home module');
 assert.ok(!registrations.has('home/favorites.js'),'favorites remains managed by Emby');
});

test('favorites selects the original HomeView tab instead of relying on its malformed URL helper',()=>{
 const {registrations,calls}=modules(),module=registrations.get('home/hometab.js');
 assert.ok(module.deps.includes('modules/maintabsmanager.js'),'use the active original home tabs');
 function Base(view){this.view=view;}Base.prototype.onTemplateLoaded=function(){};
 const selected=[],tabs={selectedTabIndex:index=>selected.push(index)},router={showFavorites(){throw Error('legacy helper loses the tab parameter');}};
 const Controller=module.factory({default:Base},{default:{currentApiClient:()=>null}},{default:router},{default:tabs}).default;
 new Controller({classList:{remove(){}},removeAttribute(){}},{},{}).onTemplateLoaded();
 calls[0][2].openFavorites();assert.deepEqual(selected,[1]);
});
test('returning to an older home targets its gallery, even when the newer home is destroyed',async()=>{
 const {registrations,context}=modules();
 context.TigerestHomeMotion={setGallery(value){this.gallery=value;}};
 function Base(view){this.view=view;}
 Base.prototype.onTemplateLoaded=Base.prototype.onResume=Base.prototype.destroy=function(){};
 const Controller=registrations.get('home/hometab.js').factory({default:Base},{default:{}},{default:{}}).default;
 const first=new Controller({}),second=new Controller({});
 first.onTemplateLoaded();second.onTemplateLoaded();
 await second.onResume({});
 assert.equal(context.TigerestHomeMotion.gallery,second.gallery);
 first.gallery.start=()=>assert.equal(context.TigerestHomeMotion.gallery,first.gallery);
 await first.onResume({});
 second.destroy();
 assert.equal(context.TigerestHomeMotion.gallery,first.gallery);
 first.destroy();
 assert.equal(context.TigerestHomeMotion.gallery,null);
});
test('home entry, cached resume and a new login never request native fullscreen',async()=>{
 for(const android of [false,true]) {
  const {registrations,context}=modules(),fullscreen=[];
  context.api={system:{isAndroid:android},window:{setFullScreen:async value=>fullscreen.push(value)}};
  if(android)context.tigerestAndroidApi=context.api;
  let user='first';const api={serverId:()=> 'server',serverAddress:()=> 'https://server.example',getCurrentUserId:()=>user};
  context.TigerestHomeGallery=class {
   constructor(view,options){this.options=options;}
   async start(){await this.options.enterFullscreen?.(api);}
   stop(){}destroy(){}
  };
  function Base(view){this.view=view;}Base.prototype.onTemplateLoaded=function(){};Base.prototype.onResume=function(){};Base.prototype.onPause=function(){};
  const Controller=registrations.get('home/hometab.js').factory({default:Base},{default:{currentApiClient:()=>api}},{default:{}}).default;
  const controller=new Controller({classList:{remove(){}},removeAttribute(){}},{},{});controller.onTemplateLoaded();
  await controller.onResume({});controller.onPause();await controller.onResume({});
  user='second';context.TigerestHomeReset?.();await controller.onResume({});
  assert.deepEqual(fullscreen,[],'browsing never overrides the startup decision or a manual window change');
 }
});

test('home supports an already loaded Emby section template and owns its pause/destroy lifecycle',async()=>{
 const {registrations,calls}=modules();const module=registrations.get('home/hometab.js');assert.ok(module,'home registration exists');
 function Base(view){this.view=view;this.scroller={legacy:true};}Base.prototype.onTemplateLoaded=function(){if(this.view.classList.contains('scrollFrameY'))this.scroller=this.view;};Base.prototype.onResume=function(){};Base.prototype.onPause=function(){};Base.prototype.destroy=function(){};
 const api={serverId:()=> 'own-server'},router={showItem(){}},manager={currentApiClient:()=>api};
 const Controller=module.factory({default:Base},{default:manager},{default:router}).default;
 const classes=new Set(['tabContent','scrollFrameY']);const view={classList:{contains:cls=>classes.has(cls),remove:cls=>classes.delete(cls)},removeAttribute(){}},controller=new Controller(view,{},{});controller.onTemplateLoaded();
 assert.equal(controller.scroller,null,'discard detached legacy section scroller');
 await controller.onResume({});controller.scrollToBeginning();controller.onPause();await controller.onResume({});controller.destroy();
 assert.deepEqual(calls.map(call=>call[0]),['mount','start','scroll','stop','start','destroy']);
 assert.equal(calls[0][2].apiProvider(),api);assert.equal(calls[0][2].router,router);
});
