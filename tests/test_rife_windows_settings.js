'use strict';
const assert=require('node:assert/strict');
const fs=require('node:fs');
const path=require('node:path');
const vm=require('node:vm');
const {test}=require('node:test');
class Signal {
    handlers=new Set();
    connect(fn){this.handlers.add(fn);}
    disconnect(fn){this.handlers.delete(fn);}
    emit(value){for(const fn of this.handlers)fn(value);}
}
class Element {
    constructor(tag,className,text){this.tag=tag;this.className=className||'';this.textContent=text||'';this.children=[];this.listeners=new Map();this.style={};this.dataset={};}
    appendChild(child){this.children.push(child);return child;}
    append(...children){children.forEach(child=>this.appendChild(child));}
    replaceChildren(...children){this.children=children;}
    addEventListener(name,fn){this.listeners.set(name,fn);}
    async emit(name){if(!this.disabled)return this.listeners.get(name)?.({target:this});}
    all(){return [this,...this.children.flatMap(child=>child.all())];}
}
const source=fs.readFileSync(path.join(__dirname,'../native/nativeshell.js'),'utf8');
const start=source.indexOf('function createRifeExtensionPanel(');
const end=source.indexOf('function createHomeLibraryControl(',start);
const settle=()=>new Promise(resolve=>setImmediate(resolve));
function panel(initial={},preferences={}){
    assert.ok(start>=0 && end>start,'isolate the two RIFE controls from the other settings');
    const calls=[],timers=new Map();let status={state:'notInstalled',busy:false,packages:[{id:'rife-nvidia',engine:'TensorRT',version:'1.0.0',downloadSize:2100000000,unpackedSize:2630000000,downloadAvailable:false}],downloadPackageId:'rife-nvidia',runtime:{activated:false},...initial};
    const settings={aiRifeModel:'rife-4.25',aiRifeTarget:60,...preferences};
    const signal=new Signal();
    const player={rifeExtensionStatus:async()=>status,rifeExtensionStatusChanged:signal,
        reinstallRifeExtension:async key=>{calls.push(['reinstall',key]);return true;},
        retryRifeCpp:async()=>{calls.push(['retry']);status.rifeCppStopped=false;return true;},
        downloadRifeExtension:async(...args)=>{calls.push(['download',...args]);return true;},
        importRifeExtension:async(...args)=>{calls.push(['import',...args]);return true;},
        cancelRifeExtensionOperation:(...args)=>calls.push(['cancel',...args]),
        removeRifeExtension:async(...args)=>{calls.push(['remove',...args]);return true;}};
    const context=vm.createContext({console,setInterval:fn=>{const id=timers.size+1;timers.set(id,fn);return id;},clearInterval:id=>timers.delete(id)});
    vm.runInContext(source.slice(start,end),context);
    const result=context.createRifeExtensionPanel({element:(...args)=>new Element(...args),player,settings,
        save:(key,value)=>{settings[key]=value;calls.push(['setting',key,value]);},notify:message=>calls.push(['notice',message])});
    const get=label=>result.node.all().find(node=>node.textContent===label);
    return {result,calls,settings,signal,timers,get,player,update(value){status={...status,...value};signal.emit(status);},context};
}
test('opening settings shows package sizes and never starts a download',async()=>{
    const p=panel();await settle();
    assert.deepEqual(p.calls,[]);
    const text=p.result.node.all().map(n=>n.textContent).join(' ');
    assert.match(text,/2\.10 GB/);assert.match(text,/2\.63 GB/);
    assert.equal(p.get('下载扩展').disabled,true);
    await p.get('导入离线包').emit('click');assert.deepEqual(p.calls,[['import']]);
    p.result.dispose();
});
test('download uses catalog ID and blocks repeated clicks during native work',async()=>{
    const p=panel({downloadPackageId:'fixed-id',packages:[{id:'fixed-id',engine:'TensorRT',version:'1.0.0',downloadSize:2e9,unpackedSize:3e9,downloadAvailable:true}]});await settle();
    await Promise.all([p.get('下载扩展').emit('click'),p.get('下载扩展').emit('click')]);
    assert.deepEqual(p.calls,[['download','fixed-id']]);
    p.update({state:'downloading',busy:true,doneBytes:1e9,totalBytes:2e9});
    assert.match(p.result.node.all().map(n=>n.textContent).join(' '),/50%/);
    assert.equal(p.get('导入离线包').disabled,true);
    await p.get('取消操作').emit('click');assert.deepEqual(p.calls.at(-1),['cancel']);
    p.result.dispose();
});
test('restart requirement and engine preparation are shown separately',async()=>{
    const p=panel({state:'restartRequired',restartRequired:true});await settle();
    assert.match(p.result.node.all().map(n=>n.textContent).join(' '),/重启/);
    p.update({state:'ready',restartRequired:false,runtime:{activated:true,enginePreparing:true}});
    assert.match(p.result.node.all().map(n=>n.textContent).join(' '),/准备完成后自动开始/);
    p.update({runtime:{enginePreparing:true,startupWaiting:false,playback:{status:'rife.cpp 运行失败，改用 TensorRT'}}});
    assert.match(visible(p),/改用 TensorRT/);assert.doesNotMatch(visible(p),/播放已暂停/);
    p.result.dispose();
});
test('only Chinese instructions reach the panel, including cancellation and unknown failures',async()=>{
    const p=panel();await settle();
    for(const [error,message] of [
        ['Cannot create private download directory',/无法创建下载目录/],
        ['Insufficient disk space for extension staging',/磁盘空间不足/],
        ['Extension download failed: Network unavailable',/下载失败/],
        ['<bad hash>',/核验失败/],
        ['Something new',/扩展操作失败/],
        ['Extension operation cancelled',/操作已取消/]
    ]){
        p.update({state:'error',error});assert.match(visible(p),message);assert.ok(!visible(p).includes(error));
    }
    p.update({state:'cancelled'});assert.equal(visible(p).match(/已取消/g).length,1);
    p.update({state:'ready',error:'',runtime:{activated:false,error:'Could not load DLL',playback:{status:'Load failed'}}});
    assert.doesNotMatch(visible(p),/Could not|Load failed/);
    await p.get('导入离线包').emit('click');assert.deepEqual(p.calls,[['import']]);p.result.dispose();
});
test('runtime diagnostics containing a Chinese path stay in the log',async()=>{
    const p=panel();await settle();const logs=[];
    p.context.console={warn:(message,error)=>logs.push(error)};
    const error='Cannot load D:/影院/runtime.dll';
    for(let i=0;i<2;i++)p.update({state:'ready',runtime:{error,playback:{status:error}}});
    assert.deepEqual(logs,[error]);
    assert.doesNotMatch(visible(p),/Cannot|runtime.dll/);
    p.result.dispose();
});
test('bridge failures are logged without raw messages in notifications or status',async()=>{
    const p=panel();await settle();const logs=[];
    p.context.console={warn:(message,error)=>logs.push(error.message)};
    p.player.importRifeExtension=async()=>{throw Error('Import failed')};
    p.player.rifeExtensionStatus=async()=>{throw Error('Status failed')};
    await p.get('导入离线包').emit('click');
    assert.deepEqual(logs,['Import failed','Status failed']);assert.doesNotMatch(visible(p)+JSON.stringify(p.calls),/failed/);
    assert.match(visible(p),/读取补帧状态失败/);p.result.dispose();
});
test('presets save actual model and integer target preferences',async()=>{
    const p=panel();await settle();const select=p.result.node.all().filter(n=>n.tag==='select')[1];
    for(const [preset,model,fps] of [['quality','rife-4.25-heavy',60],['high','rife-4.25-lite',240],['4k','rife-4.25-lite',120],['balanced','rife-4.25',60]]){
        select.value=preset;await select.emit('change');
        assert.equal(p.settings.aiRifeModel,model);assert.equal(p.settings.aiRifeTarget,fps);
        // A 4K film is interpolated only with its own switch: the 4K preset turns it on, no other one off.
        assert.equal(p.settings.aiRife4k,['4k','balanced'].includes(preset)?true:undefined);
    }
    p.settings.aiRifeTarget=0;p.result.refreshPreferences();assert.equal(select.value,'custom');p.result.dispose();
});
test('custom frame targets validate before saving and accept values beyond presets',async()=>{
    const p=panel(); await settle(); const saved=[], notices=[];
    const input=p.context.createRifeTargetControl({element:(...args)=>new Element(...args), value:60,
        save:value=>saved.push(value), notify:message=>notices.push(message)});
    for (const value of ['144','96','360','0']) { input.value=value; await input.emit('change'); }
    assert.deepEqual(saved,[144,96,360,0]);
    for (const value of ['', 'NaN', '119.88', '-1', '23', '361', 'Infinity']) {
        input.value=value; await input.emit('change'); assert.equal(Number(input.value),0);
    }
    assert.equal(saved.length,4); assert.equal(notices.length,7); p.result.dispose();
});
test('closing disconnects status signal and polling',async()=>{
    const p=panel();await settle();assert.equal(p.signal.handlers.size,1);assert.equal(p.timers.size,1);
    p.result.dispose();assert.equal(p.signal.handlers.size,0);assert.equal(p.timers.size,0);
});
test('successful removal clears the removal control',async()=>{
    const p=panel({state:'ready',installedVersion:trt.versionKey,installedPackages:[trt]});await settle();
    assert.equal(p.get('移除扩展').disabled,false);
    p.update({state:'restartRequired',restartRequired:true,installedVersion:'',installedPackages:[],removalPending:false});
    assert.equal(p.get('移除扩展'),undefined);p.result.dispose();
});
const nvidia={id:'rife-nvidia-r79',version:'1.0.0',engine:'TensorRT',downloadSize:2.1e9,unpackedSize:2.6e9,downloadAvailable:true};
const rifeCpp={id:'rife-cpp',version:'0.2.1',engine:'rife.cpp',downloadSize:12623350,unpackedSize:18270000,downloadAvailable:true};
const trt={...nvidia,versionKey:'rife-nvidia-r79-1.0.0-0123456789abcdef'};
const cpp={...rifeCpp,versionKey:'rife-cpp-0.2.1-fe205fdcece8cb4a'};
const visible=p=>p.result.node.children.filter(node=>node.style.display!=='none').flatMap(node=>node.all()).map(node=>node.textContent).join(' ');
const engine=p=>p.result.node.all().find(n=>n.tag==='select');
const both={packages:[rifeCpp,nvidia],nvidia:true,downloadPackageId:rifeCpp.id};
test('Windows persists a dedicated engine setting, defaulting to rife.cpp',()=>{
    const video=require('../resources/settings/settings_description.json').find(section=>section.section==='video');
    const setting=video.values.find(item=>item.value==='aiRifeEngine');
    assert.equal(setting.default,'rife.cpp');assert.equal(setting.platforms,'windows');
});
test('without an NVIDIA driver only rife.cpp is offered',async()=>{
    const p=panel({...both,nvidia:false,downloadPackageId:rifeCpp.id});await settle();
    assert.equal(engine(p).value,'rife.cpp');assert.match(visible(p),/12\.6 MB/);
    assert.doesNotMatch(visible(p),/快速方案|TensorRT|Vulkan 通用包|2\.10 GB/);
    await p.get('下载扩展').emit('click');assert.deepEqual(p.calls,[['download','rife-cpp']]);p.result.dispose();
});
test('NVIDIA downloads only rife.cpp and offers nothing else after success',async()=>{
    const p=panel(both);await settle();
    assert.deepEqual(engine(p).children.map(n=>n.textContent),['rife.cpp（推荐，速度更快）','TensorRT（NVIDIA，备用）']);
    assert.equal(engine(p).value,'rife.cpp');assert.deepEqual(p.calls,[]);
    assert.match(visible(p),/12\.6 MB/);assert.doesNotMatch(visible(p),/2\.10 GB|随后下载|作为备用/);
    await p.get('下载扩展').emit('click');
    p.update({state:'ready',installedPackages:[cpp],downloadPackageId:''});
    assert.equal(p.get('下载扩展').disabled,true);
    assert.doesNotMatch(visible(p),/2\.10 GB|作为备用/);
    assert.deepEqual(p.calls,[['download','rife-cpp']]);p.result.dispose();
});
test('TensorRT remains available while the preferred package is missing',async()=>{
    const p=panel({...both,state:'ready',installedVersion:trt.versionKey,installedPackages:[trt],downloadPackageId:rifeCpp.id});await settle();
    assert.equal(engine(p).value,'rife.cpp');assert.match(visible(p),/继续使用 TensorRT/);
    await p.get('下载扩展').emit('click');assert.deepEqual(p.calls,[['download','rife-cpp']]);p.result.dispose();
});
test('failure offers the sized fallback only on click',async()=>{
    const p=panel({...both,state:'ready',installedVersion:cpp.versionKey,installedPackages:[cpp],downloadPackageId:nvidia.id,runtime:{playback:{status:'rife.cpp 画面校验失败，按原帧率播放'}}});await settle();
    assert.equal(engine(p).value,'rife.cpp');assert.match(visible(p),/TensorRT.*2\.10 GB/);
    assert.match(visible(p),/画面校验失败/);assert.match(visible(p),/rife.cpp 无法使用时，可以下载 TensorRT 作为备用/);
    assert.deepEqual(p.calls,[]);
    await p.get('下载扩展').emit('click');assert.deepEqual(p.calls,[['download',nvidia.id]]);p.result.dispose();
});
test('choosing TensorRT offers its download without starting it',async()=>{
    const p=panel(both);await settle();
    engine(p).value='TensorRT';await engine(p).emit('change');
    p.update({downloadPackageId:nvidia.id});
    assert.match(visible(p),/2\.10 GB/);assert.doesNotMatch(visible(p),/12\.6 MB/);
    assert.deepEqual(p.calls,[['setting','aiRifeEngine','TensorRT']]);
    await p.get('下载扩展').emit('click');assert.deepEqual(p.calls.at(-1),['download',nvidia.id]);p.result.dispose();
});
test('the explicit choice survives reopening and is independent of installation order',async()=>{
    const ready={...both,state:'ready',installedVersion:cpp.versionKey,installedPackages:[cpp,trt],downloadPackageId:''};
    const p=panel(ready);await settle();
    assert.equal(engine(p).value,'rife.cpp');assert.equal(p.get('下载扩展').disabled,true);
    engine(p).value='TensorRT';await engine(p).emit('change');
    assert.deepEqual(p.calls,[['setting','aiRifeEngine','TensorRT']]);p.result.dispose();
    const q=panel({...ready,rifeCppStopped:true},p.settings);await settle();
    assert.equal(q.get('重试').hidden,true);
    assert.equal(engine(q).value,'TensorRT');assert.match(visible(q),/快速方案/);
    engine(q).value='rife.cpp';await engine(q).emit('change');
    assert.deepEqual(q.calls,[['setting','aiRifeEngine','rife.cpp']]);q.result.dispose();
});
test('playback reason stays visible through package operations and loss of the runtime',async()=>{
    const p=panel({...both,runtime:{activated:false,playback:{status:'补帧引擎出错，已恢复原帧。'}}});await settle();
    p.update({state:'restartRequired',restartRequired:true});assert.match(visible(p),/补帧引擎出错/);
    p.update({rifeCppError:'invalid'});assert.match(visible(p),/rife\.cpp.*移除.*重新安装/);p.result.dispose();
});
test('a stopped engine explains the two failures and can be retried without changing preferences',async()=>{
    const p=panel({...both,state:'ready',installedPackages:[cpp,trt],downloadPackageId:'',rifeCppStopped:true});await settle();
    assert.match(visible(p),/rife\.cpp 连续两次.*已停用/);
    assert.equal(p.get('重试').hidden,false);
    p.update({busy:true});assert.equal(p.get('重试').disabled,true);
    p.update({busy:false});await p.get('重试').emit('click');
    assert.deepEqual(p.calls,[['retry']]);assert.equal(p.get('重试').hidden,true);
    assert.doesNotMatch(visible(p),/已停用/);p.result.dispose();
});
test('damaged packages show Chinese instructions without native verification errors',async()=>{
    for(const key of ['rifeCppError','tensorRtError']){
        const error='Unexpected file size: C:/plugin.dll';
        const p=panel({...both,state:'error',[key]:error,error,runtime:{activated:false,error}});await settle();
        assert.match(visible(p),/核验失败，请移除后重新安装/);assert.doesNotMatch(visible(p),/Unexpected|plugin.dll/);
        p.update({error:'下载失败'});assert.match(visible(p),/下载失败/);
        p.update({state:'ready',error:''});assert.doesNotMatch(visible(p),/Unexpected|plugin.dll/);
        p.result.dispose();
    }
});
test('a damaged plugin cannot be retried and only a repairable version offers reinstallation',async()=>{
    const p=panel({...both,state:'error',rifeCppError:'Bad hash',rifeCppStopped:true,downloadPackageId:'',
        installedPackages:[cpp,trt]});await settle();
    assert.equal(p.get('重试').hidden,true);assert.doesNotMatch(visible(p),/连续两次/);
    assert.equal(p.get('移除并重新下载'),undefined);
    p.update({installedPackages:[{...cpp,canReinstall:true},trt],busy:true});
    assert.equal(p.get('移除并重新下载').disabled,true);
    p.update({busy:false});await p.get('移除并重新下载').emit('click');
    assert.deepEqual(p.calls,[['reinstall',cpp.versionKey]]);
    p.update({installedPackages:[cpp,trt]});assert.equal(p.get('移除并重新下载'),undefined);
    await p.get('移除扩展').emit('click');assert.deepEqual(p.calls.at(-1),['remove',cpp.versionKey]);p.result.dispose();
});
test('after switching engines the previous package shows its size and can be removed by key',async()=>{
    const p=panel({...both,downloadPackageId:'',state:'ready',installedVersion:cpp.versionKey,installedPackages:[cpp,trt]});await settle();
    assert.match(visible(p),/TensorRT 1\.0\.0 · 2\.60 GB/);
    assert.match(visible(p),/移除.*备用/);
    const buttons=()=>p.result.node.all().filter(n=>n.textContent==='移除扩展');
    assert.equal(buttons().length,2);
    p.update({busy:true});assert.ok(buttons().every(button=>button.disabled));
    p.update({busy:false});await buttons()[1].emit('click');
    assert.deepEqual(p.calls,[['remove',trt.versionKey]]);
    p.update({installedPackages:[cpp]});assert.equal(buttons().length,1);
    assert.doesNotMatch(visible(p),/2\.60 GB/);p.result.dispose();
});
test('an older installed version offers both update and removal',async()=>{
    const p=panel({downloadPackageId:rifeCpp.id,packages:[nvidia,{...rifeCpp,version:'0.2.3'}],nvidia:true,state:'ready',installedVersion:cpp.versionKey,
        installedPackages:[{...cpp,updateAvailable:true}]});await settle();
    assert.match(visible(p),/扩展有新版本，请重新下载/);assert.match(visible(p),/已安装：rife\.cpp 0\.2\.1/);
    assert.match(visible(p),/可下载：rife\.cpp 0\.2\.3/);
    p.update({state:'updateRequired'});
    assert.match(visible(p),/已安装的版本与客户端不兼容/);
    assert.doesNotMatch(visible(p),/已选用/);
    await p.get('下载扩展').emit('click');await p.get('移除扩展').emit('click');
    assert.deepEqual(p.calls,[['download','rife-cpp'],['remove',cpp.versionKey]]);p.result.dispose();
});
test('Mac player does not receive Windows extension controls',()=>{
    const p=panel();const value=p.context.createRifeExtensionPanel({element:()=>{throw Error('unexpected UI');},player:{}});
    assert.equal(value,null);p.result.dispose();
});

const migrationText='补帧已改用 rife.cpp，速度更快；无法使用时会自动换回 TensorRT，也可以在设置中更改。';
function migration(initial){
    const calls=[],events={};
    const document={hidden:false,addEventListener:(k,f)=>events[k]=f,removeEventListener:k=>delete events[k],
        getElementById:()=>({remove:()=>calls.push('removed')})};
    const player={rifeExtensionStatusChanged:new Signal(),playing:new Signal(),paused:new Signal(),buffering:new Signal(),stopped:new Signal(),
        rifeExtensionStatus:async()=>initial,acknowledgeRifeCppMigration:()=>calls.push('ack')};
    const window={TigerestLocalPlayer:{notify:text=>calls.push(text)}};
    const code=source.slice(source.indexOf('function watchRifeMigration('),start);
    vm.runInNewContext(code+'\nwatchRifeMigration(player);',{window,document,player,console,setTimeout:()=>{}});
    return {calls,player,document,events};
}
test('a delayed migration announces the switch once and dismisses the notice as playback begins',async()=>{
    const p=migration({rifeCppMigrationPending:false});await settle();
    assert.deepEqual(p.calls,[]);
    p.player.rifeExtensionStatusChanged.emit({rifeCppMigrationPending:true,inPlayback:false});
    p.player.rifeExtensionStatusChanged.emit({rifeCppMigrationPending:true,inPlayback:false});
    assert.deepEqual(p.calls,[migrationText,'ack']);
    p.player.buffering.emit();assert.deepEqual(p.calls,[migrationText,'ack','removed']);
});
test('an already loaded film delays migration until stopped and visible',async()=>{
    const status={rifeCppMigrationPending:true,inPlayback:true};
    const p=migration(status);await settle();assert.deepEqual(p.calls,[]);
    p.document.hidden=true;status.inPlayback=false;p.player.stopped.emit();await settle();assert.deepEqual(p.calls,[]);
    p.document.hidden=false;p.events.visibilitychange();await settle();
    assert.deepEqual(p.calls,[migrationText,'ack']);
});
test('playback overtaking a pending startup read defers the notice',async()=>{
    const p=migration({rifeCppMigrationPending:true,inPlayback:false});p.player.paused.emit();
    await settle();assert.deepEqual(p.calls,[]);
    p.player.stopped.emit();await settle();assert.deepEqual(p.calls,[migrationText,'ack']);
});
test('startup download explains the background transfer and keeps the current film',async()=>{
    const p=panel({...both,state:'downloading',busy:true,downloadingPackageId:rifeCpp.id,installedPackages:[trt]},{aiRife:true});await settle();
    assert.match(visible(p),/后台下载/);assert.match(visible(p),/继续使用 TensorRT/);assert.match(visible(p),/下次播放/);
    assert.doesNotMatch(p.get('下载扩展').title,/仅在点击/);p.result.dispose();
});
test('the video callout explains the background download when no runtime is available',()=>{
    const code=source.slice(source.indexOf('const updateRifeStatus ='),source.indexOf('const show = section =>',source.indexOf('const updateRifeStatus =')));
    const status='补帧引擎正在下载，本片按原帧率播放。安装完成后从下一部影片起使用。';
    const rifeCallout={};
    vm.runInNewContext(code+'\nupdateRifeStatus();',{rifeCallout,mpvDiagnostics:{rife:{runtimeAvailable:false,reason:'runtime-downloading',status}},
        jmpInfo:{settings:{video:{aiRife:true}}},window:{api:{player:{rifeExtensionStatus(){}}}}});
    assert.equal(rifeCallout.textContent,status);
});
