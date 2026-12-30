(function(global){
 'use strict';
 global.createIPadBridge=function(transport,bootstrap){
  let sequence=0,closed=false;const pending=new Map(),signals=new Map();
  function signal(component,name){
   const key=component+'.'+name;if(!signals.has(key))signals.set(key,new Set());
   return {connect(fn){signals.get(key).add(fn);},disconnect(fn){signals.get(key).delete(fn);}};
  }
  function method(component,name){return function(...args){
   const callback=typeof args.at(-1)==='function'?args.pop():null;
   if(closed)return Promise.reject(new Error('页面已关闭'));
   const id=++sequence;
   const promise=new Promise((resolve,reject)=>{
    const timeout=setTimeout(()=>{pending.delete(id);reject(new Error('客户端请求超时'));},30000);
    pending.set(id,{resolve,reject,timeout});
    try{transport.postMessage(JSON.stringify({id,component,method:name,args}));}catch(e){clearTimeout(timeout);pending.delete(id);reject(e);}
   });
   if(callback)promise.then(callback,()=>callback(false));
   return promise;
  };}
  const operations={
   player:'showMessage expectPlayback load setIntroSkip queueMedia clearQueue seekTo stop streamSwitch pause play setVolume volume setMuted muted getAudioDeviceList setAudioDevice setAudioStream setSubtitleStream trackChosen getSubtitleStreams setAudioDelay setSubtitleDelay setVideoOnlyMode setVideoRectangle setPlaybackRate getPosition getDuration mpvDiagnostics getWebPlaylist getCurrentWebPlaylistItemId setWebPlaylist notifyShuffleChange notifyRepeatChange notifyFullscreenChange notifyRateChange notifyQueueChange notifyPlaybackStop notifyDurationChange notifyPlaybackState notifyPosition notifySeek notifyMetadata notifyVolumeChange notifyStreamingBitrateResult',
   settings:'setValue resetToDefault value',
   system:'communityRequest communitySourceAvatar communityCancel communityCredential communitySetEmbySession exit restart hello isAddressOnLocalSubnet checkServerConnectivity cancelServerConnectivity openExternalUrl systemInformation getUserAgent debugInformation setReportDiagnosticsScope collectReportDiagnostics checkForUpdates appUpdateState downloadAppUpdate installAppUpdate cancelAppUpdate skipAppUpdate deferAppUpdate startDownload downloads downloadInfo pauseDownload resumeDownload removeDownload openServerSettings finishServerSelection takeServerSelectionError openProfiles openOfflineLibrary openQualitySettings setEmbySession',
   window:'setFullScreen isFullScreen beginPlaybackSession endPlaybackSession requestPlaybackFullScreen setCursorVisibility',
   danmaku:'search episodes match load loadUrl importFile setSource sources setEnabled',
  };
  const notifications={
   player:'backgrounded foregrounded pictureInPictureChanged startLeft volumeChanged playing paused finished canceled stopped error stateChanged videoPlaybackActive windowVisible updateDuration playbackRateChanged positionUpdate onVideoRecangleChanged onMetaData bufferedRangesUpdated buffering streamingBitrateRequested subtitleStreamRequested audioStreamRequested webPlaylistChanged',
   settings:'sectionValueUpdate groupUpdate',system:'serverConnectivityResult appUpdateChanged communityResponse downloadsChanged',window:'fullScreenSwitched',input:'hostInput playlistItemRequested volumeChanged rateChanged positionSeek',danmaku:'status sourcesChanged',
  };
  const api={};
  for(const [component,names]of Object.entries(operations)){api[component]={};for(const name of names.split(' '))api[component][name]=method(component,name);}
  for(const [component,names]of Object.entries(notifications)){api[component]??={};for(const name of names.split(' '))api[component][name]=signal(component,name);}
  Object.assign(api.system,{isWindows:false,isMacos:false,isIPad:true,isAndroid:false});
  const pages=global.webkit?.messageHandlers?.tigerestPages;
  if(bootstrap?.capabilities?.nativePages&&pages&&global.TigerestMobilePages){
   // A reply crossing a reload cannot reach the next document's listeners,
   // even when the URL is the same. No page-supplied URL is trusted by Swift.
   const documentID=Array.from(global.crypto.getRandomValues(new Uint32Array(4))).join('-');
   api.nativePages=global.TigerestMobilePages.create(json=>{
    if(!closed)pages.postMessage({documentID,json});
   });
   global.__tigerestPagesReceive=(id,json)=>{
    if(!closed&&id===documentID)global.TigerestMobilePages.receive(json);
   };
  }
  return {api,receive(message){
   if(closed)return;
   if(message.id){const request=pending.get(message.id);if(!request)return;clearTimeout(request.timeout);pending.delete(message.id);message.error?request.reject(new Error(message.error)):request.resolve(message.result);}
   else if(message.component&&message.signal){for(const listener of signals.get(message.component+'.'+message.signal)||[])try{listener(...(message.args||[]));}catch(e){console.error('客户端事件处理失败',e);}}
  },close(){closed=true;if(api.nativePages)global.TigerestMobilePages.fail();for(const request of pending.values()){clearTimeout(request.timeout);request.reject(new Error('页面已关闭'));}pending.clear();signals.clear();}};
 };
 if(global.webkit?.messageHandlers?.tigerestNative&&global.__tigerestBootstrap){
  global.jmpInfo=global.__tigerestBootstrap;
  const bridge=global.createIPadBridge(global.webkit.messageHandlers.tigerestNative,global.jmpInfo);
  global.tigerestIPadApi=bridge.api;
  global.__tigerestReceive=message=>bridge.receive(message);
  // Jellyfin's web client dispatches its own bubbling pagehide events from view
  // elements. Only the browser's pagehide for the document means the page is
  // going away, and a view change must not use up the listener.
  const leave=event=>{
   if(!event.isTrusted||(event.target!==global.document&&event.target!==global))return;
   global.removeEventListener('pagehide',leave);bridge.close();
  };
  global.addEventListener('pagehide',leave);
  // The client's settings over the paused video. The player waits behind the window and shows itself
  // again once the window has closed; taken away from the player's side, nothing is told.
  let settings=null;
  global.tigerestPlayerSettings={
   open(section){
    if(typeof global.tigerestMountSettings!=='function')return false;
    if(settings)return true;
    const session=settings=new AbortController();
    const closed=()=>{if(settings!==session)return;this.close();bridge.api.player.setVideoOnlyMode(true);};
    global.tigerestMountSettings(null,section||null,null,session.signal,{onClose:closed,nativeBack:true,fromPlayer:true}).then(panel=>{if(!panel)closed();},error=>{console.warn('播放器设置打不开',error);closed();});
    return true;
   },
   close(){const session=settings;settings=null;session?.abort();}
  };
 }
})(window);
