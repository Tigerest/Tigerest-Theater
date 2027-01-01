#include "RifePlaybackCoordinator.h"
#include "RifeVSScriptRuntime.h"
#include <cmath>
#include <QSettings>
namespace rife {
namespace {
bool same(const SourceInfo& a,const SourceInfo& b){return a.width==b.width&&a.height==b.height&&a.fpsNum==b.fpsNum&&a.fpsDen==b.fpsDen&&
    a.progressive==b.progressive&&a.cfr==b.cfr&&a.hdr==b.hdr&&a.colorKnown==b.colorKnown&&a.dolbyVision==b.dolbyVision;}
}
RifePlaybackCoordinator::RifePlaybackCoordinator(RifeRuntimeManager& r,FrameInterpolationController& c,ValidateRuntime validation,QObject* parent)
    :QObject(parent),runtime(r),controller(c),validate(std::move(validation)){
    if(!validate)validate=[](const RuntimePaths& paths,QString* error){return validateVSScriptRuntime(paths.runtime,error);};
    controller.fallbackEngine=[this]{
        remember(failures+1);
        sourceSeen=false;cacheHit=false;
        return selectEngine(true);
    };
    connect(&runtime,&RifeRuntimeManager::prepared,this,[this](quint64 generation,bool ready,const QString& message){
        // Attach on the next format poll, inside the player's asynchronous
        // mpv-access scope. A worker callback must not block on VO reconfigure.
        if(inItem&&generation==serial&&preparing){
            preparationFinished=true;preparationSucceeded=ready;error=message;
        }
    });
}
RifePlaybackCoordinator::~RifePlaybackCoordinator(){controller.fallbackEngine={};runtime.cancel(serial);}
void RifePlaybackCoordinator::setEnginePreference(bool tensorRT,const QString& key,const QString& file,bool failed){
    explicitTensorRT=tensorRT;loadFailed=failed;identity=key;history=file;
    QSettings settings(history,QSettings::IniFormat);
    if(!identity.isEmpty()&&settings.value("identity").toString()!=identity)settings.clear();
    failures=identity.isEmpty()?0:settings.value("failures").toInt();
}
void RifePlaybackCoordinator::clearFailures(){
    failures=0;loadFailed=false;
    if(!history.isEmpty())QSettings(history,QSettings::IniFormat).clear();
}
void RifePlaybackCoordinator::remember(int count){
    if(history.isEmpty()||identity.isEmpty()||count==failures)return;
    failures=count;
    QSettings settings(history,QSettings::IniFormat);
    settings.setValue("identity",identity);
    settings.setValue("failures",failures);
}
void RifePlaybackCoordinator::beginItem(bool enabled,bool systemConfig,double speed,bool recovery){
    cancelPreparation();++serial;inItem=true;sourceSeen=false;cacheHit=false;source={};error.clear();
    QString failure;
    if(enabled&&!systemConfig&&!explicitTensorRT){
        if(recovery)failure=QStringLiteral("filter-error");
        else if(rifeCppStopped())failure=loadFailed?QStringLiteral("filter-error"):QStringLiteral("repeated-failure");
        else if(loadFailed){failure=QStringLiteral("filter-error");remember(failures+1);}
    }
    controller.stop();
    const auto paths=selectEngine(!failure.isEmpty());
    controller.setRuntimePaths(paths);controller.beginItem(enabled,systemConfig,failure);
    onPlaybackSpeed(speed);
}
RuntimePaths RifePlaybackCoordinator::selectEngine(bool failed){
    auto paths=runtime.pathsFor({},explicitTensorRT||failed?Backend::TensorRT:Backend::RifeCpp);
    backend=paths.backend;paths.factor=2;
    return paths;
}
bool RifePlaybackCoordinator::failedAtEnd(){
    if(!inItem||backend!=Backend::RifeCpp)return false;
    remember(failures+1);backend=Backend::TensorRT;
    return true;
}
void RifePlaybackCoordinator::onFormatChanged(const SourceInfo& info){
    if(!inItem)return;
    if(sourceSeen&&!same(source,info)){
        cancelPreparation();controller.bypassCurrentItem("dynamic-format");return;
    }
    if(!sourceSeen){
        sourceSeen=true;source=info;
        if(controller.state()!=State::Preparing)return;
        const auto paths=runtime.pathsFor(info,backend);
        cacheHit=!paths.engine.isEmpty();
        // Both graphs use the interpreter pinned before mpv_create.
        if(qualify(info,{3840,2160,60.001}).enabled&&cacheHit&&!validate(paths,&error)){
            controller.bypassCurrentItem("runtime-missing");return;
        }
        controller.setRuntimePaths(paths);
    }
    if(preparing&&preparationFinished){completePreparation();return;}
    controller.onFormatChanged(info);
    if(preparing&&controller.state()!=State::Preparing)cancelPreparation();
    // The first poll may still be waiting for an asynchronous clock release.
    if(!preparing&&controller.state()==State::Preparing&&controller.diagnostics()["reason"]=="engine-preparing"){
        preparing=true;preparationFinished=false;runtime.prepare(info,serial);
    }
}
void RifePlaybackCoordinator::cancelPreparation(){
    runtime.cancel(serial);preparing=false;preparationFinished=false;
}
void RifePlaybackCoordinator::completePreparation(){
    preparing=false;preparationFinished=false;
    if(controller.state()!=State::Preparing)return;
    if(!preparationSucceeded){
        controller.bypassCurrentItem("engine-prepare-error");
        emit enginePrepared(serial,false,error);return;
    }
    const auto paths=runtime.pathsFor(source,backend); // Revalidate identity and bytes before attaching.
    if(paths.engine.isEmpty()||!validate(paths,&error)||!controller.setRuntimePaths(paths)){
        if(error.isEmpty())error=QStringLiteral("Prepared RIFE engine is unavailable");
        controller.bypassCurrentItem("runtime-missing");
        emit enginePrepared(serial,false,error);return;
    }
    controller.onFormatChanged(source);
    const bool attached=controller.ownsFilter();
    if(!attached&&error.isEmpty())error=QStringLiteral("Cannot attach prepared RIFE engine");
    emit enginePrepared(serial,attached,error);
}
void RifePlaybackCoordinator::onSeek(){if(inItem)controller.onSeek();}
void RifePlaybackCoordinator::onPlaybackSpeed(double speed){
    if(!inItem)return;
    if(!std::isfinite(speed)||std::abs(speed-1.)>1e-6)cancelPreparation();
    controller.onPlaybackSpeed(speed);
}
void RifePlaybackCoordinator::endItem(){
    if(inItem&&backend==Backend::RifeCpp&&controller.state()==State::Active)remember(0);
    cancelPreparation();++serial;inItem=false;sourceSeen=false;cacheHit=false;
    controller.stopOnEndFile();
}
}
