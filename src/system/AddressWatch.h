#ifndef ADDRESSWATCH_H
#define ADDRESSWATCH_H

#include <QElapsedTimer>
#include <QHash>
#include <QObject>
#include <QPointer>
#include <QStringList>

#include <functional>
#include <memory>
#include <vector>

#include "AddressRules.h"

// What a round does outside: the network of this machine (AddressWorld.h), or a stand-in of the tests.
class AddressWorld
{
public:
  virtual ~AddressWorld() = default;
  virtual bool offline() const = 0;
  // Whether page and Qt go through the system's proxy: then this machine does not look the name up.
  virtual void viaProxy(const QUrl& base, std::function<void(bool)> done) = 0;
  // The device's ordinary lookup.
  virtual void lookUp(const QString& name, std::function<void(const QStringList&)> done) = 0;
  // Whether it is worth asking the system once more, and what makes it ask outside again.
  virtual bool asksAgain() const = 0;
  virtual void drop(const QString& name) = 0;
  // What is there. An empty address is the ordinary way, with the name and the proxy.
  virtual void look(const QUrl& base, const QString& address, const AddressRules::Known& known, std::function<void(const AddressRules::Seen&)> done) = 0;
  // The client's own copies of the old address go.
  virtual void renew() = 0;
};

// Somebody got no answer from the server. A DDNS name is often the reason: the router, Windows and
// the client itself keep an address after it has changed. A round looks at the address in use once
// more, drops Windows' one entry, asks again, and again after three seconds, and tells whether the
// server can be reached. Nothing is loaded and nothing secret is sent before the address has been
// proved to be the server's. Used on the GUI thread only.
class AddressWatch : public QObject
{
  Q_OBJECT

public:
  using Cause = AddressRules::Schedule::Cause;
  struct Question
  {
    QUrl base;                             // without the web client's own path
    AddressRules::Known known;
    QString event;                         // AddressRules::mayBeTheAddress
    Cause cause = Cause::Failure;
    bool watched = true;
    const char* asker = "page";            // page | check, for the log
  };
  struct Answer
  {
    enum What
    {
      There,                               // it was only slow: leave the attempt alone
      Again,                               // the server is there: what failed may be tried once more
      Away,                                // nothing found
      Later                                // it is not time for a round yet
    } what = Away;
    QString reason;
  };
  using Done = std::function<void(const Answer&)>;

  explicit AddressWatch(std::unique_ptr<AddressWorld> world, const AddressRules::Limits& limits = {}, QObject* parent = nullptr);
  ~AddressWatch() override;

  const AddressRules::Limits& limits() const { return m_limits; }
  // `done` comes later, never from within this call, and not at all once `context` is gone.
  void ask(const Question& question, QObject* context, Done done);
  // Something of the server has got through.
  void through(const QUrl& base);
  // Until the next round may begin.
  int waitMs(const QUrl& base) const;
  // Before the very first question of this run: a router's expired copy is replaced by then.
  void prepare(const QUrl& base);

private:
  class Round;
  struct Caller { QString event; QPointer<QObject> context; Done done; };
  struct Server
  {
    AddressRules::Schedule schedule;
    std::vector<Caller> callers;
  };
  static QString key(const QUrl& base);
  Server& server(const QUrl& base);
  void end(const QUrl& base, bool good, const QString& reason, bool other);

  std::unique_ptr<AddressWorld> m_world;
  AddressRules::Limits m_limits;
  QElapsedTimer m_clock;
  QHash<QString, std::shared_ptr<Server>> m_servers;
  QStringList m_prepared;
};

#endif
