#pragma once
#include "RifeRuntimeManager.h"
#include <QObject>
namespace rife {
class RifePlaybackCoordinator : public QObject {
    Q_OBJECT
public:
    using ValidateRuntime=std::function<bool(const RuntimePaths&,QString*)>;
    RifePlaybackCoordinator(RifeRuntimeManager& runtime,FrameInterpolationController& controller,
                            ValidateRuntime validate={},QObject* parent=nullptr);
    ~RifePlaybackCoordinator() override;
    void setEnginePreference(bool tensorRT,const QString& identity,const QString& history,bool loadFailed);
    void setTensorRTDownloadAvailable(bool available){controller.setTensorRTDownloadAvailable(available);}
    void beginItem(bool enabled,bool systemConfig,double speed,bool recovery=false);
    bool failedAtEnd();
    bool rifeCppStopped()const{return failures>=2;}
    void clearFailures();
    bool rifeCppFailed()const{
        return loadFailed||(failures>0&&(!inItem||backend!=Backend::RifeCpp));
    }
    void onFormatChanged(const SourceInfo& source);
    void onSeek();
    void onPlaybackSpeed(double speed);
    void endItem();
    quint64 generation()const{return serial;}
    QString activationError()const{return error;}
    bool engineCacheHitForItem()const{return cacheHit;}
    bool preparingEngine()const{return preparing&&!preparationFinished;}
signals:
    void enginePrepared(quint64 generation,bool ready,const QString& error);
private:
    RifeRuntimeManager& runtime;
    FrameInterpolationController& controller;
    ValidateRuntime validate;
    quint64 serial=0;
    bool inItem=false,sourceSeen=false,cacheHit=false;
    bool preparing=false,preparationFinished=false,preparationSucceeded=false;
    SourceInfo source;
    QString error,identity,history;
    Backend backend=Backend::RifeCpp;
    bool explicitTensorRT=false,loadFailed=false;
    int failures=0;
    void remember(int count);
    RuntimePaths selectEngine(bool failed);
    void cancelPreparation();
    void completePreparation();
};
}
