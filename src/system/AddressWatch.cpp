#include "AddressWatch.h"

#include <QHostAddress>
#include <QSet>
#include <QTimer>
#include <QtDebug>

#include <algorithm>
#include <utility>

using namespace AddressRules;

namespace
{
const char* causeOf(const QString& event)
{
  if (event == QLatin1String("refused") || event == QLatin1String("stranger")) return event == QLatin1String("refused") ? "refused" : "stranger";
  if (event == QLatin1String("reset") || event == QLatin1String("stream-broken")) return "broken";
  return event.startsWith(QLatin1String("certificate")) ? "certificate" : "no-answer";
}

bool usable(const QString& address)
{
  const QHostAddress ip(address);
  return !ip.isNull() && !ip.isMulticast() && ip != QHostAddress(QHostAddress::AnyIPv4) && ip != QHostAddress(QHostAddress::AnyIPv6) &&
         ip != QHostAddress(QHostAddress::Broadcast);
}
}

///////////////////////////////////////////////////////////////////////////////////////////////////
class AddressWatch::Round : public QObject
{
public:
  Round(AddressWatch* watch, const Question& question) : QObject(watch), m_watch(watch), m_base(question.base), m_known(question.known), m_host(host(question.base.host()))
  {
    m_clock.start();
    qInfo().noquote() << QStringLiteral("Server address: round, cause %1; %2").arg(QLatin1String(causeOf(question.event)), QLatin1String(question.asker));
    QTimer::singleShot(limits().roundMs, this, [this] { end(false); });
    QTimer::singleShot(0, this, [this] { begin(); });
  }

private:
  AddressWatch* m_watch;
  QUrl m_base;
  Known m_known;
  Host m_host;
  QElapsedTimer m_clock;
  QSet<QString> m_tried;
  QStringList m_refused;                   // why the others were not the server
  QString m_inUse;                         // the same, of the address in use
  QString m_system = QStringLiteral("not asked again");
  int m_open = 0;                          // questions and looks under way, and those still to come
  bool m_proxy = false;
  bool m_direct = false;                   // with a proxy in between: the server is there without it
  bool m_ended = false;

  const Limits& limits() const { return m_watch->m_limits; }
  AddressWorld& world() { return *m_watch->m_world; }

  void begin()
  {
    // A server on this very machine needs no network.
    const bool here = m_base.host() == QLatin1String("localhost") || QHostAddress(m_base.host()).isLoopback();
    if (!here && world().offline()) { end(false, QStringLiteral("offline")); return; }
    ++m_open;
    within(limits().systemTimeoutMs, [this](auto done) { world().viaProxy(m_base, done); }, false, [this](bool proxy) {
      m_proxy = proxy;
      if (proxy) look({});
      if (m_host.kind == HostKind::Name || m_host.kind == HostKind::Local) question(0);
      else take({m_base.host()}, true);
      closed();
    });
  }

  // What is not told within the time counts as `without`, and what comes later is not heard.
  template <typename T, typename Ask, typename Then>
  void within(int ms, Ask ask, T without, Then then)
  {
    const auto told = std::make_shared<bool>(false);
    const QPointer<Round> self(this);
    const auto once = [self, told, then](const T& value) {
      if (!self || self->m_ended || std::exchange(*told, true)) return;
      then(value);
    };
    ask(once);
    QTimer::singleShot(ms, this, [once, without] { once(without); });
  }

  // 0: the address in use, before the entry goes. 1: at once afterwards. 2: after three seconds.
  void question(int turn)
  {
    ++m_open;
    if (turn > 0) world().drop(m_host.name);
    within(limits().systemTimeoutMs, [this](auto done) { world().lookUp(m_base.host(), done); }, QStringList(), [this, turn](const QStringList& addresses) {
      take(addresses, turn == 0);
      closed();
    });
  }

  void take(const QStringList& addresses, bool inUse)
  {
    const bool fake = std::any_of(addresses.begin(), addresses.end(), isFake);
    int looked = 0, fresh = 0;
    for (const QString& address : addresses)
    {
      if (m_tried.contains(address) || !usable(address)) continue;
      ++fresh;
      // Behind a proxy of this kind only its own number leads anywhere, and that is the one in use.
      if (looked == limits().maxCandidates || (fake && !inUse)) continue;
      ++looked;
      m_tried.insert(address);
      look(address, inUse);
    }
    if (!inUse) m_system = fresh ? QStringLiteral("new") : addresses.isEmpty() ? QStringLiteral("no answer") : QStringLiteral("same");
    if (!inUse || m_proxy || fake || m_host.kind != HostKind::Name || !world().asksAgain()) return;
    question(1);
    ++m_open;
    QTimer::singleShot(limits().askAgainMs, this, [this] { question(2); closed(); });
  }

  void look(const QString& address, bool inUse = true)
  {
    ++m_open;
    within(limits().proofTimeoutMs, [this, address](auto done) { world().look(m_base, address, m_known, done); }, Seen(), [this, address, inUse](const Seen& seen) {
      const Proof proof = accept(m_base.scheme() == QLatin1String("https"), seen, m_known);
      if (inUse) m_inUse = QStringLiteral("%1 %2 ms").arg(proof.good ? QStringLiteral("good") : proof.by).arg(m_clock.elapsed());
      // Seen past the proxy: page and requests cannot use that way.
      const bool past = m_proxy && !address.isEmpty();
      if (proof.good && !past)
      {
        end(true, inUse ? QStringLiteral("server-there") : proof.by, !inUse);
        return;
      }
      if (proof.good) m_direct = true;
      else m_refused.append(proof.by);
      closed();
    });
  }

  void closed()
  {
    if (--m_open == 0) end(false);
  }

  void end(bool good, QString reason = {}, bool other = false)
  {
    if (m_ended) return;
    m_ended = true;
    if (reason.isEmpty())
    {
      reason = m_tried.isEmpty() ? QStringLiteral("no-record") : QStringLiteral("same-address");
      for (const char* worst : {"refused", "silent", "unproven", "certificate", "stranger"})
        if (m_refused.contains(QLatin1String(worst))) reason = QLatin1String(worst);
      if (m_direct) reason = QStringLiteral("proxy");
    }
    if (good)
      qInfo().noquote() << QStringLiteral("Server address: in use %1; system %2; %3 after %4 ms")
                             .arg(m_inUse.isEmpty() ? QStringLiteral("not known") : m_inUse, m_system,
                                  other ? QStringLiteral("proved by ") + reason : QStringLiteral("the server is there")).arg(m_clock.elapsed());
    deleteLater();
    m_watch->end(m_base, good, reason, other);
  }
};

///////////////////////////////////////////////////////////////////////////////////////////////////
AddressWatch::AddressWatch(std::unique_ptr<AddressWorld> world, const Limits& limits, QObject* parent)
  : QObject(parent), m_world(std::move(world)), m_limits(limits)
{
  m_clock.start();
}

AddressWatch::~AddressWatch() = default;

QString AddressWatch::key(const QUrl& base)
{
  return QStringLiteral("%1:%2").arg(base.host()).arg(base.port(base.scheme() == QLatin1String("https") ? 443 : 80));
}

AddressWatch::Server& AddressWatch::server(const QUrl& base)
{
  auto& server = m_servers[key(base)];
  if (!server) server = std::make_shared<Server>(Server{Schedule(m_limits), {}});
  return *server;
}

int AddressWatch::waitMs(const QUrl& base) const
{
  const auto server = m_servers.value(key(base));
  return server ? int(qBound<qint64>(0, server->schedule.nextMs() - m_clock.elapsed(), qint64(3600) * 1000)) : 0;
}

void AddressWatch::through(const QUrl& base)
{
  if (const auto server = m_servers.value(key(base))) server->schedule.through(m_clock.elapsed());
}

void AddressWatch::prepare(const QUrl& base)
{
  const Host name = host(base.host());
  if (name.kind != HostKind::Name || !m_world->asksAgain() || m_prepared.contains(name.name)) return;
  m_prepared.append(name.name);
  m_world->drop(name.name);
}

void AddressWatch::ask(const Question& question, QObject* context, Done done)
{
  const auto later = [this, context, done](Answer::What what, const QString& reason) {
    QTimer::singleShot(0, context, [done, what, reason] { done({what, reason}); });
  };
  if (!mayBeTheAddress(question.event)) { later(Answer::Away, QStringLiteral("not-the-address")); return; }
  Server& at = server(question.base);
  const Schedule::May may = at.schedule.start(question.cause, m_clock.elapsed(), question.watched);
  if (may == Schedule::May::Wait) { later(Answer::Later, QStringLiteral("wait")); return; }
  // Who comes while one is running takes its result.
  at.callers.push_back({question.event, context, std::move(done)});
  if (may == Schedule::May::Start) new Round(this, question);
}

void AddressWatch::end(const QUrl& base, bool good, const QString& reason, bool other)
{
  Server& at = server(base);
  at.schedule.end(good && !other ? QStringLiteral("server-there") : reason, m_clock.elapsed());
  if (!good) qInfo().noquote() << QStringLiteral("Server address: nothing new (%1), next try in %2 s").arg(reason).arg((waitMs(base) + 500) / 1000);
  const auto callers = std::exchange(at.callers, {});
  const auto onlySlow = [good, other](const Caller& caller) { return good && !other && caller.event == QLatin1String("slow"); };
  // What the client remembers of the old address goes before anybody tries again.
  if (good && !std::all_of(callers.begin(), callers.end(), onlySlow)) m_world->renew();
  for (const Caller& caller : callers)
    if (caller.context) caller.done({onlySlow(caller) ? Answer::There : good ? Answer::Again : Answer::Away, reason});
}
