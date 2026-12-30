#include "AddressWorld.h"

#include <QDateTime>
#include <QHostAddress>
#include <QHostInfo>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QNetworkInterface>
#include <QNetworkProxy>
#include <QNetworkRequest>
#include <QSslSocket>
#include <QThread>
#include <QTimer>

#ifdef Q_OS_WIN
#include <qt_windows.h>
#endif

using namespace AddressRules;

namespace
{
// A lookup and the question for the proxy cannot be broken off and may take ten seconds. A thread of
// its own is left behind when the client closes meanwhile; a pool would wait for it.
template <typename Work, typename Done>
void onThread(QObject* context, Work work, Done done)
{
  auto result = std::make_shared<decltype(work())>();
  QThread* thread = QThread::create([work, result] { *result = work(); });
  QObject::connect(thread, &QThread::finished, context, [result, done] { done(*result); });
  QObject::connect(thread, &QThread::finished, thread, &QObject::deleteLater);
  thread->start();
}
}

bool SystemAddressWorld::offline() const
{
  for (const QNetworkInterface& card : QNetworkInterface::allInterfaces())
  {
    const auto flags = card.flags();
    if (!(flags & QNetworkInterface::IsUp) || !(flags & QNetworkInterface::IsRunning) || (flags & QNetworkInterface::IsLoopBack)) continue;
    for (const QNetworkAddressEntry& entry : card.addressEntries())
      if (!entry.ip().isLinkLocal() && !entry.ip().isLoopback()) return false;
  }
  return true;
}

void SystemAddressWorld::viaProxy(const QUrl& base, std::function<void(bool)> done)
{
  onThread(&m_owner, [base] {
    const auto ways = QNetworkProxyFactory::systemProxyForQuery(QNetworkProxyQuery(base));
    return !ways.isEmpty() && ways.first().type() != QNetworkProxy::NoProxy && ways.first().type() != QNetworkProxy::DefaultProxy;
  }, done);
}

void SystemAddressWorld::lookUp(const QString& name, std::function<void(const QStringList&)> done)
{
  // fromName() does not read Qt's own copy, and puts the new answer there.
  onThread(&m_owner, [name] {
    QStringList found;
    const auto addresses = QHostInfo::fromName(name).addresses();
    for (const QHostAddress& address : addresses) found.append(address.toString());
    return found;
  }, done);
}

bool SystemAddressWorld::asksAgain() const
{
#ifdef Q_OS_WIN
  return true;
#else
  return false;
#endif
}

void SystemAddressWorld::drop(const QString& name)
{
#ifdef Q_OS_WIN
  // Not documented, so it is looked for: without it the entry stays for as long as it is valid.
  using Drop = BOOL(WINAPI*)(PCWSTR);
  static const auto drop = [] {
    const HMODULE library = LoadLibraryExW(L"dnsapi.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
    return library ? reinterpret_cast<Drop>(reinterpret_cast<void*>(GetProcAddress(library, "DnsFlushResolverCacheEntry_W"))) : nullptr;
  }();
  if (drop) drop(reinterpret_cast<PCWSTR>(name.utf16()));
#else
  Q_UNUSED(name);
#endif
}

void SystemAddressWorld::renew()
{
  // The last lookUp() has put the new address into Qt's own memory already.
  if (m_setup.renewPage) m_setup.renewPage();
}

void SystemAddressWorld::look(const QUrl& base, const QString& address, const Known& known, std::function<void(const Seen&)> done)
{
  // A valid certificate says enough, and not a byte of HTTP is sent for it. With "accept any certificate"
  // a certificate says nothing, and Qt would wait 20 seconds for Windows to look for an unknown authority.
  if (base.scheme() == QLatin1String("https") && !known.anyCertificate && !address.isEmpty()) lookAtCertificate(base, address, std::move(done));
  else askWhoItIs(base, address, std::move(done));
}

void SystemAddressWorld::lookAtCertificate(const QUrl& base, const QString& address, std::function<void(const Seen&)> done)
{
  auto* socket = new QSslSocket(&m_owner);
  const auto finish = [socket, done, told = std::make_shared<bool>(false)](const Seen& seen) {
    if (std::exchange(*told, true)) return;
    socket->deleteLater();
    done(seen);
  };
  socket->setProxy(QNetworkProxy::NoProxy);
  if (m_setup.tls) socket->setSslConfiguration(m_setup.tls());
  QObject::connect(socket, &QSslSocket::encrypted, socket, [finish] { finish({Seen::Answered, QStringLiteral("valid"), {}}); });
  QObject::connect(socket, &QSslSocket::sslErrors, socket, [finish](const QList<QSslError>& errors) { finish({Seen::Answered, certificateFault(errors), {}}); });
  QObject::connect(socket, &QSslSocket::errorOccurred, socket, [finish](QAbstractSocket::SocketError error) {
    finish({error == QAbstractSocket::ConnectionRefusedError ? Seen::Refused : Seen::Silent, {}, {}});
  });
  QTimer::singleShot(m_setup.limits.connectTimeoutMs, socket, [socket, finish] { if (socket->state() != QAbstractSocket::ConnectedState) finish({}); });
  QTimer::singleShot(m_setup.limits.proofTimeoutMs, socket, [finish] { finish({}); });
  socket->connectToHostEncrypted(address, quint16(base.port(443)), base.host());
}

void SystemAddressWorld::askWhoItIs(const QUrl& base, const QString& address, std::function<void(const Seen&)> done)
{
  QUrl url = base.adjusted(QUrl::RemoveUserInfo | QUrl::RemoveQuery | QUrl::RemoveFragment | QUrl::StripTrailingSlash);
  url.setPath((url.path() == QLatin1String("/") ? QString() : url.path()) + QStringLiteral("/System/Info/Public"));
  if (!address.isEmpty()) url.setHost(address);
  QNetworkRequest request(url);
  // Who is there is not known yet: no token, no cookie, no password, and no way to somebody else.
  request.setAttribute(QNetworkRequest::RedirectPolicyAttribute, QNetworkRequest::ManualRedirectPolicy);
  request.setAttribute(QNetworkRequest::CookieLoadControlAttribute, QNetworkRequest::Manual);
  request.setAttribute(QNetworkRequest::CookieSaveControlAttribute, QNetworkRequest::Manual);
  request.setAttribute(QNetworkRequest::AuthenticationReuseAttribute, QNetworkRequest::Manual);
  request.setAttribute(QNetworkRequest::CacheLoadControlAttribute, QNetworkRequest::AlwaysNetwork);
  request.setAttribute(QNetworkRequest::Http2AllowedAttribute, false);
  if (!address.isEmpty())
  {
    // The name goes where it goes with an ordinary request: into Host, and into the greeting of TLS.
    request.setRawHeader("Host", base.authority(QUrl::FullyEncoded).section('@', -1).toLatin1());
    request.setPeerVerifyName(base.host());
  }
  if (m_setup.userAgent) request.setHeader(QNetworkRequest::UserAgentHeader, m_setup.userAgent());
  if (m_setup.tls) request.setSslConfiguration(m_setup.tls());

  // Of its own: a connection that is kept from before would answer for an address nobody has any more.
  auto* network = new QNetworkAccessManager(&m_owner);
  if (!address.isEmpty()) network->setProxy(QNetworkProxy::NoProxy);
  QNetworkReply* reply = network->get(request);
  // Without the check nobody complains about any certificate, so silence does not make it a valid one.
  const auto fault = std::make_shared<QString>(request.sslConfiguration().peerVerifyMode() == QSslSocket::VerifyNone ? QStringLiteral("untrusted") : QStringLiteral("valid"));
  QObject::connect(reply, &QNetworkReply::sslErrors, reply, [fault](const QList<QSslError>& errors) { *fault = certificateFault(errors); });
  QTimer::singleShot(m_setup.limits.proofTimeoutMs, reply, [reply] { reply->abort(); });
  // An answer of this question is short. Somebody else may go on without end.
  QObject::connect(reply, &QNetworkReply::downloadProgress, reply, [reply](qint64 received, qint64) { if (received > 64 * 1024) reply->abort(); });
  QObject::connect(reply, &QNetworkReply::finished, network, [network, reply, fault, done] {
    network->deleteLater();
    Seen seen;
    const int status = reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt();
    if (status || reply->error() == QNetworkReply::SslHandshakeFailedError)
    {
      seen.state = Seen::Answered;
      seen.certificate = *fault;
      if (status == 200 && reply->error() == QNetworkReply::NoError)
        seen.id = QJsonDocument::fromJson(reply->readAll()).object().value(QStringLiteral("Id")).toString();
    }
    else if (reply->error() == QNetworkReply::ConnectionRefusedError) seen.state = Seen::Refused;
    done(seen);
  });
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QString SystemAddressWorld::certificateFault(const QList<QSslError>& errors)
{
  bool expired = false;
  for (const QSslError& error : errors)
  {
    if (error.error() == QSslError::HostNameMismatch) return QStringLiteral("other-name");
    // macOS says only that it does not trust an expired one.
    expired = expired || error.error() == QSslError::CertificateExpired || error.error() == QSslError::CertificateNotYetValid
      || (!error.certificate().isNull() && error.certificate().expiryDate() < QDateTime::currentDateTimeUtc());
  }
  return errors.isEmpty() ? QStringLiteral("valid") : expired ? QStringLiteral("expired") : QStringLiteral("untrusted");
}

QString SystemAddressWorld::eventOf(const QNetworkReply* reply, const QList<QSslError>& errors)
{
  if (reply->attribute(QNetworkRequest::HttpStatusCodeAttribute).toInt()) return {};
  switch (reply->error())
  {
    case QNetworkReply::ConnectionRefusedError: return QStringLiteral("refused");
    case QNetworkReply::RemoteHostClosedError: return QStringLiteral("reset");
    case QNetworkReply::HostNotFoundError: return QStringLiteral("no-such-name");
    case QNetworkReply::TimeoutError:
    case QNetworkReply::OperationCanceledError: return QStringLiteral("timeout");
    case QNetworkReply::TemporaryNetworkFailureError:
    case QNetworkReply::NetworkSessionFailedError:
    case QNetworkReply::UnknownNetworkError:
    case QNetworkReply::ProxyConnectionRefusedError:
    case QNetworkReply::ProxyConnectionClosedError:
    case QNetworkReply::ProxyNotFoundError:
    case QNetworkReply::ProxyTimeoutError:
    case QNetworkReply::UnknownProxyError: return QStringLiteral("unreachable");
    // Without a word about the certificate it was no TLS at all: somebody else.
    case QNetworkReply::SslHandshakeFailedError: return errors.isEmpty() ? QStringLiteral("stranger") : QStringLiteral("certificate-") + certificateFault(errors);
    default: return {};
  }
}

QString SystemAddressWorld::eventOfPage(int code)
{
  switch (code)
  {
    case -102: return QStringLiteral("refused");
    case -7: case -118: return QStringLiteral("timeout");
    case -104: case -106: case -109: case -111: case -130: return QStringLiteral("unreachable");
    case -15: case -21: case -100: case -101: case -103: case -324: return QStringLiteral("reset");
    case -105: case -137: return QStringLiteral("no-such-name");
    case -107: return QStringLiteral("stranger");
    case -200: return QStringLiteral("certificate-other-name");
    case -201: return QStringLiteral("certificate-expired");
    case -202: return QStringLiteral("certificate-untrusted");
    default: return {};
  }
}
