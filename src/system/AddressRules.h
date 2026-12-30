#ifndef ADDRESSRULES_H
#define ADDRESSRULES_H

#include <QByteArray>
#include <QString>
#include <QUrl>
#include <QVector>

// What is decided about a server that does not answer, without a single connection. The
// phones have the same rules and the same cases (tests/fixtures/address_cases.json).
namespace AddressRules
{
  struct Limits
  {
    int slowAfterMs = 3000;                // without an answer for so long, something may be wrong
    int askAgainMs = 3000;                 // a router that hands out expired copies has a new one by then
    int systemTimeoutMs = 2000;
    int connectTimeoutMs = 2500;
    int proofTimeoutMs = 4000;
    int roundMs = 10000;
    int maxCandidates = 4;
    QVector<int> retryAfterS{15, 15, 15, 30, 30, 60, 60, 120, 300};
    int serverThereS = 60;
  };

  enum class HostKind { Name, Literal, Local, Bad };
  struct Host
  {
    HostKind kind = HostKind::Bad;
    QString name;                          // as it is asked for; only of a name
  };
  // A number, or a name that only this network knows, has no public record that could be out of date.
  Host host(const QString& text);
  // 198.18.0.0/15: what Clash, sing-box and others give for every name. They look it up themselves.
  bool isFake(const QString& address);
  // Whether the fault may come from a wrong address. An HTTP status never does: somebody is there and speaks.
  bool mayBeTheAddress(const QString& event);

  struct Known
  {
    QString serverId;                      // what the server called itself when its page was open
    bool anyCertificate = false;
  };
  struct Seen
  {
    enum State { Silent, Refused, Answered } state = Silent;
    QString certificate;                   // valid | other-name | untrusted | expired
    QString id;                            // of System/Info/Public
  };
  struct Proof
  {
    bool good = false;
    QString by;
  };
  // Is this the server? Asked before anything secret goes there.
  Proof accept(bool https, const Seen& seen, const Known& known);

  // The id in main.knownServers of the server at this address, empty without one.
  QString storedId(const QString& knownServers, const QUrl& base);
  // Emby writes an id without dashes, Jellyfin has had both.
  bool sameId(const QString& one, const QString& other);

  // When a server may be asked again: ever less often while it stays away. One for each server, for
  // everybody who notices; without it a page that asks every few seconds would start round after round.
  class Schedule
  {
  public:
    // Viewer: 重试, a server chosen, F5. Timer: the repeat by itself, only while somebody reads that
    // the server does not answer.
    enum class Cause { Viewer, Network, Failure, Timer };
    enum class May { Start, Join, Wait };

    explicit Schedule(const Limits& limits = {}) : m_limits(limits) {}
    May start(Cause cause, qint64 nowMs, bool watched = true);
    // "offline" and "server-there" count in their own way.
    void end(const QString& reason, qint64 nowMs);
    // Something has got through: the next fault is looked at at once.
    void through(qint64 nowMs);
    qint64 nextMs() const { return m_next; }

  private:
    Limits m_limits;
    int m_fails = 0;
    qint64 m_next = 0;
    qint64 m_began = -1;
    bool m_running = false;
    QString m_last;
  };
}

#endif
