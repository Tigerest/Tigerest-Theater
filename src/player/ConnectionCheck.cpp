#include "ConnectionCheck.h"

#include <QElapsedTimer>
#include <QNetworkProxy>
#include <QTcpSocket>
#include <QTimer>

#include <cstring>
#include <memory>

#ifdef Q_OS_WIN
#include <qt_windows.h>
#include <winhttp.h>
#endif

namespace
{
// Only the kind. Working out a script's answer for one address can take many seconds.
QString systemProxy()
{
#ifdef Q_OS_WIN
  using Read = BOOL(WINAPI*)(WINHTTP_CURRENT_USER_IE_PROXY_CONFIG*);
  const HMODULE library = LoadLibraryExW(L"winhttp.dll", nullptr, LOAD_LIBRARY_SEARCH_SYSTEM32);
  const auto read = library ? reinterpret_cast<Read>(reinterpret_cast<void*>(
                                GetProcAddress(library, "WinHttpGetIEProxyConfigForCurrentUser"))) : nullptr;
  WINHTTP_CURRENT_USER_IE_PROXY_CONFIG config{};
  QString kind = QStringLiteral("unknown");
  if (read && read(&config))
  {
    kind = config.lpszAutoConfigUrl ? QStringLiteral("script") : config.lpszProxy ? QStringLiteral("manual")
         : config.fAutoDetect ? QStringLiteral("automatic detection only") : QStringLiteral("none");
    for (LPWSTR text : {config.lpszAutoConfigUrl, config.lpszProxy, config.lpszProxyBypass})
      if (text) GlobalFree(text);
  }
  if (library) FreeLibrary(library);
  return kind;
#else
  return QStringLiteral("unknown");
#endif
}

bool proxyVariable()
{
  for (const char* name : {"http_proxy", "https_proxy", "all_proxy", "HTTPS_PROXY", "ALL_PROXY"})
    if (!qEnvironmentVariableIsEmpty(name)) return true;
  return false;
}
}

QString ConnectionCheck::cause(const char* prefix, const char* text)
{
  if (!prefix || !text || strcmp(prefix, "curl") != 0) return QString();
  QString said = QString::fromUtf8(text).trimmed();
  if (said.startsWith(QLatin1String("error: "))) said = said.mid(7);
  else if (!said.startsWith(QLatin1String("HTTP error "))) return QString();
  return said;
}

bool ConnectionCheck::isConnectionFault(const QString& cause)
{
  return !cause.isEmpty() && !cause.startsWith(QLatin1String("HTTP error "));
}

void ConnectionCheck::run(const QUrl& url, QObject* parent, std::function<void(const QString&)> done, int limitMs)
{
  if (!url.scheme().startsWith(QLatin1String("http")) || url.host().isEmpty()) return;
  const QString setup = QStringLiteral("Connection check: system proxy %1, proxy variable %2, new direct connection ")
                          .arg(systemProxy(), proxyVariable() ? QStringLiteral("set") : QStringLiteral("not set"));
  auto* socket = new QTcpSocket(parent);
  socket->setProxy(QNetworkProxy::NoProxy);
  const auto clock = std::make_shared<QElapsedTimer>();
  clock->start();
  const auto finish = [socket, done, setup, clock, told = std::make_shared<bool>(false)](const QString& result) {
    if (*told) return;
    *told = true;
    done(setup + result.arg(clock->elapsed()));
    socket->abort();
    socket->deleteLater();
  };
  QObject::connect(socket, &QTcpSocket::connected, socket, [finish] { finish(QStringLiteral("answered after %1 ms")); });
  QObject::connect(socket, &QTcpSocket::errorOccurred, socket, [finish](QAbstractSocket::SocketError error) {
    finish(error == QAbstractSocket::HostNotFoundError ? QStringLiteral("found no such name after %1 ms")
         : error == QAbstractSocket::ConnectionRefusedError ? QStringLiteral("was refused after %1 ms")
         : error == QAbstractSocket::SocketTimeoutError ? QStringLiteral("got no answer within %1 ms")
                                                        : QStringLiteral("failed after %1 ms"));
  });
  QTimer::singleShot(limitMs, socket, [finish] { finish(QStringLiteral("got no answer within %1 ms")); });
  socket->connectToHost(url.host(), quint16(url.port(url.scheme() == QLatin1String("https") ? 443 : 80)));
}
