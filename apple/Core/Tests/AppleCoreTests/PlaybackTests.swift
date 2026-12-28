import Testing
@testable import AppleCore
@Test func oldOrRepeatedEndNeverTerminatesReplacement() {
    var state = PlaybackState(); let first = state.begin(), second = state.begin()
    let old = state.finish(generation:first); #expect(!old); #expect(state.active)
    let ended = state.finish(generation:second); #expect(ended)
    let duplicate = state.finish(generation:second); #expect(!duplicate)
}
@Test func explicitPausePreventsInterruptionResume() {
    var state=PlaybackState(); state.begin(); let intent=state.pauseIntent
    #expect(state.mayResume(interruptedAt:intent)); state.userPaused()
    #expect(!state.mayResume(interruptedAt:intent))
}
@Test func trackAndUnitConversions() throws {
    #expect(PlaybackContract.track("#1")=="1")
    #expect(PlaybackContract.track("")=="no")
    #expect(PlaybackContract.track("-1")=="no")
    #expect(try PlaybackContract.rate(1500)==1.5)
    #expect(try PlaybackContract.seconds(3600)==3.6)
    #expect(throws:(any Error).self) { try PlaybackContract.rate(5000) }
}
@Test func onlyMusicPlaysWithoutAPicture() {
    #expect(!PlaybackContract.isVideo("music")); #expect(!PlaybackContract.isVideo("Audio"))
    #expect(PlaybackContract.isVideo("video")); #expect(PlaybackContract.isVideo("")); #expect(PlaybackContract.isVideo(nil))
}
@Test func temporaryRateRestoresExactlyOnce() {
    var speed=TemporarySpeed()
    let a=speed.begin(current:1.25), b=speed.begin(current:2), c=speed.end(), d=speed.end()
    #expect(a==2); #expect(b==nil); #expect(c==1.25); #expect(d==nil)
}
@Test func queueHasRealBoundaries() {
    let queue=EpisodeQueue(ids:["a","b","c"],current:"b")
    #expect(queue.neighbor(-1)=="a"); #expect(queue.neighbor(1)=="c"); #expect(queue.neighbor(2)==nil)
}
@Test func playbackWatchdogExcludesPausedTime() {
    var watch=PlaybackWatchdog()
    let a=watch.stalled(position:0,now:0,paused:false)
    let b=watch.stalled(position:0,now:31,paused:false)
    let c=watch.stalled(position:0,now:60,paused:true)
    let d=watch.stalled(position:0,now:61,paused:false)
    let e=watch.stalled(position:5,now:90,paused:false)
    #expect(!a); #expect(b); #expect(!c); #expect(!d); #expect(!e)
}

@Test func aFileStillOpeningIsNotStalled() {
    var watch=PlaybackWatchdog()
    let opening=[0.0,31,200].map { watch.stalled(position:0,now:$0,paused:false,opening:true) }
    // Opened at 200: the 30 seconds count from there.
    let a=watch.stalled(position:0,now:201,paused:false)
    let b=watch.stalled(position:0,now:229,paused:false)
    let c=watch.stalled(position:0,now:231,paused:false)
    #expect(opening==[false,false,false]); #expect(!a); #expect(!b); #expect(c)
}

@Test func temporaryRateNeverSlowsDownFasterPlayback() {
    var speed = TemporarySpeed()
    let boost = speed.begin(current: 3), restored = speed.end()
    #expect(boost == 3)
    #expect(restored == 3)
}
@Test func pageMessagesStayAsLongAsThePageSays() {
    #expect(PlaybackContract.noticeSeconds(.number(1500))==1.5)
    #expect(PlaybackContract.noticeSeconds(.string("4000"))==4)
    #expect(PlaybackContract.noticeSeconds(.number(10))==0.5)
    #expect(PlaybackContract.noticeSeconds(.number(90000))==30)
    #expect(PlaybackContract.noticeSeconds(.null)==3)
    #expect(PlaybackContract.noticeSeconds(.number(.nan))==3)
}
@Test func aStreamCutShortIsSaid() {
    #expect(PlaybackContract.cutShortNotice(position:600,duration:1440)=="视频提前结束了，还剩约 14 分钟。可能是网络或服务器中断，重新打开可以接着看")
    #expect(PlaybackContract.cutShortNotice(position:100,duration:165)?.contains("1 分钟")==true)
    #expect(PlaybackContract.cutShortNotice(position:1385,duration:1440)==nil)
    #expect(PlaybackContract.cutShortNotice(position:12,duration:0)==nil)
    #expect(PlaybackContract.cutShortNotice(position:.nan,duration:1440)==nil)
}
@Test func theShapeOfTheFileIsNotTheOverride() {
    let decoded=["video-params/aspect":16.0/9,"video-dec-params/aspect":4.0/3]
    #expect(PlaybackContract.sourceAspect { decoded[$0] ?? 0 }==4.0/3)
    let demuxed=["current-tracks/video/demux-w":720.0,"current-tracks/video/demux-h":480,"current-tracks/video/demux-par":8.0/9]
    #expect(abs(PlaybackContract.sourceAspect { demuxed[$0] ?? 0 }-4.0/3)<0.001)
    #expect(PlaybackContract.sourceAspect { _ in 0 }==0)
}
@Test func aFileReadToItsEndWasNotCutShort() {
    #expect(PlaybackContract.readToTheEnd(position:1_721_836,size:1_721_948))
    #expect(!PlaybackContract.readToTheEnd(position:1_029_437,size:1_721_948))
    #expect(!PlaybackContract.readToTheEnd(position:nil,size:1_721_948))
    #expect(!PlaybackContract.readToTheEnd(position:500,size:0))
    #expect(!PlaybackContract.readToTheEnd(position:500,size:nil))
}
@Test func theServersSubtitlesKeepTheirNumbers() {
    let media=JSONValue.object(["subtitleStreams":.array([
        .object(["index":.number(3),"title":.string("简体中文 (ASS)")]),.object(["index":.number(4),"title":.string("  ")]),
        .object(["title":.string("无编号")]),.object(["index":.number(-1),"title":.string("负数")])])])
    #expect(ServerTrack.subtitles(media)==[ServerTrack(id:3,title:"简体中文 (ASS)"),ServerTrack(id:4,title:"字幕")])
    #expect(ServerTrack.subtitles(.null).isEmpty)
    #expect(ServerTrack.audio(media).isEmpty)
    #expect(ServerTrack.audio(.object(["audioStreams":.array([.object(["index":.number(1),"title":.string("")])])]))==[ServerTrack(id:1,title:"音轨")])
}
@Test func theTrackInUseIsFoundInTheServersList() {
    func track(_ type: String,_ id: Double,selected: Bool = false,file: String? = nil) -> JSONValue {
        .object(["type":.string(type),"id":.number(id),"selected":.bool(selected),"external":.bool(file != nil),"external-filename":file.map(JSONValue.string) ?? .null])
    }
    let audio=[ServerTrack(id:1,title:"日语"),ServerTrack(id:2,title:"国语")],subs=[ServerTrack(id:3,title:"简"),ServerTrack(id:9,title:"外挂")]
    let two=[track("video",1,selected:true),track("audio",1),track("audio",2,selected:true),track("sub",1,selected:true)]
    #expect(ServerTrack.current(audio,type:"audio",tracks:two)==2)
    #expect(ServerTrack.track(1,of:audio,type:"audio",tracks:two)==1)
    #expect(ServerTrack.current(audio,type:"audio",tracks:[track("audio",1,selected:true)])==nil) // a transcode has one of the two
    #expect(ServerTrack.track(2,of:audio,type:"audio",tracks:[track("audio",1,selected:true)])==nil)
    #expect(ServerTrack.current(subs,type:"sub",tracks:two)==nil) // one of the listed is a file beside it, which one is not said
    let beside=[track("sub",1),track("sub",2,selected:true,file:"https://s.example/emby/Videos/7/a1/Subtitles/9/Stream.srt?api_key=x")]
    #expect(ServerTrack.current(subs,type:"sub",tracks:beside)==9)
    #expect(ServerTrack.current(subs,type:"sub",tracks:[track("sub",1,selected:true,file:"file:///a/Subtitles/12/b.srt")])==nil)
    #expect(ServerTrack.current(audio,type:"audio",tracks:[])==nil)
    let media=JSONValue.object(["audioStreamIndex":.number(-1),"subtitleStreamIndex":.number(-1)])
    #expect(ServerTrack.begun(media,audio:true)==nil && ServerTrack.begun(media,audio:false) == -1)
    let switched=ServerTrack.marked(ServerTrack.marked(.object(["title":.string("片"),"media":media]),audio:true,index:2),audio:false,index:4)
    #expect(ServerTrack.begun(switched["media"],audio:true)==2 && ServerTrack.begun(switched["media"],audio:false)==4)
    #expect(switched["title"].string=="片" && ServerTrack.marked(.null,audio:true,index:1) == .null)
    #expect(ServerTrack.begun(.object(["audioStreamIndex":.number(2)]),audio:true)==2 && ServerTrack.begun(.null,audio:false)==nil)
}
@Test func typedSecondsTakeTheMarksOfAChineseKeyboard() {
    for (text,value) in [("1.5",1.5),("1。5",1.5),("1，5",1.5),("－２．５",-2.5),(" -3 ",-3),("0",0),("—1",-1)] { #expect(PlaybackContract.typedSeconds(text,limit:600)==value,"\(text)") }
    for text in ["700","-601","","一","1.2.3","nan","inf"] { #expect(PlaybackContract.typedSeconds(text,limit:600)==nil,"\(text)") }
}
@Test func onlyEpisodesAreNumbered() {
    #expect(PlaybackContract.title(.object(["Type":.string("Episode"),"SeriesName":.string("雨停之前"),"ParentIndexNumber":.number(1),"IndexNumber":.number(3),"Name":.string("回信")]))=="雨停之前 · S1 E3 · 回信")
    #expect(PlaybackContract.title(.object(["Type":.string("Audio"),"ParentIndexNumber":.number(1),"IndexNumber":.number(5),"Name":.string("歌名")]))=="歌名")
    #expect(PlaybackContract.title(.object(["Type":.string("Movie"),"Name":.string(" 电影 ")]))=="电影")
    #expect(PlaybackContract.title(.null)==nil)
}
@Test func danmakuSaysWhatThereIsToShow() {
    typealias S=DanmakuSummary.Source
    let one=S(title:"弹弹play",count:120,enabled:true),off=S(title:"文件",count:8,enabled:false)
    #expect(DanmakuSummary.text(enabled:false,matching:false,sources:[one],said:"")=="已关闭")
    #expect(DanmakuSummary.text(enabled:true,matching:true,sources:[],said:"")=="已开启 · 正在匹配弹幕…")
    #expect(DanmakuSummary.text(enabled:true,matching:false,sources:[],said:"\n没有找到作品")=="已开启 · 没有加载到弹幕\n没有找到作品")
    #expect(DanmakuSummary.text(enabled:true,matching:false,sources:[],said:"")=="已开启 · 没有加载到弹幕，可以搜索或导入")
    #expect(DanmakuSummary.text(enabled:true,matching:false,sources:[one],said:"")=="已开启 · 已加载 120 条\n弹弹play")
    #expect(DanmakuSummary.text(enabled:true,matching:false,sources:[one,off],said:"")=="已开启 · 已加载 120 条，来自 1 个来源，另有 1 个被屏蔽")
    #expect(DanmakuSummary.text(enabled:true,matching:false,sources:[off],said:"")=="已开启 · 已加载的来源被屏蔽")
}
@Test func aSubtitleGivenUpForAFileThatCannotBeReadIsAskedForAgain() {
    let address = "http://films.example/emby/Videos/1/2/Subtitles/3/Stream.srt", asked = "#," + address
    func track(_ file: String?, selected: Bool = false, type: String = "sub") -> JSONValue {
        var object: [String: JSONValue] = ["type": .string(type), "selected": .bool(selected), "external": .bool(file != nil)]
        if let file { object["external-filename"] = .string(file) }
        return .object(object)
    }
    #expect(ServerTrack.asksAgain(asked, tracks: []))
    #expect(ServerTrack.asksAgain(asked, tracks: [track(nil, selected: true), track(nil, selected: true, type: "video")]), "one of the film's own was on before")
    #expect(!ServerTrack.asksAgain(asked, tracks: [track(address, selected: true)]), "it had arrived")
    #expect(ServerTrack.asksAgain(asked, tracks: [track(address), track(address + "?other", selected: true)]), "there from an earlier choice, and not on")
    #expect(!ServerTrack.asksAgain(asked, tracks: [track("file:///Documents/a.srt", selected: true)]), "an earlier file of the viewer's stays on")
    #expect(ServerTrack.asksAgain(asked, tracks: [track("file:///Documents/a.srt")]))
    #expect(!ServerTrack.asksAgain("2", tracks: []) && !ServerTrack.asksAgain(nil, tracks: []))
}
