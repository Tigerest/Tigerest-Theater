#include "RifeExtensionManager.h"
#include "RifeExtensionDownload.h"
#include "RifeGpuArchitecture.h"
#include <QCryptographicHash>
#include <QDebug>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QLockFile>
#include <QRegularExpression>
#include <QSaveFile>
#include <QStorageInfo>
#include <QProcess>
#include <QTemporaryDir>
#include <QUuid>
#include <algorithm>
#ifdef Q_OS_WIN
#include <windows.h>
#endif

namespace rife {
namespace {
QString deviceCapabilityReport() {
#ifdef Q_OS_WIN
    // Keep vendor driver initialization/teardown out of the player process.
    // Never search PATH, download a detector or start a shell. An absent tool,
    // unsupported query, timeout or ambiguous report uses the full package.
    wchar_t directory[MAX_PATH];const auto length=GetSystemDirectoryW(directory,MAX_PATH);
    if(!length||length>=MAX_PATH)return {};
    const auto tool=QString::fromWCharArray(directory)+"/nvidia-smi.exe";
    if(!QFileInfo(tool).isFile())return {};
    QProcess process;
    process.setCreateProcessArgumentsModifier([](QProcess::CreateProcessArguments* args){args->flags|=CREATE_NO_WINDOW;});
    process.start(tool,{"--query-gpu=compute_cap","--format=csv,noheader,nounits"});
    if(!process.waitForStarted(1000)||!process.waitForFinished(3000)) {
        process.kill();process.waitForFinished(1000);return {};
    }
    if(process.exitStatus()!=QProcess::NormalExit||process.exitCode()!=0||!process.readAllStandardError().isEmpty())return {};
    return QString::fromUtf8(process.readAllStandardOutput());
#else
    return {};
#endif
}
QString versionKey(const QJsonObject& item){return item["id"].toString()+"-"+item["version"].toString()+"-"+item["sha256"].toString().left(16);}
QString verificationError(const QJsonObject& item,const QString& detail) {
    const auto engine=RifeExtensionArchive::isRifeCpp(item)?QStringLiteral("rife.cpp"):QStringLiteral("TensorRT");
    qWarning().noquote()<<engine<<detail;
    return QStringLiteral("%1 扩展核验失败，请移除后重新安装。").arg(engine);
}
QString rifeCppPlugin(const QJsonObject& item) {
    for(const auto& value:item["files"].toArray()) {
        const auto path=value.toObject()["path"].toString();
        if(path.endsWith("/rifecpp.dll"))return path;
    }
    return "rifecpp.dll";
}
bool keyValid(const QString& key){static const QRegularExpression pattern("^[a-z0-9][a-z0-9-]{0,63}-[0-9]+\\.[0-9]+\\.[0-9]+-[0-9a-f]{16}$");return key.size()<=120&&pattern.match(key).hasMatch();}
bool plain(const QString& path) {
    QString current=QDir::cleanPath(QFileInfo(path).absoluteFilePath());
    for(;;){QFileInfo info(current);if(info.isSymLink()||info.isJunction())return false;const auto parent=info.absolutePath();if(parent==current)return true;current=parent;}
}
// Previous entries remain trusted for installed files only. Downloads and
// imports always select from the current packages.
QJsonObject listedVersion(const QJsonObject& catalog,const QString& key) {
    for(const auto& group:{"packages","previousPackages"})
        for(const auto& value:catalog[group].toArray())if(versionKey(value.toObject())==key)return value.toObject();
    return {};
}
QVariantList installedPackages(const QString& root,const QJsonObject& catalog,const QJsonArray& pending) {
    QVariantList installed;
    const auto previous=catalog["previousPackages"].toArray();
    for(const auto& key:QDir(root+"/versions").entryList(QDir::Dirs|QDir::NoDotAndDotDot|QDir::NoSymLinks)) {
        if(!keyValid(key)||pending.contains(key)||!plain(root+"/versions/"+key))continue;
        const auto item=listedVersion(catalog,key);
        if(item.isEmpty())continue;
        installed.append(QVariantMap{{"versionKey",key},{"id",item["id"].toString()},{"version",item["version"].toString()},
            {"engine",RifeExtensionArchive::isRifeCpp(item)?"rife.cpp":"TensorRT"},
            {"unpackedSize",item["unpackedSize"].toDouble()},{"updateAvailable",previous.contains(item)}});
    }
    return installed;
}
bool ensureRoot(const QString& root) {
    if(!plain(root)||!QDir().mkpath(root))return false;
    for(const auto& child:{"versions","leases","staging","verification"})if(!plain(root+"/"+child)||!QDir().mkpath(root+"/"+child))return false;
    return true;
}
QJsonObject readRecord(const QString& path) {
    QFile file(path);if(!plain(path)||!file.open(QIODevice::ReadOnly)||file.size()>256*1024)return {};
    return QJsonDocument::fromJson(file.readAll()).object();
}
bool saveRecord(const QString& path,const QJsonObject& value) {
    if(!plain(path))return false;
    QSaveFile file(path);file.setDirectWriteFallback(false);
    const auto bytes=QJsonDocument(value).toJson();
    return file.open(QIODevice::WriteOnly)&&file.write(bytes)==bytes.size()&&file.commit();
}
bool clearRifeCppRemoval(const QString& root){
    const auto marker=root+"/rife-cpp.json";
    return !QFileInfo::exists(marker)||(plain(marker)&&QFile::remove(marker));
}
bool versionInUse(const QString& root,const QString& key) {
    const auto path=root+"/leases/"+key;
    if(!plain(path))return true;
    const QDir leases(path);
    for(const auto& name:leases.entryList(QDir::Files|QDir::Hidden|QDir::System)) {
        if(!name.endsWith(".lock")||!plain(path+"/"+name))return true;
        QLockFile lock(path+"/"+name);lock.setStaleLockTime(0);
        if(!lock.tryLock(0))return true;
        lock.unlock();
    }
    return false;
}
bool removeOwnedVersion(const QString& root,const QString& key) {
    if(!keyValid(key)||!plain(root+"/versions/"+key))return false;
    const auto parent=QFileInfo(root+"/versions").canonicalFilePath();
    const auto target=QFileInfo(root+"/versions/"+key).canonicalFilePath();
    if(target.isEmpty())return !QFileInfo::exists(root+"/versions/"+key);
    if(QFileInfo(target).absolutePath()!=parent)return false;
    // The resolved absolute directory is an immediate, validated child of our
    // versions directory. Qt removes symlinks as links rather than following them.
    return QDir(target).removeRecursively();
}
}

RifeExtensionManager::RifeExtensionManager(QString root,QJsonObject catalog,QString appVersion,QObject* parent,
                                         std::function<QString()> gpuReportProvider)
    :QObject(parent),m_root(QDir::cleanPath(QFileInfo(root).absoluteFilePath())),m_appVersion(std::move(appVersion)),
     m_catalog(std::move(catalog)),m_gpuReportProvider(std::move(gpuReportProvider))
{
    m_status={{"state","notInstalled"},{"busy",false},{"restartRequired",false}};
    const auto selection=packageSelection(m_catalog,m_appVersion,0,0,0);
    for(auto it=selection.cbegin();it!=selection.cend();++it)m_status[it.key()]=it.value();
}
QVariantMap RifeExtensionManager::packageSelection(const QJsonObject& catalog,const QString& appVersion,
                                                 int deviceCount,int major,int minor) {
    return packageSelectionForArchitecture(catalog,appVersion,gpuPackageArchitecture(deviceCount,major,minor));
}
QVariantMap RifeExtensionManager::packageSelectionForArchitecture(const QJsonObject& catalog,const QString& appVersion,
                                                                const QString& architecture) {
    QVariantList packages;
    for(const auto& value:catalog["packages"].toArray()) {
        const auto item=value.toObject();QString error;
        const auto validated=RifeExtensionArchive::catalogPackage(catalog,item["id"].toString(),appVersion,&error);
        const auto target=validated["gpuArchitecture"].toString("full");
        if(error.isEmpty()&&(target=="full"||target==architecture))packages.append(QVariantMap{
            {"id",validated["id"].toString()},{"version",validated["version"].toString()},{"gpuArchitecture",target},
            {"engine",RifeExtensionArchive::isRifeCpp(validated)?"rife.cpp":"TensorRT"},
            {"downloadSize",validated["downloadSize"].toDouble()},{"unpackedSize",validated["unpackedSize"].toDouble()},
            {"downloadAvailable",!validated["url"].toString().isEmpty()}});
    }
    std::stable_sort(packages.begin(),packages.end(),[&](const QVariant& a,const QVariant& b){
        const auto left=a.toMap(),right=b.toMap();
        if(left["engine"]!=right["engine"])return left["engine"]=="rife.cpp";
        if(left["downloadAvailable"]!=right["downloadAvailable"])return left["downloadAvailable"].toBool();
        return left["gpuArchitecture"]==architecture&&right["gpuArchitecture"]!=architecture;
    });
    return {{"packages",packages},{"gpuArchitecture",architecture},
            {"recommendedPackageId",packages.isEmpty()?QString():packages.front().toMap()["id"].toString()}};
}
RifeExtensionManager::~RifeExtensionManager(){cancel();if(m_worker)m_worker->wait();}
QVariantMap RifeExtensionManager::status() const {
    auto status=m_status;
    if(!status.value("damagedRifeCpp").toBool())return status;
    auto packages=status["installedPackages"].toList();
    for(auto& value:packages){
        auto item=value.toMap();
        if(item["versionKey"]!=status["rifeCppVersionKey"])continue;
        for(const auto& candidate:m_status["packages"].toList()){
            const auto package=candidate.toMap();
            if(package["id"]==item["id"]&&package["downloadAvailable"].toBool())item["canReinstall"]=true;
        }
        value=item;
    }
    status["installedPackages"]=packages;
    return status;
}
void RifeExtensionManager::publish(const QVariantMap& changes){m_status.insert(changes);emit statusChanged(status());}
void RifeExtensionManager::cancel(){m_cancelled.store(true,std::memory_order_relaxed);}
void RifeExtensionManager::start(const QString& state,std::function<OperationResult()> work,const QString& id) {
    Q_ASSERT(QThread::currentThread()==thread());
    if(m_worker){emit operationRejected("An extension operation is already running");return;}
    m_cancelled=false;
    auto result=std::make_shared<OperationResult>();
    auto* worker=QThread::create([result,work=std::move(work)]{*result=work();});
    m_worker=worker;worker->setParent(this);
    connect(worker,&QThread::finished,this,[this,worker,result,state]{
        if(result->status.contains("gpuArchitecture"))m_architecture=result->status["gpuArchitecture"].toString();
        if(result->ok){
            m_leases.append(result->leases);
            m_paths.insert(result->paths);
        }
        if(m_status["restartRequired"].toBool()&&state=="downloading"&&result->ok)
            result->status["restartRequired"]=true;
        auto finalStatus=result->status;
        if(!result->ok){
            qWarning().noquote()<<"RIFE extension"<<state<<result->error;
            finalStatus["state"]=m_cancelled?"cancelled":"error";
            finalStatus["error"]=result->error;
        }
        finalStatus["busy"]=false;
        finalStatus["downloadingPackageId"]="";
        if(result->ok&&state!="checking")emit packageChanged();
        m_worker=nullptr;worker->deleteLater();
        publish(finalStatus); // A direct slot may start the next operation here.
        // No state writes after the final publish: reentrant work owns it now.
        emit operationFinished(result->ok,result->error);
    });
    publish({{"state",state},{"busy",true},{"error",""},{"doneBytes",0},{"totalBytes",0},{"downloadingPackageId",id}});
    worker->start();
}
RifeExtensionArchive::Options RifeExtensionManager::archiveOptions() {
    RifeExtensionArchive::Options options;options.cancelled=&m_cancelled;
    if(m_availableBytes>=0)options.availableBytes=[n=m_availableBytes](const QString&){return n;};
    options.progress=[this](qint64 done,qint64 total){QMetaObject::invokeMethod(this,[this,done,total]{if(m_worker)publish({{"doneBytes",done},{"totalBytes",total}});},Qt::QueuedConnection);};
    return options;
}
void RifeExtensionManager::initialize(){
    if(m_worker){emit operationRejected("An extension operation is already running");return;}
    if(!m_leases.isEmpty()){emit operationRejected("Runtime is already in use; restart before changing it");return;}
    start("checking",[this]{
        // The runtime strips CUDA overrides, so an override in this process
        // makes its device identity uncertain even if a query reports one GPU.
        const auto architecture=(qEnvironmentVariableIsSet("CUDA_VISIBLE_DEVICES")||qEnvironmentVariableIsSet("CUDA_DEVICE_ORDER"))
            ?QStringLiteral("full"):gpuPackageArchitectureFromReport(m_gpuReportProvider?m_gpuReportProvider():deviceCapabilityReport());
        auto result=loadActive(architecture);
        const auto selection=packageSelectionForArchitecture(m_catalog,m_appVersion,architecture);
        for(auto it=selection.cbegin();it!=selection.cend();++it)result.status[it.key()]=it.value();
        return result;
    });
}
void RifeExtensionManager::importPackage(const QString& path){start("installing",[this,path]{return install(path);});}
QString RifeExtensionManager::downloadPackageId(bool tensorRT) const {
    const QString engine=tensorRT?"TensorRT":"rife.cpp";
    QString candidate;
    for(const auto& value:m_status["packages"].toList()){
        const auto package=value.toMap();
        if(package["engine"]!=engine)continue;
        for(const auto& installed:m_status["installedPackages"].toList()){
            const auto item=installed.toMap();
            if(item["id"]==package["id"]&&!item["updateAvailable"].toBool())return {};
        }
        if(candidate.isEmpty()&&package["downloadAvailable"].toBool())candidate=package["id"].toString();
    }
    return candidate;
}
bool RifeExtensionManager::reinstall(const QString& key){
    if(m_worker||m_paths.contains("rifeCpp"))return false;
    for(const auto& value:status()["installedPackages"].toList()){
        const auto item=value.toMap();
        if(item["versionKey"]==key&&item["canReinstall"].toBool()){
            startDownload(item["id"].toString(),key);
            return true;
        }
    }
    return false;
}
bool RifeExtensionManager::downloadMissingRifeCpp(bool enabledByUser){
    if(m_worker)return false;
    if(m_status.value("rifeCppRemoved").toBool()){
        if(!enabledByUser)return false;
    } else if(m_skipAutomaticDownload||m_paths.contains("rifeCpp"))return false;
    const auto id=downloadPackageId(false);
    if(id.isEmpty())return false;
    download(id);
    return true;
}
void RifeExtensionManager::download(const QString& id){
    if(!m_worker&&!id.isEmpty()&&id==downloadPackageId(false))m_skipAutomaticDownload=true;
    startDownload(id);
}
void RifeExtensionManager::startDownload(const QString& id,const QString& repairKey){
    start("downloading",[this,id,repairKey]{
        OperationResult result;QString error;
        const auto item=RifeExtensionArchive::catalogPackage(m_catalog,id,m_appVersion,&error);
        if(!error.isEmpty()){result.error=error;return result;}
        if(!ensureRoot(m_root)){result.error="Cannot create private extension root";return result;}
        if(RifeExtensionArchive::isRifeCpp(item)){
            if(!clearRifeCppRemoval(m_root)){result.error="Cannot clear rife.cpp removal";return result;}
            result.status["rifeCppRemoved"]=false;
        }
        const auto path=RifeExtensionDownload::fetch(item,m_root+"/downloads",archiveOptions(),m_testCertificate,&error,m_testSources);
        if(path.isEmpty()){result.error=error;return result;}
        QMetaObject::invokeMethod(this,[this]{publish({{"state","installing"},{"doneBytes",0}});},Qt::QueuedConnection);
        auto installed=install(path,repairKey);
        installed.status.insert(result.status);
        return installed;
    },id);
}
void RifeExtensionManager::scheduleRemoval(const QString& key){
    start("removing",[this,key,state=m_status["state"],error=m_status["error"]]{
        auto result=removeVersion(key);
        if(result.ok&&!result.status.contains("state")){result.status["state"]=state;result.status["error"]=error;}
        return result;
    });
}

RifeExtensionManager::OperationResult RifeExtensionManager::install(const QString& path,const QString& repairKey) {
    OperationResult result;auto fail=[&](const QString& text){result.error=text;return result;};
    if(!ensureRoot(m_root))return fail("Cannot create private extension root");
    QLockFile lock(m_root+"/install.lock");lock.setStaleLockTime(0);
    if(!plain(lock.fileName())||!lock.tryLock(0))return fail("Another process is managing the extension");
    if(m_cancelled)return fail("Extension operation cancelled");
    QFile archive(path);if(!archive.open(QIODevice::ReadOnly))return fail("Cannot read extension package");
    QCryptographicHash digest(QCryptographicHash::Sha256);
    while(!archive.atEnd()){if(m_cancelled)return fail("Extension operation cancelled");const auto bytes=archive.read(1024*1024);if(bytes.isEmpty())return fail("Cannot hash extension package");digest.addData(bytes);}
    const auto hash=QString::fromLatin1(digest.result().toHex());QJsonObject item;int matches=0;
    for(const auto& value:m_catalog["packages"].toArray()) {
        const auto candidate=value.toObject();QString error;
        if(candidate["sha256"]==hash&&candidate["downloadSize"].toDouble()==archive.size()) {
            const auto validated=RifeExtensionArchive::catalogPackage(m_catalog,candidate["id"].toString(),m_appVersion,&error);
            if(!error.isEmpty())return fail(error);
            item=validated;++matches;
        }
    }
    if(matches!=1)return fail("Extension package is not uniquely listed in the trusted catalog");
    const auto freeBytes=m_availableBytes>=0?m_availableBytes:QStorageInfo(m_root).bytesAvailable();
    if(freeBytes<item["unpackedSize"].toDouble()+256*1024*1024)return fail("Insufficient disk space for extension staging");
    const auto key=versionKey(item);if(!keyValid(key))return fail("Invalid installed version key");
    const auto destination=m_root+"/versions/"+key;
    auto options=archiveOptions();
    const bool exists=QFileInfo::exists(destination);
    bool replace=false;
    if(exists) {
        const auto verified=RifeExtensionArchive::verifyInstalled(destination,item,options);
        if(m_cancelled)return fail("Extension operation cancelled");
        if(!verified.ok){
            if(repairKey!=key)return fail(verificationError(item,verified.error));
            replace=true;
        }
    }
    if(!exists||replace){
        QTemporaryDir stage(m_root+"/staging/install-XXXXXX");if(!stage.isValid())return fail("Cannot create extension staging directory");
        const auto extracted=RifeExtensionArchive::extract(path,item,stage.path(),options);
        if(!extracted.ok)return fail(extracted.error);
        const auto payload=RifeExtensionArchive::isRifeCpp(item)?QStringList{rifeCppPlugin(item)}
            :QStringList{"runtime/runtime.json","playback/interpolate_trt.vpy","playback/trt_pipeline.py","playback/tigerest-rife-vs.dll"};
        for(const auto& required:payload)if(!QFileInfo(stage.path()+"/"+required).isFile())return fail("Missing required extension payload");
        if(m_cancelled)return fail("Extension operation cancelled");
        if(replace&&(versionInUse(m_root,key)||!removeOwnedVersion(m_root,key)))return fail("Cannot replace damaged extension");
        if(!plain(destination)||!QDir().rename(stage.path(),destination))return fail("Cannot atomically publish extension version");
        stage.setAutoRemove(false);
    }
    if(m_cancelled)return fail("Extension operation cancelled");
    // Reinstallation revokes an earlier scheduled removal before activating.
    // Startup also protects the active key if an earlier process was interrupted.
    const auto pendingRecord=readRecord(m_root+"/pending-removals.json");
    const auto oldPending=pendingRecord["versions"].toArray();QJsonArray pending;
    for(const auto& value:oldPending)if(value.toString()!=key)pending.append(value);
    // Let startup remove replaced versions after the last player releases its lease.
    for(const auto& value:m_catalog["previousPackages"].toArray()) {
        const auto old=value.toObject();const auto oldKey=versionKey(old);
        if(old["id"]==item["id"]&&keyValid(oldKey)&&oldKey!=key&&!pending.contains(oldKey)&&
           QFileInfo(m_root+"/versions/"+oldKey).isDir())pending.append(oldKey);
    }
    if(pending!=oldPending&&!saveRecord(m_root+"/pending-removals.json",{{"schemaVersion",1},{"versions",pending}}))return fail("Cannot update pending removals");
    if(m_cancelled)return fail("Extension operation cancelled");
    const QJsonObject record{{"schemaVersion",1},{"id",item["id"]},{"sha256",item["sha256"]},{"versionKey",key}};
    if(!saveRecord(m_root+"/active.json",record))return fail("Cannot atomically activate extension");
    const bool cpp=RifeExtensionArchive::isRifeCpp(item);
    const auto current=m_paths.value(cpp?"rifeCppVersionKey":"tensorRtVersionKey").toString();
    const auto architecture=item["gpuArchitecture"].toString("full");
    const bool restart=(!current.isEmpty()&&current!=key)||(architecture!="full"&&architecture!=m_architecture);
    // The archive was verified during extraction. Lease before releasing install.lock.
    if(current.isEmpty()&&!restart){
        result=leasePackage(item);
        if(!result.ok)return result;
    }
    result.ok=true;result.status.insert(QVariantMap{{"state",restart?"restartRequired":"ready"},{"restartRequired",restart},
        {"removalPending",false},{"installedPackages",installedPackages(m_root,m_catalog,pending)},{"error",""}});
    if(cpp){
        result.status["rifeCppRemoved"]=result.status["damagedRifeCpp"]=false;
        if(!clearRifeCppRemoval(m_root))qWarning()<<"Cannot clear rife.cpp removal";
    }
    result.status["installedVersion"]=cpp?key:m_paths.value("rifeCppVersionKey",key);
    return result;
}

RifeExtensionManager::OperationResult RifeExtensionManager::loadActive(const QString& gpuArchitecture) {
    OperationResult result;auto fail=[&](const QString& text){result.error=text;return result;};
    if(!ensureRoot(m_root))return fail("Cannot create private extension root");
    QLockFile lock(m_root+"/install.lock");lock.setStaleLockTime(0);
    if(!plain(lock.fileName())||!lock.tryLock(0))return fail("Another process is managing the extension");
    if(m_cancelled)return fail("Extension operation cancelled");
    const auto active=readRecord(m_root+"/active.json");
    const auto pending=readRecord(m_root+"/pending-removals.json");QJsonArray retained;
    for(const auto& value:pending["versions"].toArray()) {
        if(m_cancelled)return fail("Extension operation cancelled");
        const auto key=value.toString();
        if(!keyValid(key))return fail("Invalid pending installed version");
        if(key==active["versionKey"].toString())continue;
        if(listedVersion(m_catalog,key).isEmpty()){retained.append(key);continue;}
        if(versionInUse(m_root,key)||!removeOwnedVersion(m_root,key))retained.append(key);
    }
    if(!pending.isEmpty()&&!saveRecord(m_root+"/pending-removals.json",{{"schemaVersion",1},{"versions",retained}}))return fail("Cannot update pending removals");
    result.status={{"installedPackages",installedPackages(m_root,m_catalog,retained)},{"state","notInstalled"},{"restartRequired",false}};
    if(QFileInfo::exists(m_root+"/rife-cpp.json")){
        result.status["rifeCppRemoved"]=true;
        for(const auto& value:result.status["installedPackages"].toList())
            if(value.toMap()["engine"]=="rife.cpp")result.status["rifeCppRemoved"]=false;
    }
    if(!QFileInfo::exists(m_root+"/active.json")){result.ok=true;return result;}
    const auto key=active["versionKey"].toString();
    const auto entry=listedVersion(m_catalog,key);
    if(active["schemaVersion"]!=1||!keyValid(key)||entry.isEmpty()||active["id"]!=entry["id"]||active["sha256"]!=entry["sha256"])
        return fail("Active extension record differs from trusted catalog");
    // Older installations recorded only the last package. Verify each engine
    // independently so a broken plugin never prevents loading the fallback.
    result.status["installedVersion"]=key;
    QStringList keys{key};
    for(const auto& value:result.status["installedPackages"].toList()){
        const auto candidate=value.toMap()["versionKey"].toString();
        if(candidate!=key)keys.append(candidate);
    }
    QString failure;
    for(const auto& candidate:keys){
        const auto item=listedVersion(m_catalog,candidate);
        const bool cpp=RifeExtensionArchive::isRifeCpp(item);
        const auto name=cpp?"rifeCpp":"runtime";
        if(result.paths.contains(name))continue;
        if(cpp)result.status["rifeCppVersionKey"]=candidate;
        auto loaded=loadVersion(item,gpuArchitecture);
        if(m_cancelled)return fail("Extension operation cancelled");
        if(!loaded.ok){
            if(cpp)result.status["damagedRifeCpp"]=loaded.status.value("damagedRifeCpp",false);
            if(failure.isEmpty())failure=loaded.error;
            result.status[cpp?"rifeCppError":"tensorRtError"]=loaded.error;
            continue;
        }
        if(loaded.paths.isEmpty()){result.status["state"]="updateRequired";continue;}
        result.leases.append(loaded.leases);
        result.paths.insert(loaded.paths);
        result.status.insert(loaded.status);
    }
    if(result.paths.isEmpty()&&!failure.isEmpty())return fail(failure);
    if(!result.paths.isEmpty()){
        const auto preferred=result.paths.value("rifeCppVersionKey",result.paths.value("tensorRtVersionKey"));
        result.status["state"]="ready";
        result.paths["versionKey"]=result.status["installedVersion"]=preferred;
    }
    result.ok=true;return result;
}

RifeExtensionManager::OperationResult RifeExtensionManager::loadVersion(const QJsonObject& entry,const QString& gpuArchitecture) {
    OperationResult result;auto fail=[&](const QString& text){result.error=text;return result;};
    const auto key=versionKey(entry);
    const bool previous=m_catalog["previousPackages"].toArray().contains(entry);
    auto catalog=m_catalog;
    if(previous)catalog["packages"]=QJsonArray{entry};
    QString error;
    const auto item=RifeExtensionArchive::catalogPackage(catalog,entry["id"].toString(),m_appVersion,&error);
    if(!error.isEmpty()) {
        if(previous){result.ok=true;result.status["state"]="updateRequired";return result;}
        return fail(error);
    }
    const auto requiredArchitecture=item["gpuArchitecture"].toString("full");
    if(requiredArchitecture!="full"&&requiredArchitecture!=gpuArchitecture)
        return fail(QStringLiteral("Installed RIFE extension (%1) does not match a verified single GPU. Install the matching extension or the full offline package.").arg(requiredArchitecture));
    const auto root=m_root+"/versions/"+key;
    auto options=archiveOptions();options.verificationCachePath=m_root+"/verification/"+key+".bin";
    const auto verified=RifeExtensionArchive::verifyInstalled(root,item,options);
    if(!verified.ok){
        if(m_cancelled)return fail(verified.error);
        if(RifeExtensionArchive::isRifeCpp(item))result.status["damagedRifeCpp"]=true;
        return fail(verificationError(item,verified.error));
    }
    if(m_cancelled)return fail("Extension operation cancelled");
    result=leasePackage(item);
    result.status["verificationHashedBytes"]=verified.hashedBytes;
    result.status["verificationCachedFiles"]=verified.cachedFiles;return result;
}

RifeExtensionManager::OperationResult RifeExtensionManager::leasePackage(const QJsonObject& item) {
    OperationResult result;auto fail=[&](const QString& text){result.error=text;return result;};
    const auto key=versionKey(item);
    const auto root=m_root+"/versions/"+key;
    const auto leaseDirectory=m_root+"/leases/"+key;
    if(!plain(leaseDirectory)||!QDir().mkpath(leaseDirectory))return fail("Cannot create extension use lease");
    auto lease=std::make_shared<QLockFile>(leaseDirectory+"/"+QUuid::createUuid().toString(QUuid::Id128)+".lock");lease->setStaleLockTime(0);
    if(!lease->tryLock(0))return fail("Cannot acquire extension use lease");
    result.leases.append(lease);
    if(RifeExtensionArchive::isRifeCpp(item))result.paths={{"rifeCpp",root+"/"+rifeCppPlugin(item)},{"versionKey",key}};
    else result.paths={{"runtime",root+"/runtime"},{"monitor",root+"/playback/tigerest-rife-vs.dll"},{"script",root+"/playback/interpolate_trt.vpy"},{"versionKey",key}};
    const bool cpp=RifeExtensionArchive::isRifeCpp(item);
    const auto version=cpp?"rifeCppVersionKey":"tensorRtVersionKey";
    result.paths[version]=result.status[version]=key;
    result.status[cpp?"rifeCppError":"tensorRtError"]="";
    if(!cpp)result.paths["versionKey"]=m_paths.value("rifeCppVersionKey",key);
    result.ok=true;return result;
}

RifeExtensionManager::OperationResult RifeExtensionManager::removeVersion(const QString& key) {
    OperationResult result;auto fail=[&](const QString& text){result.error=text;return result;};
    if(!keyValid(key)||!ensureRoot(m_root))return fail("Invalid installed version for removal");
    const auto removed=listedVersion(m_catalog,key);
    if(removed.isEmpty()||!QFileInfo(m_root+"/versions/"+key).isDir()||!plain(m_root+"/versions/"+key))return fail("Unknown installed version for removal");
    QLockFile lock(m_root+"/install.lock");lock.setStaleLockTime(0);
    if(!plain(lock.fileName())||!lock.tryLock(0))return fail("Another process is managing the extension");
    if(m_cancelled)return fail("Extension operation cancelled");
    auto pending=readRecord(m_root+"/pending-removals.json")["versions"].toArray();
    if(!pending.contains(key))pending.append(key);
    if(!saveRecord(m_root+"/pending-removals.json",{{"schemaVersion",1},{"versions",pending}}))return fail("Cannot schedule extension removal");
    const auto active=readRecord(m_root+"/active.json");
    const auto remaining=installedPackages(m_root,m_catalog,pending);
    if(active["versionKey"]==key){
        if(remaining.isEmpty()){
            if(!plain(m_root+"/active.json")||!QFile::remove(m_root+"/active.json"))return fail("Cannot deactivate extension for removal");
        } else {
            const auto next=remaining.first().toMap()["versionKey"].toString();
            const auto item=listedVersion(m_catalog,next);
            if(!saveRecord(m_root+"/active.json",{{"schemaVersion",1},{"id",item["id"]},{"sha256",item["sha256"]},{"versionKey",next}}))
                return fail("Cannot activate remaining extension");
        }
    }
    const auto inUse=versionInUse(m_root,key);
    if(!inUse&&!removeOwnedVersion(m_root,key))return fail("Cannot remove installed extension version");
    if(remaining.isEmpty())
        result.status={{"state",inUse?"restartRequired":"notInstalled"},{"installedVersion",""},{"error",""}};
    else result.status["installedVersion"]=remaining.first().toMap()["versionKey"];
    result.status["restartRequired"]=result.status["removalPending"]=inUse;
    result.status["installedPackages"]=remaining;
    const bool cpp=RifeExtensionArchive::isRifeCpp(removed);
    if(cpp){
        if(!saveRecord(m_root+"/rife-cpp.json",{{"removed",true}}))return fail("Cannot record rife.cpp removal");
        result.status["rifeCppRemoved"]=true;
        result.status["damagedRifeCpp"]=false;
    }
    result.status[cpp?"rifeCppError":"tensorRtError"]="";
    if(!inUse)result.status[cpp?"rifeCppVersionKey":"tensorRtVersionKey"]="";
    result.ok=true;return result;
}
}
