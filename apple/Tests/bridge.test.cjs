const test=require('node:test'), assert=require('node:assert/strict'), vm=require('node:vm'), fs=require('node:fs');
function fixture(){let sent=[],timers=[];const window={};vm.runInNewContext(fs.readFileSync('apple/Resources/ipadBridge.js','utf8'),{window,console,setTimeout:fn=>(timers.push(fn),timers.length),clearTimeout(){}});return {sent,timers,make:()=>window.createIPadBridge({postMessage:value=>sent.push(JSON.parse(value))},{})};}
test('promise and legacy callback use the same native result',async()=>{const f=fixture(),b=f.make();let callback;const p=b.api.player.getPosition(v=>callback=v);assert.equal(f.sent[0].method,'getPosition');b.receive({id:f.sent[0].id,result:3200});assert.equal(await p,3200);assert.equal(callback,3200);assert.equal(b.api.system.isIPad,true);assert.equal(b.api.system.isAndroid,false);assert.equal(typeof b.api.system.startDownload,'function');});
test('signal ordering, disconnect and shutdown are deterministic',async()=>{const f=fixture(),b=f.make(),seen=[];const listener=v=>seen.push(v);b.api.player.positionUpdate.connect(listener);[1,2].forEach(v=>b.receive({component:'player',signal:'positionUpdate',args:[v]}));b.api.player.positionUpdate.disconnect(listener);b.receive({component:'player',signal:'positionUpdate',args:[3]});assert.deepEqual(seen,[1,2]);const p=b.api.player.pause();b.close();await assert.rejects(p,/关闭/);b.receive({id:f.sent[0].id,result:true});await assert.rejects(b.api.player.play(),/关闭/);});
test('timeout rejects and ignores late replies',async()=>{const f=fixture(),b=f.make(),p=b.api.system.hello();f.timers[0]();await assert.rejects(p,/超时/);b.receive({id:f.sent[0].id,result:true});});
test('native errors reject promise and settle compatibility callback',async()=>{const f=fixture(),b=f.make();let callback;const p=b.api.player.play(v=>callback=v);b.receive({id:f.sent[0].id,error:'failed'});await assert.rejects(p,/failed/);assert.equal(callback,false);});
test('native player volume changes reach the shared player',()=>{const b=fixture().make(),seen=[];b.api.player.volumeChanged.connect(value=>seen.push(value));b.receive({component:'player',signal:'volumeChanged',args:[37]});assert.deepEqual(seen,[37]);});

test('intro markers follow the load and local input reaches the page', async () => {
 const f=fixture(), bridge=f.make(), seen=[];
 bridge.api.input.hostInput.connect(keys=>seen.push(...keys));
 const marker={start:3,end:80,auto:true};
 const loading=bridge.api.player.load('https://fixture.invalid/movie',{}), setting=bridge.api.player.setIntroSkip(marker);
 assert.deepEqual(f.sent.map(request=>request.method),['load','setIntroSkip']);
 assert.deepEqual(f.sent[1].args,[marker]);
 bridge.receive({component:'input',signal:'hostInput',args:[['unknown']]});
 assert.deepEqual(seen,['unknown']);
 for(const request of f.sent)bridge.receive({id:request.id,result:true});
 assert.deepEqual(await Promise.all([loading,setting]),[true,true]);
});

test('Qt receives bounded messages from this document and detaches on close', () => {
 const packets=[], window={
  crypto:require('node:crypto').webcrypto,
  webkit:{messageHandlers:{tigerestPages:{postMessage:packet=>packets.push(packet)}}}
 };
 window.top=window;
 const context=vm.createContext({window,console,setTimeout,clearTimeout});
 for(const path of ['native/mobilePages.js','apple/Resources/ipadBridge.js'])vm.runInContext(fs.readFileSync(path,'utf8'),context);
 assert.equal(window.createIPadBridge({},{}).api.nativePages,undefined);
 const bridge=window.createIPadBridge({},{capabilities:{nativePages:true}}), native=bridge.api.nativePages;
 let attached;
 native.attach({protocol:1,kind:'emby'},answer=>{attached=answer;});
 const {documentID,json}=packets.shift(), [kind,id]=JSON.parse(json);
 assert.equal(kind,'attach');
 assert.ok(documentID.length<=64);
 const accepted=JSON.stringify(['attached',id,{accepted:true,epoch:7}]);
 window.__tigerestPagesReceive('stale',accepted);
 assert.equal(attached,undefined);
 window.__tigerestPagesReceive(documentID,accepted);
 assert.equal(attached.epoch,7);
 const large=JSON.stringify({name:'海报🎬'.repeat(35000)});
 native.publish(7,'wall.works',large);
 assert.ok(packets.length>=3);
 assert.ok(packets.every(packet=>packet.documentID===documentID&&packet.json.length<=60*1024));
 const assembled=packets.map(packet=>Buffer.from(packet.json.slice(1)).toString()).join('');
 assert.deepEqual(JSON.parse(assembled),['publish',7,'wall.works',large]);
 const events=[];
 native.covering.connect((...args)=>events.push(args));
 const show=JSON.stringify(['covering',7,true,'home']);
 window.__tigerestPagesReceive(documentID,show);
 window.__tigerestPagesReceive('foreign',show);
 bridge.close();
 const count=packets.length;
 native.publish(7,'session','{}');
 window.__tigerestPagesReceive(documentID,show);
 assert.deepEqual(events,[[7,true,'home']]);
 assert.equal(packets.length,count);
});

test('watch notifications and app lifecycle cross the iPad bridge',async()=>{const f=fixture(),b=f.make(),seen=[];b.api.player.backgrounded.connect(()=>seen.push('background'));b.api.player.foregrounded.connect(()=>seen.push('foreground'));b.api.player.pictureInPictureChanged.connect(on=>seen.push(on));const request=b.api.player.showMessage('朋友 暂停了');assert.equal(f.sent[0].method,'showMessage');assert.deepEqual(f.sent[0].args,['朋友 暂停了']);b.receive({id:f.sent[0].id,result:true});await request;for(const signal of ['backgrounded','foregrounded'])b.receive({component:'player',signal,args:[]});b.receive({component:'player',signal:'pictureInPictureChanged',args:[true]});assert.deepEqual(seen,['background','foreground',true]);});

// The installed bridge on a page whose window keeps listeners as a browser does:
// an event reaching window removes a once listener before it runs.
function installedPage(){
 const sent=[],listeners=[];
 const window={document:{},__tigerestBootstrap:{},webkit:{messageHandlers:{tigerestNative:{postMessage:value=>sent.push(JSON.parse(value))}}},
  addEventListener(type,fn,options){listeners.push({type,fn,once:!!options?.once});},
  removeEventListener(type,fn){const i=listeners.findIndex(l=>l.type===type&&l.fn===fn);if(i>=0)listeners.splice(i,1);}};
 vm.runInNewContext(fs.readFileSync('apple/Resources/ipadBridge.js','utf8'),{window,console,setTimeout,clearTimeout});
 const deliver=event=>{for(const l of listeners.filter(l=>l.type===event.type)){if(l.once)window.removeEventListener(l.type,l.fn);l.fn(event);}};
 return {window,api:window.tigerestIPadApi,sent,deliver,reply:message=>window.__tigerestReceive(message),pagehideListeners:()=>listeners.filter(l=>l.type==='pagehide').length};
}
test('a Jellyfin view change keeps the bridge, and leaving the page still closes it',async()=>{
 const {window,api,sent,deliver,reply,pagehideListeners}=installedPage();
 // Jellyfin's web client dispatches its own bubbling pagehide CustomEvent from a view element.
 deliver({type:'pagehide',isTrusted:false,target:{tagName:'DIV'},bubbles:true,detail:{}});
 const hello=api.system.hello();assert.equal(sent.at(-1)?.method,'hello');
 reply({id:sent.at(-1).id,result:true});assert.equal(await hello,true);
 const seen=[];api.player.positionUpdate.connect(value=>seen.push(value));
 const pending=api.settings.setValue('main','fullscreen',true);
 deliver({type:'pagehide',isTrusted:true,target:window.document,persisted:false});
 await assert.rejects(pending,/页面已关闭/);
 reply({component:'player',signal:'positionUpdate',args:[1]});assert.deepEqual(seen,[]);
 await assert.rejects(api.system.hello(),/页面已关闭/);
 assert.equal(pagehideListeners(),0,'the page lifecycle listener is released');
});
