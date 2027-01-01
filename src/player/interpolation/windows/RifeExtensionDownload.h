#pragma once
#include "RifeExtensionArchive.h"
#include <QByteArray>
#include <QList>
#include <QUrl>
namespace rife {
class RifeExtensionDownload {
public:
    // Returns a hash-verified local archive. Independent network session, no
    // application/server authentication state. Try the accelerators and the
    // original URL before the catalog's optional siteUrl.
    static QString fetch(const QJsonObject& item,const QString& downloadRoot,
        const RifeExtensionArchive::Options& options,const QByteArray& testCertificate,QString* error,
        const QList<QUrl>& testSources={});
};
}
