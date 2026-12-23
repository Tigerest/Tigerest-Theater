const test=require('node:test'),assert=require('node:assert/strict'),fs=require('node:fs'),vm=require('node:vm');
// Runs offline.js against a stub Emby client and returns what reached the native download manager.
async function download(item,playbackInfo,href='http://emby.test/emby/Items/13/Download?api_key=token'){
 const downloads=[];
 class HTMLAnchorElement{dispatchEvent(){return false;}}
 const window={HTMLAnchorElement,URL,console,Promise,setTimeout,location:{href:'http://emby.test/web/index.html'},apiPromise:new Promise(()=>{}),document:{getElementById:()=>null}};
 window.window=window;
 window.ApiClient={getItem:async()=>item,getCurrentUserId:()=> 'user',serverAddress:()=> 'http://emby.test/',getPlaybackInfo:async()=>playbackInfo()};
 window.NativeShell={AppHost:{getDeviceProfile:()=>({})},downloadFile:async info=>{downloads.push(info);}};
 vm.runInNewContext(fs.readFileSync(__dirname+'/../native/offline.js','utf8'),window);
 HTMLAnchorElement.prototype.dispatchEvent.call({href},{type:'click'});
 for(let i=0;i<50&&!downloads.length;i++)await new Promise(r=>setTimeout(r,2));
 assert.equal(downloads.length,1,'the download reached the native manager');
 return downloads[0];
}
const strm={Id:'13',Name:'STRM Direct',MediaType:'Video',FileName:'STRM Direct (2021).strm',Container:'strm'};
test('a .strm link downloads as the media container that playback info reports',async()=>{
 const info=await download(strm,()=>({MediaSources:[{SupportsDirectPlay:true,Container:'mkv',DirectStreamUrl:'/videos/13/original.mkv?MediaSourceId=s13'}]}));
 assert.equal(info.fileName,'STRM Direct (2021).mkv');
 assert.equal(info.url,'http://emby.test/emby/videos/13/original.mkv?MediaSourceId=s13');
 assert.equal(info.title,'STRM Direct');
});
test('a .strm link never keeps the link extension when the stream is unknown',async()=>{
 const info=await download(strm,()=>{throw Error('offline server');});
 assert.equal(info.fileName,'STRM Direct (2021).media');
});
// Opens the offline library and presses 播放 on a finished download; returns the player calls.
async function openLibrary(entries,localPlayer){
 const calls=[],clicks=[],keys=[];
 const node=()=>({style:{},setAttribute(){},focus(){},querySelectorAll:()=>[],contains:()=>false,appendChild(child){return child;},replaceChildren(){},remove(){calls.push(['gone',this.id]);},
  addEventListener(type,handler){if(type==='click')clicks.push({node:this,handler});if(type==='keydown')keys.push(handler);}});
 const player={setVideoOnlyMode:value=>calls.push(['videoOnly',value]),load:(url,options,metadata)=>calls.push(['load',url,metadata.title]),
  stopped:{connect:()=>calls.push(['stop hook'])}};
 const api={player,system:{downloads:async()=>entries,downloadInfo:async()=>({localUrl:'file:///D:/v/1.mkv',title:'第1集'}),revealDownload:id=>calls.push(['reveal',id])}};
 const window={HTMLAnchorElement:class{dispatchEvent(){return false;}},URL,console,Promise,setTimeout:()=>{},api,apiPromise:Promise.resolve(api),
  document:{getElementById:()=>null,createElement:node,body:{appendChild(){},contains:()=>false}}};
 window.window=window;
 if(localPlayer)window.tigerestPlayLocalMedia=entries=>calls.push(['local',entries]);
 vm.runInNewContext(fs.readFileSync(__dirname+'/../native/offline.js','utf8'),window);
 await window.tigerestOpenOfflineLibrary();
 return {calls,clicks,keys};
}
async function playDownload(localPlayer){
 const {calls,clicks}=await openLibrary([{id:'d1',status:'completed',title:'第1集',fileName:'第1集.mkv'}],localPlayer);
 await clicks.find(click=>click.node.textContent==='播放').handler();
 return JSON.parse(JSON.stringify(calls.filter(call=>call[0]!=='gone')));
}
test('a finished download plays through the desktop local player',async()=>{
 assert.deepEqual(await playDownload(true),[['local',[{url:'file:///D:/v/1.mkv',title:'第1集'}]]]);
});
test('without the local player a finished download still loads directly',async()=>{
 assert.deepEqual(await playDownload(false),[['stop hook'],['videoOnly',true],['load','file:///D:/v/1.mkv','第1集']]);
});
test('ordinary media keeps its own file name',async()=>{
 const info=await download({Id:'13',Name:'Plain File',MediaType:'Video',FileName:'Plain File (2019).mkv',Container:'mkv'},
  ()=>({MediaSources:[{SupportsDirectPlay:true,Container:'mkv',DirectStreamUrl:'/videos/13/original.mkv'}]}));
 assert.equal(info.fileName,'Plain File (2019).mkv');
});
// Emby's media info downloads a subtitle track as Videos/<id>/<source>/Subtitles/<index>/Stream.<codec>.
const video={Id:'13',Name:'第1集',MediaType:'Video',FileName:'Show S01E01.mkv',Container:'mkv',
 MediaSources:[{Id:'s13',MediaStreams:[{Type:'Video',Index:0},{Type:'Subtitle',Index:3,Language:'chi',DisplayTitle:'中文 (SRT)'}]}]};
test('a subtitle track downloads as that subtitle, not as its video',async()=>{
 let asked=false;
 const info=await download(video,()=>{asked=true;return {MediaSources:[{SupportsDirectPlay:true,Container:'mkv',DirectStreamUrl:'/videos/13/original.mkv'}]};},
  'http://emby.test/emby/Videos/13/s13/Subtitles/3/Stream.srt?SetFilename=true&api_key=token');
 assert.equal(asked,false,'no playback info: the video is not what is downloaded');
 assert.equal(info.url,'http://emby.test/emby/Videos/13/s13/Subtitles/3/Stream.srt?SetFilename=true&api_key=token');
 assert.equal(info.fileName,'Show S01E01.chi.srt');
 assert.equal(info.title,'第1集 · 字幕 中文 (SRT)');
 // Jellyfin puts a start position before Stream.<codec>; a track without a language is named by its index.
 const other=await download({...video,MediaSources:[{Id:'s13',MediaStreams:[{Type:'Subtitle',Index:4}]}]},()=>{throw Error('not asked');},
  'http://emby.test/Videos/13/s13/Subtitles/4/0/Stream.ass');
 assert.equal(other.fileName,'Show S01E01.4.ass');
});
test('a finished subtitle offers its folder instead of playing',async()=>{
 const {calls,clicks}=await openLibrary([{id:'d2',status:'completed',title:'第1集 · 字幕',fileName:'Show S01E01.chi.srt'}],true);
 assert.deepEqual(clicks.map(click=>click.node.textContent).filter(text=>text!=='关闭'),['打开所在文件夹','删除']);
 clicks.find(click=>click.node.textContent==='打开所在文件夹').handler();
 assert.deepEqual(calls,[['reveal','d2']]);
});
test('Escape closes the page of offline media, and the page below hears no key',async()=>{
 const {calls,keys}=await openLibrary([],true),said=[];
 const press=key=>keys.forEach(handler=>handler({key,stopPropagation:()=>said.push('kept '+key),preventDefault:()=>said.push('taken '+key)}));
 press('ArrowDown');
 assert.deepEqual(calls,[]);
 press('Escape');
 assert.deepEqual(calls,[['gone','tigerestOfflineLibrary']]);
 assert.deepEqual(said,['kept ArrowDown','kept Escape','taken Escape']);
});
