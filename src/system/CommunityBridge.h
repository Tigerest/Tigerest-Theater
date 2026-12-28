#pragma once
#include <QObject>
#include <QVariantMap>
#include <QNetworkAccessManager>
#include <QPointer>
#include <QTemporaryFile>
#include <QSet>
#include <QTimer>
#include <memory>

class CommunityBridge : public QObject
{
  Q_OBJECT
public:
  // Our public service; tests pass a plain HTTP origin served by a fixture.
  explicit CommunityBridge(QObject* parent = nullptr, const QString& origin = QStringLiteral("https://nas.tigerest.top:18446"));
  void request(const QString& id, const QVariantMap& request);
  void sourceAvatar(const QString& id, const QVariantMap& session);
  void cancel(const QString& id);
  QVariantMap credential(const QString& operation, const QString& key, const QString& value);
  bool setEmbySession(const QVariantMap& session);
  // Who has signed in to the comments, for the danmaku requests to our own service: the token (none: "") and until when it is
  // good, in ms since 1970. It is kept in a private file, and only that file's path goes on from here.
  void setUser(const QString& token, double until);
  QString userAuthFile() const;
  QString mappingAuthFile() const;
  QString authGeneration() const;
  static bool allowed(const QVariantMap& request, const QString& trustedServer);
  // Self-reported build details the comment, room and danmaku services record.
  static QVariantMap clientHeaders();
signals:
  void response(const QString& id, const QVariantMap& result);
  void mappingAuthChanged(const QString& path, const QString& generation);
  void userAuthChanged(const QString& path);
private:
  void refreshMappingAuth();
  void fetchSourceAvatar(const QString& id, const QVariantMap& session, bool image, qint64 deadline);
  const QString m_origin;
  QNetworkAccessManager m_network;
  QHash<QString,QPointer<QNetworkReply>> m_pending;
  QSet<QString> m_sourceIds;
  QString m_trustedServer;
  QVariantMap m_emby;
  int m_mappingCapabilitiesStatus = 0;
  QString m_mappingCapabilitiesRequest;
  QString m_rejectedEmbyToken;
  bool m_legacyAuth = false;
  std::unique_ptr<QTemporaryFile> m_authFile;
  std::unique_ptr<QTemporaryFile> m_userFile;
  QTimer m_userEnds;
  quint64 m_generation = 0;
};
