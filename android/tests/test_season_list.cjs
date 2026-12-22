// Started from a show's page, Emby queues the next episode and those after it. The player's own
// episode list has the earlier ones of the season too, and previous reaches them.
const assert=require('node:assert/strict');const {run,delay}=require('./cdp.cjs');
require('./media_fixture.cjs')(async({c,url,wait,tap,shot})=>{
 if(/^emulator-/.test(process.env.ANDROID_SERIAL||''))await c.evaluate(`api.settings.setValue('video','hardwareDecoding','disabled')`);
 await c.evaluate(`(()=>{
  const callbacks=new Map(),episode=n=>({Id:'e'+n,Name:'第'+'一二三四'[n-1]+'集标题',IndexNumber:n,ParentIndexNumber:1,Type:'Episode',SeriesId:'show',SeasonId:'season',ServerId:'server'});
  window.Events={on:(_,name,fn)=>callbacks.set(name,fn),off(){},trigger(){}};
  let queue=[],index=0,turn=0;const player={id:'fixture'};window.asked=[];
  const begin=async()=>{await api.player.stop();await api.player.load('${url}/media.mp4',{autoplay:true},{type:'video',metadata:queue[index]});callbacks.get('playbackstart')?.({},player);};
  const manager=window.manager={_currentPlayer:player,_playQueueManager:{getPlaylist:()=>queue,getCurrentPlaylistIndex:()=>index},
   getCurrentPlaylistItemId:()=>queue[index]?.PlaylistItemId,getPlayerState:()=>({NowPlayingItem:{MediaType:'Video'}}),isPlayingAudio:()=>false,currentTime:()=>60000,duration:()=>900000000,
   setCurrentPlaylistItem(id){asked.push('queue '+queue.find(i=>i.PlaylistItemId===id)?.Id);index=queue.findIndex(i=>i.PlaylistItemId===id);return begin();},
   play(options){const from=options.ids?.[0]==='show'?3:Number(options.ids[0].slice(1));asked.push('play '+options.ids[0]);turn++;
    // From one episode Emby queues the whole show and starts there; from the show, what is next and after.
    queue=(options.ids[0]==='show'?[3,4]:[1,2,3,4]).map(n=>({...episode(n),PlaylistItemId:'queue'+turn+'-'+n}));index=queue.findIndex(i=>i.IndexNumber===from);return begin();}};
  const client={getCurrentUserId:()=>'user',getEpisodes:async()=>({Items:[1,2,3,4].map(episode)})};
  window.plugin=new window._inputPlugin({inputManager:{handleCommand(){}},playbackManager:manager,connectionManager:{getApiClient:()=>client}});
 })()`);
 await wait('apiPromise.then(()=>true)');await delay(300);
 const info=()=>c.evaluate('api.system.debugInformation()');
 const show=async()=>{const d=await info();if(!d.controlsVisible){run('shell','input','tap',String(d.width/2|0),String(d.height/2|0));await wait('api.system.debugInformation().then(d=>d.controlsVisible)');}};
 const press=async label=>{await show();const b=(await info()).controls.buttons.find(x=>x.label===label);assert.ok(b,'the player has '+label);run('shell','input','tap',String((b.left+b.right)/2|0),String((b.top+b.bottom)/2|0));await delay(500);};
 const rows=()=>{run('shell','uiautomator','dump','/sdcard/tigerest-ui.xml');return (run('shell','cat','/sdcard/tigerest-ui.xml').match(/text="[^"]*第[一二三四]集标题[^"]*"/g)||[]).map(t=>t.slice(6,-1));};
 await c.evaluate(`manager.play({ids:['show']});true`);
 await wait('api.system.debugInformation().then(d=>d.videoVisible&&!d.controls.loading)','the third episode plays');
 await wait('api.player.getCurrentWebPlaylistItemId().then(id=>id==="queue1-3")');await delay(1000);
 await press('选集');const listed=rows();shot('season-list');
 assert.deepEqual(listed.map(t=>/第(.)集标题/.exec(t)[1]),['一','二','三','四'],'the earlier episodes lead the list: '+listed.join(' / '));
 await tap(listed[0]);await wait('asked.includes("play e1")','an earlier episode starts');
 await wait('api.player.getCurrentWebPlaylistItemId().then(id=>id==="queue2-1")','and becomes the one on');
 await wait('api.system.debugInformation().then(d=>d.videoVisible&&!d.controls.loading)');
 await c.evaluate(`asked.length=0;manager.play({ids:['show']});true`);await wait('api.player.getCurrentWebPlaylistItemId().then(id=>id==="queue3-3")');
 await wait('api.system.debugInformation().then(d=>d.videoVisible&&!d.controls.loading)');await delay(1000);
 await press('上一集');await wait('asked.includes("play e2")','previous reaches the episode before the queue');
 await wait('api.player.getCurrentWebPlaylistItemId().then(id=>id==="queue4-2")');
 await c.evaluate('api.player.stop().then(()=>api.player.setWebPlaylist([],""))');
 console.log(JSON.stringify({passed:true,listed,earlierEpisode:true,previousBeforeQueue:true}));
}).catch(e=>{console.error(e);process.exitCode=1;});
