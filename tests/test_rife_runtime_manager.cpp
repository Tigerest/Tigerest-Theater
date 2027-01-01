#ifdef NDEBUG
#undef NDEBUG
#endif
#include "windows/RifeRuntimeManager.h"
#include "windows/RifeMigration.h"
#include "windows/RifePlaybackCoordinator.h"
#include "windows/RifeVSScriptRuntime.h"
#include <QCoreApplication>
#include <QCryptographicHash>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QProcess>
#include <QTemporaryDir>
#include <QThread>
#include <cassert>
#include <cstdio>
using namespace rife;
static void write(const QString& path,const QByteArray& bytes){QFile f(path);assert(f.open(QIODevice::WriteOnly));assert(f.write(bytes)==bytes.size());}
static void json(const QString& path,const QJsonObject& value){write(path,QJsonDocument(value).toJson());}
static bool until(const std::function<bool()>& predicate,int timeout=5000){QElapsedTimer t;t.start();while(!predicate()&&t.elapsed()<timeout){QCoreApplication::processEvents();QThread::msleep(10);}return predicate();}
int main(int argc,char**argv){
    QCoreApplication app(argc,argv);
    QTemporaryDir temp;assert(temp.isValid());
    const auto profile=temp.filePath("migration.ini");
    const QVariantMap onlyTrt{{"tensorRTReady",true}},onlyCpp{{"rifeCppReady",true}};
    const QVariantMap bothReady{{"tensorRTReady",true},{"rifeCppReady",true}};
    {
        RifeMigration notice(profile);
        notice.start(onlyTrt);
        assert(!notice.pending(onlyTrt));
        assert(!notice.pending(onlyCpp));
        assert(notice.pending(bothReady));
    }
    {
        RifeMigration afterRestart(profile);
        afterRestart.start(bothReady);
        assert(afterRestart.pending(bothReady)); // Closed mid-film.
        afterRestart.acknowledge();
    }
    RifeMigration seen(profile);
    seen.start(onlyTrt);
    assert(!seen.pending(bothReady));
    RifeMigration other(temp.filePath("other.ini"));
    other.start(onlyCpp);
    assert(!other.pending(bothReady)); // Never migrated from TensorRT.
    for(const auto& adapter:displayDriverVersions().split('|',Qt::SkipEmptyParts))
        assert(adapter.startsWith("PCI\\",Qt::CaseInsensitive));
    const auto root=temp.path()+"/中文 私有运行库";const auto cache=temp.path()+"/引擎 缓存";
    QDir().mkpath(root+"/python");QDir().mkpath(root+"/scripts");QDir().mkpath(root+"/plugins");
    write(root+"/monitor.dll","host monitor fixture");write(root+"/interpolate.vpy","host script fixture");
    const auto appDirectory=temp.path()+"/app";
    QDir().mkpath(root+"/playback");QDir().mkpath(appDirectory+"/rife");
    for(const QString name:{"tigerest-rife-vs.dll","interpolate_trt.vpy","trt_pipeline.py"})
        write(root+"/playback/"+name,"old catalog-verified playback payload");
    QString bundledError;
    // The old extension remains installed, but can never fill a missing app
    // bridge: its native metrics ABI and Python graph belong to another build.
    for(const QString name:{"tigerest-rife-vs.dll","interpolate_trt.vpy","trt_pipeline.py"}){
        const auto missing=bundledWindowsRifePaths(appDirectory,&bundledError);
        assert(!missing.available&&missing.plugin.isEmpty()&&missing.script.isEmpty());
        assert(bundledError.contains(name));
        write(appDirectory+"/rife/"+name,"current app playback fixture");
    }
    const auto bundled=bundledWindowsRifePaths(appDirectory,&bundledError);
    assert(bundled.available&&bundledError.isEmpty());
    assert(bundled.plugin==QFileInfo(appDirectory+"/rife/tigerest-rife-vs.dll").canonicalFilePath());
    assert(bundled.script==QFileInfo(appDirectory+"/rife/interpolate_trt.vpy").canonicalFilePath());
    // rife.cpp: its plugin is the engine for every size, nothing is prepared.
    assert(!bundledWindowsRifePaths(appDirectory,&bundledError,Backend::RifeCpp).available&&bundledError.contains("interpolate_rifecpp.vpy"));
    write(appDirectory+"/rife/interpolate_rifecpp.vpy","current app playback fixture");
    RifeRuntimeManager vulkan(nullptr,[](auto...){assert(false);});
    vulkan.configureRifeCpp(root,root+"/rifecpp.dll",bundledWindowsRifePaths(appDirectory,&bundledError,Backend::RifeCpp));
    assert(vulkan.select("rife-4.25-heavy",60)&&!vulkan.select("rife-4.25-heavy",23));
    const auto vulkanPaths=vulkan.pathsFor({1920,1080,24000,1001,true,true,false,true});
    assert(vulkanPaths.available&&vulkanPaths.backend==Backend::RifeCpp&&vulkanPaths.factor==2.5);
    assert(vulkanPaths.model=="4.25 lite");
    assert(vulkanPaths.engine==root+"/rifecpp.dll"&&vulkanPaths.runtime==root&&!vulkanPaths.counters.isEmpty());
    assert(vulkanPaths.script.endsWith("/interpolate_rifecpp.vpy")&&vulkanPaths.plugin==bundled.plugin);
    assert(vulkan.diagnostics()["runtimeReady"].toBool()&&vulkan.select("rife-4.25",0)&&vulkan.pathsFor({}).factor==2);
    QJsonArray files;
    for(const QString path:{"python/python.exe","scripts/probe_runtime.py","scripts/prepare_engine.py","plugins/model.onnx","plugins/vstrt.dll","scripts/native_probe.py"}){
        const QByteArray bytes="Qt lifecycle fixture";write(root+"/"+path,bytes);
        files.append(QJsonObject{{"path",path},{"size",bytes.size()},{"sha256",QString::fromLatin1(QCryptographicHash::hash(bytes,QCryptographicHash::Sha256).toHex())}});
    }
    const auto model=QJsonObject{{"id","rife-4.25-lite"},{"path","plugins/model.onnx"},{"sha256",files[3].toObject()["sha256"]},{"alignment",1},{"implementation",2}};
    json(root+"/runtime.json",{{"schemaVersion",1},{"backend","windows-nvidia-trt"},{"runtimeId","fixture-v2"},{"versions",QJsonObject{{"tensorrt","10.16"}}},
        {"files",files},{"models",QJsonArray{model}},{"entrypoints",QJsonObject{{"python","python/python.exe"},{"plugin","plugins/vstrt.dll"},{"worker","scripts/native_probe.py"}}}});
    const auto gpu=QJsonObject{{"name","Fixture NVIDIA"},{"computeCapability","8.9"},{"uuid",QString(32,'3')},{"driverVersion","616.64"},{"cudaDriverVersion",13040},{"deviceId",0}};
    json(root+"/fixture.json",{{"probe",QJsonObject{{"ok",true},{"privateLibrariesOnly",true},{"gpu",gpu}}},{"delay",20}});
    bool isolated=false;int launches=0;QString lastWorker;
    auto launch=[&](QProcess* process,const QString& program,const QStringList& arguments,const QProcessEnvironment& env){
        ++launches;
        lastWorker=arguments[5];
        assert(program==root+"/python/python.exe");
        assert(arguments.mid(0,5)==QStringList({"-B","-I","-S","-X","utf8"}));
        assert(!env.contains("PYTHONHOME")&&!env.contains("PYTHONPATH"));isolated=true;
        // The fake interpreter is test-only; production always uses program/env.
        process->setProgram(QStringLiteral(RIFE_HOST_TEST_PYTHON));
        process->setArguments(QStringList{"-B","-I","-S","-X","utf8",QStringLiteral(RIFE_MANAGER_WORKER_FIXTURE)}+arguments.mid(6));
        process->start();
    };
    RifeRuntimeManager manager(nullptr,launch);
    // An extension verified by the native installer must not rehash its whole
    // payload in the public wrapper. It still probes private DLLs and the GPU.
    assert(manager.configure(root,cache,bundled.plugin,bundled.script,true));
    assert(until([&]{return manager.diagnostics()["runtimeReady"].toBool();}));
    assert(manager.pathsFor({}).plugin==bundled.plugin);
    assert(manager.pathsFor({}).script==bundled.script);
    assert(lastWorker.endsWith("scripts/native_probe.py"));
    // User-selected targets need not belong to a small preset list. The graph
    // uses half-step source multiples, preserving source duration.
    const SourceInfo targetSource{1920,1080,24000,1001,true,true,false,true};
    // A fresh install in either order keeps the other backend ready.
    RifeRuntimeManager both(nullptr,launch);
    both.configureRifeCpp(root,root+"/rifecpp.dll",vulkanPaths);
    assert(both.configure(root,cache,bundled.plugin,bundled.script,true));
    assert(until([&]{return !both.diagnostics()["runtimePreparing"].toBool();}));
    assert(both.pathsFor(targetSource).backend==Backend::RifeCpp);
    assert(!vulkan.pathsFor(targetSource,Backend::TensorRT).available);
    assert(both.diagnostics()["tensorRTReady"].toBool());
    assert(both.select("rife-4.25-lite",96)&&!both.select("unknown",60));
    bool fallbackPrepared=false;
    QObject::connect(&both,&RifeRuntimeManager::prepared,[&](quint64,bool ok,const QString&){fallbackPrepared=ok;});
    both.prepare(targetSource,1);
    // Installing rife.cpp must not cancel preparation for a playing film.
    both.configureRifeCpp(root,root+"/rifecpp.dll",vulkanPaths);
    assert(until([&]{return fallbackPrepared;}));
    const auto fallback=both.pathsFor(targetSource,Backend::TensorRT);
    assert(fallback.available&&fallback.backend==Backend::TensorRT&&!fallback.engine.isEmpty());
    assert(fallback.model=="rife-4.25-lite"&&fallback.factor==4&&both.pathsFor(targetSource).factor==4);
    both.disableTensorRT("activation failed");
    assert(!both.pathsFor(targetSource,Backend::TensorRT).available&&both.pathsFor(targetSource).available);
    assert(manager.select("rife-4.25-lite",144));
    assert(manager.pathsFor(targetSource).factor==6);
    assert(manager.select("rife-4.25-lite",96));
    assert(manager.pathsFor(targetSource).factor==4);
    assert(manager.select("rife-4.25-lite",360));
    assert(manager.pathsFor(targetSource).factor==15);
    for(int invalid : {-1,1,23,361,100000})assert(!manager.select("rife-4.25-lite",invalid));
    assert(manager.select("rife-4.25-lite",0));
    assert(manager.pathsFor(targetSource).factor==2.);
    assert(manager.select("rife-4.25-lite",36));
    assert(manager.pathsFor(targetSource).factor==1.5);
    assert(manager.select("rife-4.25-lite",84));
    assert(manager.pathsFor(targetSource).factor==3.5);
    assert(manager.select("rife-4.25-lite",60));
    assert(manager.pathsFor(targetSource).factor==2.5);
    QList<quint64> ready;
    QObject::connect(&manager,&RifeRuntimeManager::prepared,[&](quint64 generation,bool ok,const QString&){if(ok)ready<<generation;});
    assert(manager.configure(root,cache,root+"/monitor.dll",root+"/interpolate.vpy"));
    assert(until([&]{return manager.diagnostics()["runtimeReady"].toBool();}));assert(isolated);
    const SourceInfo a{256,128,24,1,true,true,false,true},b{240,112,24,1,true,true,false,true};
    assert(manager.pathsFor(a).engine.isEmpty());
    manager.prepare(a,10);manager.cancel(10);manager.prepare(b,11);
    assert(until([&]{return ready.contains(11);}));assert(!ready.contains(10));
    assert(manager.pathsFor(a).engine.isEmpty());
    const auto paths=manager.pathsFor(b);assert(paths.available&&!paths.engine.isEmpty());
    // HDR10/HLG (3.3.5) run on the engine of their size; Dolby Vision is never prepared.
    auto hdr=b;hdr.hdr=true;assert(manager.pathsFor(hdr).engine==paths.engine);
    auto dolby=hdr;dolby.dolbyVision=true;assert(manager.pathsFor(dolby).engine.isEmpty());
    assert(paths.backend==Backend::TensorRT&&paths.implementation==2&&paths.factor==2.5);
    assert(manager.select("rife-4.25-lite",240));assert(manager.pathsFor(b).factor==10);
    assert(!manager.select("unlisted-model",240));
    const int previous=ready.size();manager.prepare(b,12);assert(until([&]{return ready.size()>previous;}));assert(ready.last()==12);
    manager.prepare(b,14);manager.cancel(14);QCoreApplication::processEvents();assert(!ready.contains(14));
    manager.prepare(b,15);assert(manager.select("rife-4.25-lite",120));QCoreApplication::processEvents();assert(!ready.contains(15));
    const int launchesBeforeCancellation=launches;
    const auto connection=QObject::connect(&manager,&RifeRuntimeManager::preparationStarted,[&](quint64 gen){manager.cancel(gen);});
    manager.prepare(a,16);assert(launches==launchesBeforeCancellation);
    QObject::disconnect(connection);QCoreApplication::processEvents();assert(!ready.contains(16));
    // Keep the size identical so the content digest must reject corruption.
    const auto engineSize=QFileInfo(paths.engine).size();write(paths.engine,QByteArray(engineSize,'!'));assert(manager.pathsFor(b).engine.isEmpty());
    manager.prepare(dolby,13);QCoreApplication::processEvents();assert(!ready.contains(13));
    assert(!manager.configure(root+"/missing",cache,root+"/monitor.dll",root+"/interpolate.vpy"));
    assert(!manager.pathsFor(b).available);
    assert(manager.configure(root,cache,root+"/monitor.dll",root+"/interpolate.vpy"));
    assert(until([&]{return manager.diagnostics()["runtimeReady"].toBool();}));
    QVariantMap properties{{"vf",QVariantList{}},{"hwdec","auto"}};int adds=0,decoderWrites=0;
    auto command=[&](const QStringList& args){
        assert(args[0]!="loadfile"&&args[0]!="seek");
        if(args[0]=="vf"&&args[1]=="add"){++adds;properties["vf"]=QVariantList{QVariantMap{{"label","tigerest-rife"},{"name","vapoursynth"}}};}
        else if(args[0]=="vf"&&args[1]=="remove")properties["vf"]=QVariantList{};
        return true;
    };
    MpvAccess access{[&](const QString& k){return properties.value(k);},[&](const QString& k,const QVariant& v){if(k=="hwdec")++decoderWrites;properties[k]=v;return true;},command,
        [&](const QString& k,const QVariant& v){if(k=="hwdec")++decoderWrites;properties[k]=v;return true;},command};
    FrameInterpolationController controller(access,manager.pathsFor(a));
    bool activationAllowed=true;int activations=0;
    RifePlaybackCoordinator playback(manager,controller,[&](const RuntimePaths&,QString*){++activations;return activationAllowed;});
    bool engineReady=false;
    QObject::connect(&playback,&RifePlaybackCoordinator::enginePrepared,[&](quint64,bool ok,const QString&){engineReady=ok;});
    playback.beginItem(true,false,1.);playback.onFormatChanged(a);
    assert(controller.diagnostics()["reason"]=="engine-preparing"&&adds==0&&activations==0);
    assert(controller.state()==State::Preparing); // Cold playback waits; it is not bypassed.
    const int compilingLaunches=launches;playback.onSeek();playback.onFormatChanged(a);assert(launches==compilingLaunches);
    assert(until([&]{playback.onFormatChanged(a);return engineReady;}));
    assert(adds==1&&activations==1&&controller.ownsFilter()); // Attach the same paused item.
    assert(!playback.engineCacheHitForItem());
    playback.onFormatChanged(a);assert(adds==1); // A repeated observation cannot attach twice.
    // A playback callback must not attempt first activation after mpv_create.
    // The default validator rejects an unprepared native process without
    // rewriting the environment; startup owns activation.
    playback.endItem();
    {
        FrameInterpolationController unpreparedController(access,manager.pathsFor(a));
        RifePlaybackCoordinator unprepared(manager,unpreparedController);
        const auto previous=qgetenv("VSSCRIPT_PATH");
        unprepared.beginItem(true,false,1.);unprepared.onFormatChanged(a);
        assert(adds==1&&unpreparedController.diagnostics()["reason"]=="runtime-missing");
        assert(unprepared.activationError().contains("before mpv_create"));
        assert(qgetenv("VSSCRIPT_PATH")==previous);unprepared.endItem();
    }
    playback.endItem();playback.beginItem(true,false,1.);playback.onFormatChanged(a);
    assert(adds==2&&activations==2&&!properties["vf"].toList().isEmpty());
    assert(playback.engineCacheHitForItem());
    playback.onPlaybackSpeed(2.);assert(properties["vf"].toList().isEmpty());
    playback.onPlaybackSpeed(1.);playback.onFormatChanged(a);assert(adds==2);
    playback.endItem();playback.beginItem(true,true,1.);playback.onFormatChanged(b);assert(adds==2&&launches==compilingLaunches);
    playback.endItem();playback.beginItem(false,false,1.);playback.onFormatChanged(b);assert(adds==2&&launches==compilingLaunches);
    playback.endItem();playback.beginItem(true,false,1.);playback.onFormatChanged(dolby);assert(adds==2&&launches==compilingLaunches);
    playback.endItem();playback.beginItem(true,false,1.);playback.onFormatChanged(b); // Corrupt b needs preparation again.
    const int beforeFormatChange=launches;playback.onFormatChanged(a);assert(controller.diagnostics()["reason"]=="dynamic-format");
    playback.endItem();playback.beginItem(true,false,1.);activationAllowed=false;playback.onFormatChanged(a);
    assert(adds==2&&controller.diagnostics()["reason"]=="runtime-missing");assert(launches==beforeFormatChange);
    playback.endItem();
    activationAllowed=true;
    // A fully completed worker result can still belong to a stopped item.
    const SourceInfo c{224,96,24,1,true,true,false,true};
    playback.beginItem(true,false,1.);playback.onFormatChanged(c);
    const auto cancelledGeneration=playback.generation();
    assert(until([&]{return ready.contains(cancelledGeneration);}));
    playback.endItem();playback.beginItem(false,false,1.);playback.onFormatChanged(c);
    assert(adds==2&&!controller.ownsFilter()&&controller.state()==State::Off);
    playback.endItem();
    const SourceInfo d{208,80,24,1,true,true,false,true};
    playback.beginItem(true,false,1.);playback.onFormatChanged(d);
    playback.onPlaybackSpeed(1.25);playback.onFormatChanged(d);
    assert(!playback.preparingEngine()&&controller.diagnostics()["reason"]=="playback-speed"&&adds==2);
    playback.endItem();
    {
        // Cold preparation still reports attachment synchronously while the
        // independent clock marker waits for its real libmpv completion event.
        QVariantMap asyncProperties{{"vf",QVariantList{}},{"hwdec","auto"},{"video-sync","display-resample"}};
        int asyncAdds=0,markerRequest=0;
        auto asyncCommand=[&](const QStringList& args){
            if(args[0]=="vf"&&args[1]=="add"){
                ++asyncAdds;asyncProperties["vf"]=QVariantList{QVariantMap{{"label","tigerest-rife"},{"name","vapoursynth"}}};
            }else if(args[0]=="vf"&&args[1]=="remove")asyncProperties["vf"]=QVariantList{};
            return true;
        };
        MpvAccess asyncAccess{
            [&](const QString& key){return asyncProperties.value(key);},
            [&](const QString& key,const QVariant& value){asyncProperties[key]=value;return true;},asyncCommand,
            [&](const QString& key,const QVariant& value){asyncProperties[key]=value;return true;},asyncCommand,
            [&](const QString& key,const QVariant& value,int id){
                assert(key=="user-data/tigerest/rife-clock-owned"&&value.toBool());markerRequest=id;return true;},
            [](const QString&,int){assert(false);return false;},true};
        FrameInterpolationController asyncController(asyncAccess,manager.pathsFor({}));
        RifePlaybackCoordinator coldPlayback(manager,asyncController,[](const RuntimePaths&,QString*){return true;});
        bool prepared=false;
        QObject::connect(&coldPlayback,&RifePlaybackCoordinator::enginePrepared,[&](quint64,bool ok,const QString& error){
            assert(ok&&error.isEmpty());prepared=true;
        });
        const SourceInfo asyncSource{176,80,24,1,true,true,false,true};
        coldPlayback.beginItem(true,false,1.);coldPlayback.onFormatChanged(asyncSource);
        assert(coldPlayback.preparingEngine()&&markerRequest==0);
        assert(until([&]{coldPlayback.onFormatChanged(asyncSource);return prepared;}));
        assert(markerRequest!=0&&asyncAdds==1&&asyncController.ownsFilter());
        assert(coldPlayback.activationError().isEmpty());
        asyncController.onClockSetReply(markerRequest,-1); // A later real failure still removes the graph.
        assert(!asyncController.ownsFilter()&&asyncController.state()==State::DisabledForCurrentItem);
        coldPlayback.endItem();
    }
    json(root+"/fixture.json",{{"probe",QJsonObject{{"ok",true},{"privateLibrariesOnly",true},{"gpu",gpu}}},
        {"delay",1},{"compileError","Controlled compiler failure"}});
    engineReady=true;
    playback.beginItem(true,false,1.);playback.onFormatChanged(d);
    assert(until([&]{playback.onFormatChanged(d);return !playback.preparingEngine();}));
    assert(!engineReady&&adds==2&&controller.diagnostics()["reason"]=="engine-prepare-error");
    assert(playback.activationError().contains("Controlled compiler failure"));
    playback.endItem();
    // A film keeps its engine. A failed graph changes only vf, even on a cache miss.
    const auto history=temp.filePath("failures.ini");
    const auto plugin=bundledWindowsRifePaths(appDirectory,&bundledError,Backend::RifeCpp);
    activationAllowed=true;
    playback.setEnginePreference(false,{},history,false);
    playback.beginItem(true,false,1.);playback.onFormatChanged(a);
    assert(controller.ownsFilter()&&controller.diagnostics()["pipeline"]=="TensorRT");
    assert(!manager.diagnostics()["rifeCppReady"].toBool());
    const auto beforeInstall=controller.generation();
    manager.configureRifeCpp(root,root+"/rifecpp.dll",plugin);
    assert(manager.diagnostics()["rifeCppReady"].toBool());
    playback.onFormatChanged(a);
    assert(controller.generation()==beforeInstall&&controller.diagnostics()["pipeline"]=="TensorRT");
    playback.endItem();
    playback.beginItem(true,false,1.);playback.onFormatChanged(a);
    assert(controller.ownsFilter()&&controller.diagnostics()["pipeline"].toString().startsWith("rife.cpp"));
    playback.endItem();
    assert(!manager.pathsFor(a,Backend::TensorRT).engine.isEmpty());
    auto start=[&](QString key,bool explicitTrt=false,bool loadFailed=false){
        playback.endItem();
        playback.setEnginePreference(explicitTrt,key,history,loadFailed);
        playback.beginItem(true,false,1.);playback.onFormatChanged(a);
    };
    auto trt=[&]{return controller.ownsFilter()&&controller.diagnostics()["pipeline"]=="TensorRT";};
    auto cpp=[&]{return controller.ownsFilter()&&controller.diagnostics()["pipeline"].toString().startsWith("rife.cpp");};
    start("v1-driver1",true);assert(trt()&&!playback.rifeCppFailed());
    start("v1-driver1",false,true);assert(trt()&&controller.status().contains("加载"));
    start("v1-driver1");assert(cpp());
    Metrics playing;playing.epoch=1;playing.pairs=40;
    controller.onMetrics(controller.generation(),playing,0,false,0);
    assert(!playback.rifeCppFailed()); // Do not offer a download during a successful retry.
    playback.endItem(); // One successful film clears the previous failure.
    assert(!playback.rifeCppFailed());
    start("v1-driver1");assert(cpp());
    auto fail=[&](QJsonObject status){
        json(manager.pathsFor(a).counters,status);
        controller.poll(1000,false);
        playback.onFormatChanged(a);
    };
    const int beforeSwitch=decoderWrites;
    fail({{"new_frames",false},{"error","wrong picture"}});
    assert(decoderWrites==beforeSwitch&&playback.rifeCppFailed());
    assert(trt()&&controller.status().contains("rife.cpp"));
    controller.onMetrics(controller.generation(),playing,0,false,0);
    assert(controller.status().contains("rife.cpp")&&controller.status().contains("TensorRT"));
    start("v1-driver1");assert(cpp());
    fail({{"processor",true}});assert(trt()&&controller.status().contains("处理器"));
    start("v1-driver1");assert(trt()&&controller.status().contains("连续"));
    assert(playback.rifeCppStopped());
    playback.clearFailures();
    assert(!playback.rifeCppStopped());
    start("v1-driver1");assert(cpp()&&!playback.rifeCppFailed());
    start("v2-driver1");assert(cpp()&&!playback.rifeCppFailed());
    controller.bypassCurrentItem("filter-error");playback.onFormatChanged(a);assert(trt());
    start("v2-driver1");fail({{"new_frames",false}});assert(trt());
    start("v2-driver1");assert(trt());
    start("v2-driver2");assert(cpp());
    // A late failure without a cached engine must not reload, pause or seek.
    playback.endItem();
    json(root+"/fixture.json",{{"probe",QJsonObject{{"gpu",gpu}}},{"delay",1}});
    const SourceInfo cold{320,180,24,1,true,true,false,true};
    assert(manager.pathsFor(cold,Backend::TensorRT).engine.isEmpty());
    playback.beginItem(true,false,1.);playback.onFormatChanged(cold);assert(cpp());
    controller.onMetrics(controller.generation(),playing,0,false,0);
    playing.error="inference-error";
    controller.onMetrics(controller.generation(),playing,20,false,0);
    playback.onFormatChanged(cold);
    assert(playback.preparingEngine()&&!controller.ownsFilter());
    assert(until([&]{playback.onFormatChanged(cold);return trt();}));
    assert(controller.status().contains("rife.cpp")&&!properties.contains("pause"));
    start("v3-driver2");assert(cpp());
    assert(playback.failedAtEnd());
    playback.endItem();
    playback.beginItem(true,false,1.,true);playback.onFormatChanged(a);
    assert(trt()&&!playback.failedAtEnd());
    start("v4-driver2");assert(cpp());
    manager.disableTensorRT("unsupported");
    fail({{"processor",true}});assert(playback.rifeCppFailed()&&!controller.ownsFilter()&&controller.status().contains("原帧"));
    assert(controller.status()=="rife.cpp 只能使用处理器补帧，按原帧率播放");
    start("load",false,true);
    start("load",false,true);start("load",false,true);
    assert(playback.rifeCppStopped()&&!controller.status().contains("重试"));
    assert(controller.status()=="rife.cpp 加载或运行失败，按原帧率播放");
    start("picture");fail({{"new_frames",false}});
    assert(controller.status()=="rife.cpp 画面校验或补帧失败，按原帧率播放");
    playback.setTensorRTDownloadAvailable(true);
    start("missing",false,true);
    const auto notice=controller.status();
    assert(notice.contains("按原帧率播放")&&notice.contains("设置")&&notice.contains("下载 TensorRT"));
    start("missing");controller.bypassCurrentItem("filter-error");
    assert(controller.status()==notice);
    start("v2-driver2");assert(cpp());
    playback.endItem();
    RifeRuntimeManager empty;
    RifePlaybackCoordinator noPackages(empty,controller);
    noPackages.beginItem(true,false,1.);noPackages.onFormatChanged(a);
    assert(!controller.ownsFilter()&&controller.state()==State::Bypassed);
    noPackages.endItem();
    // Opt-in real private process and cross-language cache identity. No engine
    // compilation is allowed by this test: it must find the prepared fixture.
    if(qEnvironmentVariableIsSet("RIFE_TEST_RUNTIME")&&qEnvironmentVariableIsSet("RIFE_TEST_ENGINE_PATH")){
        const auto repo=QDir(QFileInfo(QStringLiteral(RIFE_MANAGER_WORKER_FIXTURE)).absolutePath()+"/..").absolutePath();
        const auto engine=qEnvironmentVariable("RIFE_TEST_ENGINE_PATH");
        const auto realCache=QFileInfo(QFileInfo(engine).absolutePath()).absolutePath();
        RifeRuntimeManager real;
        assert(real.configure(qEnvironmentVariable("RIFE_TEST_RUNTIME"),realCache,
            repo+"/build/src/player/interpolation/tigerest-rife-vs.dll",repo+"/resources/mpv/rife/interpolate_trt.vpy"));
        // This verifies 2.6 GB and initializes the driver; use the manager's
        // real probe deadline instead of the short fake-worker deadline.
        const bool probed=until([&]{return !real.diagnostics()["runtimePreparing"].toBool();},75000);
        if(!probed||!real.diagnostics()["runtimeReady"].toBool())std::fprintf(stderr,"Private probe: %s\n",
            QJsonDocument(QJsonObject::fromVariantMap(real.diagnostics())).toJson().constData());
        assert(probed&&real.diagnostics()["runtimeReady"].toBool());
        assert(real.pathsFor(a).engine==QFileInfo(engine).canonicalFilePath());
        bool hit=false;QObject::connect(&real,&RifeRuntimeManager::prepared,[&](quint64 gen,bool ok,const QString&){hit=gen==44&&ok;});
        real.prepare(a,44);assert(until([&]{return hit;}));assert(real.diagnostics()["cacheHit"].toBool());
    }
}
