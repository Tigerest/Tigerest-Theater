#include "AddressRules.h"

#include <QHostAddress>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QStringList>

namespace
{
// The path without what differs between two spellings of one address.
QString plainPath(const QUrl& url)
{
  QString path = url.path();
  while (path.endsWith('/')) path.chop(1);
  return path;
}

int portOf(const QUrl& url) { return url.port(url.scheme() == QLatin1String("https") ? 443 : 80); }

QString plainId(QString id) { return id.remove('-').toLower(); }
}

AddressRules::Host AddressRules::host(const QString& text)
{
  QString bare = text;
  if (bare.startsWith('[') && bare.endsWith(']')) bare = bare.mid(1, bare.size() - 2);
  if (!QHostAddress(bare.section('%', 0, 0)).isNull()) return {HostKind::Literal, {}};
  if (bare.endsWith('.')) bare.chop(1);
  const QString name = QString::fromLatin1(QUrl::toAce(bare.toLower()));
  const QStringList labels = name.split('.');
  if (name.isEmpty() || name.size() > 253) return {};
  for (const QString& label : labels)
    if (label.isEmpty() || label.size() > 63) return {};
  static const QStringList local{"localhost", "local", "lan", "home", "internal", "home.arpa", "intranet", "corp", "test", "invalid", "onion"};
  if (labels.size() == 1) return {HostKind::Local, {}};
  for (const QString& suffix : local)
    if (name.endsWith('.' + suffix)) return {HostKind::Local, {}};
  return {HostKind::Name, name};
}

bool AddressRules::isFake(const QString& address)
{
  const QHostAddress ip(address);
  return ip.protocol() == QAbstractSocket::IPv4Protocol && ip.isInSubnet(QHostAddress(QStringLiteral("198.18.0.0")), 15);
}

bool AddressRules::mayBeTheAddress(const QString& event)
{
  static const QStringList events{"refused", "timeout", "unreachable", "reset", "slow", "no-such-name", "stream-broken", "stranger",
                                  "certificate-other-name", "certificate-untrusted"};
  return events.contains(event);
}

AddressRules::Proof AddressRules::accept(bool https, const Seen& seen, const Known& known)
{
  if (seen.state == Seen::Silent) return {false, QStringLiteral("silent")};
  if (seen.state == Seen::Refused) return {false, QStringLiteral("refused")};
  if (https)
  {
    if (seen.certificate == QLatin1String("valid")) return {true, QStringLiteral("certificate")};
    if (!known.anyCertificate) return {false, QStringLiteral("certificate")};
  }
  if (known.serverId.isEmpty()) return {false, QStringLiteral("unproven")};
  return sameId(seen.id, known.serverId) ? Proof{true, QStringLiteral("identity")} : Proof{false, QStringLiteral("stranger")};
}

bool AddressRules::sameId(const QString& one, const QString& other)
{
  return !one.isEmpty() && plainId(one) == plainId(other);
}

QString AddressRules::storedId(const QString& knownServers, const QUrl& base)
{
  const QJsonArray servers = QJsonDocument::fromJson(knownServers.toUtf8()).object().value(QStringLiteral("servers")).toArray();
  for (const QJsonValue& server : servers)
  {
    const QUrl address(server[QStringLiteral("address")].toString());
    if (address.scheme() == base.scheme() && address.host() == base.host() && portOf(address) == portOf(base) && plainPath(address) == plainPath(base))
      return server[QStringLiteral("serverId")].toString();
  }
  return {};
}

AddressRules::Schedule::May AddressRules::Schedule::start(Cause cause, qint64 nowMs, bool watched)
{
  if (m_running) return May::Join;
  if (cause == Cause::Viewer || (cause == Cause::Network && (m_began < 0 || nowMs - m_began >= m_limits.retryAfterS.first() * 1000LL)))
  {
    m_fails = 0;
    m_next = nowMs;
  }
  else if (nowMs < m_next || (cause == Cause::Timer && !watched))
    return May::Wait;
  m_running = true;
  m_began = nowMs;
  return May::Start;
}

void AddressRules::Schedule::end(const QString& reason, qint64 nowMs)
{
  m_running = false;
  m_last = reason;
  int wait = m_limits.retryAfterS.at(qMin(m_fails, int(m_limits.retryAfterS.size()) - 1));
  // A page that fails although its server is there must not be loaded over and over.
  if (reason == QLatin1String("server-there")) wait = qMax(wait, m_limits.serverThereS);
  m_next = nowMs + wait * 1000LL;
  if (reason != QLatin1String("offline")) ++m_fails;
}

void AddressRules::Schedule::through(qint64 nowMs)
{
  m_fails = 0;
  // Otherwise one address of the server that always fails would ask again and again.
  if (m_last != QLatin1String("server-there")) m_next = qMin(m_next, nowMs);
}
