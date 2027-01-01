#pragma once
#include "RifeExtensionArchive.h"
#include <QList>
#include <QObject>
#include <QUrl>
#include <QVariantMap>
#include <QThread>
#include <memory>

class QLockFile;
namespace rife {
class RifeExtensionManager : public QObject {
    Q_OBJECT
public:
    // Native callers only: catalog and root are never supplied by webpage JS.
    RifeExtensionManager(QString root,QJsonObject catalog,QString appVersion,QObject* parent=nullptr,
                         std::function<QString()> gpuReportProvider={});
    ~RifeExtensionManager() override;
    void initialize();
    void importPackage(const QString& path);
    QString downloadPackageId(bool tensorRT) const;
    bool downloadMissingRifeCpp(bool enabledByUser=false);
    bool reinstall(const QString& key);
    void download(const QString& id);
    void cancel();
    void scheduleRemoval(const QString& versionKey);
    QVariantMap status() const;
    QVariantMap runtimePaths() const {return m_paths;}
    static QVariantMap packageSelection(const QJsonObject& catalog,const QString& appVersion,
                                       int deviceCount,int major,int minor);
    void setAvailableBytesForTest(qint64 bytes){m_availableBytes=bytes;}
    void setTrustedCertificateForTest(QByteArray certificate){m_testCertificate=std::move(certificate);}
    void setDownloadSourcesForTest(QList<QUrl> sources){m_testSources=std::move(sources);}
signals:
    void packageChanged();
    void statusChanged(const QVariantMap& status);
    void operationFinished(bool ok,const QString& error);
    void operationRejected(const QString& error);
private:
    struct OperationResult {
        bool ok=false;QString error;QVariantMap status,paths;
        QList<std::shared_ptr<QLockFile>> leases;
    };
    QString m_root,m_appVersion;
    QJsonObject m_catalog;
    QVariantMap m_status,m_paths;
    QThread* m_worker=nullptr;
    std::atomic_bool m_cancelled{false};
    qint64 m_availableBytes=-1;
    QByteArray m_testCertificate;
    QList<QUrl> m_testSources;
    std::function<QString()> m_gpuReportProvider;
    QList<std::shared_ptr<QLockFile>> m_leases;
    // Each manager has one immutable catalog for the lifetime of the client.
    bool m_skipAutomaticDownload=false;
    QString m_architecture="full";
    void start(const QString& state,std::function<OperationResult()> work,const QString& id={});
    void publish(const QVariantMap& status);
    void startDownload(const QString& id,const QString& repairKey={});
    OperationResult install(const QString& path,const QString& repairKey={});
    OperationResult leasePackage(const QJsonObject& item);
    OperationResult loadVersion(const QJsonObject& entry,const QString& gpuArchitecture);
    OperationResult loadActive(const QString& gpuArchitecture);
    static QVariantMap packageSelectionForArchitecture(const QJsonObject& catalog,const QString& appVersion,
                                                       const QString& architecture);
    OperationResult removeVersion(const QString& versionKey);
    RifeExtensionArchive::Options archiveOptions();
};
}
