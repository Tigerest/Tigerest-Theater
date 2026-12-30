#include <QtTest/QtTest>

#include "system/AddressPage.h"
#include "system/AddressRules.h"
#include "system/AddressWatch.h"

using namespace AddressRules;
using Cause = Schedule::Cause;

namespace
{
QJsonObject cases()
{
  QFile file(QStringLiteral(FIXTURES "/address_cases.json"));
  if (!file.open(QIODevice::ReadOnly)) qFatal("no address_cases.json");
  return QJsonDocument::fromJson(file.readAll()).object();
}

Seen seenOf(const QJsonValue& said)
{
  if (said.isUndefined() || said.toString() == QLatin1String("silent")) return {};
  if (said.toString() == QLatin1String("refused")) return {Seen::Refused, {}, {}};
  return {Seen::Answered, said[QStringLiteral("certificate")].toString(), said[QStringLiteral("id")].toString()};
}

// A network in memory. Every answer comes later, as from a real one.
class Stage : public AddressWorld
{
public:
  bool noNetwork = false, proxied = false, windows = true;
  QList<QStringList> says;                 // one answer for each lookup, the last one from then on
  QHash<QString, QJsonValue> hosts;
  int silenceMs = 0;                       // how long an address without anybody takes to say so
  QStringList dropped, looked;
  int lookups = 0, rounds = 0, renewed = 0;

  bool offline() const override { return noNetwork; }
  void viaProxy(const QUrl&, std::function<void(bool)> done) override { ++rounds; QTimer::singleShot(0, [this, done] { done(proxied); }); }
  void lookUp(const QString&, std::function<void(const QStringList&)> done) override
  {
    const QStringList found = says.isEmpty() ? QStringList() : says.value(lookups, says.last());
    ++lookups;
    QTimer::singleShot(0, [done, found] { done(found); });
  }
  bool asksAgain() const override { return windows; }
  void drop(const QString& name) override { dropped << name; }
  void look(const QUrl&, const QString& address, const Known&, std::function<void(const Seen&)> done) override
  {
    looked << address;
    const Seen seen = seenOf(hosts.value(address, QJsonValue(QJsonValue::Undefined)));
    QTimer::singleShot(seen.state == Seen::Answered ? 0 : silenceMs, [done, seen] { done(seen); });
  }
  void renew() override { ++renewed; }
};

Limits quick()
{
  Limits limits;
  limits.slowAfterMs = 40;
  limits.askAgainMs = 60;
  limits.systemTimeoutMs = 200;
  limits.proofTimeoutMs = 300;
  limits.roundMs = 900;
  return limits;
}

struct Watch
{
  Stage* stage = new Stage;
  AddressWatch watch;
  explicit Watch(const Limits& limits = quick()) : watch(std::unique_ptr<AddressWorld>(stage), limits) {}

  AddressWatch::Answer ask(AddressWatch::Question question)
  {
    AddressWatch::Answer answer;
    bool told = false;
    watch.ask(question, &watch, [&](const AddressWatch::Answer& said) { answer = said; told = true; });
    if (told) qFatal("told from within ask()");
    if (!QTest::qWaitFor([&] { return told; }, 5000)) qFatal("nothing was told");
    return answer;
  }
};

AddressWatch::Question question(const char* base, const char* event, const char* id = "", Cause cause = Cause::Failure)
{
  AddressWatch::Question question;
  question.base = QUrl(QLatin1String(base));
  question.known.serverId = QLatin1String(id);
  question.event = QLatin1String(event);
  question.cause = cause;
  return question;
}
using What = AddressWatch::Answer::What;
}

class TestAddressWatch : public QObject
{
  Q_OBJECT

private slots:
  // The times are written once in the code, and the phones have the same.
  void limits()
  {
    const QJsonObject given = cases()["limits"].toObject();
    const Limits own;
    QCOMPARE(own.slowAfterMs, given["slowAfterMs"].toInt());
    QCOMPARE(own.askAgainMs, given["askAgainMs"].toInt());
    QCOMPARE(own.systemTimeoutMs, given["systemTimeoutMs"].toInt());
    QCOMPARE(own.connectTimeoutMs, given["connectTimeoutMs"].toInt());
    QCOMPARE(own.proofTimeoutMs, given["proofTimeoutMs"].toInt());
    QCOMPARE(own.roundMs, given["roundMs"].toInt());
    QCOMPARE(own.maxCandidates, given["maxCandidates"].toInt());
    QCOMPARE(own.serverThereS, given["serverThereS"].toInt());
    QVector<int> waits;
    for (const QJsonValue& wait : given["retryAfterS"].toArray()) waits << wait.toInt();
    QCOMPARE(own.retryAfterS, waits);
  }

  void names()
  {
    const QJsonArray given = cases()["names"].toArray();
    QVERIFY(!given.isEmpty());
    const QHash<QString, HostKind> kinds{{"name", HostKind::Name}, {"literal", HostKind::Literal}, {"local", HostKind::Local}, {"bad", HostKind::Bad}};
    for (const QJsonValue& one : given)
    {
      const Host found = host(one["host"].toString());
      QVERIFY2(found.kind == kinds.value(one["kind"].toString()), qPrintable(one["host"].toString()));
      QCOMPARE(found.name, one["name"].toString());
    }
  }

  void triggers()
  {
    const QJsonArray given = cases()["triggers"].toArray();
    QVERIFY(!given.isEmpty());
    for (const QJsonValue& one : given)
      QVERIFY2(mayBeTheAddress(one["event"].toVariant().toString()) == one["ask"].toBool(), qPrintable(one["event"].toVariant().toString()));
  }

  void proofs()
  {
    const QJsonArray given = cases()["proofs"].toArray();
    QVERIFY(!given.isEmpty());
    for (const QJsonValue& one : given)
    {
      const Known known{one["known"]["serverId"].toString(), one["known"]["acceptsAnyCertificate"].toBool()};
      const Proof proof = accept(one["scheme"].toString() == "https", seenOf(one["seen"]), known);
      QVERIFY2(proof.good == one["accept"].toBool() && proof.by == one["reason"].toString(), qPrintable(one["id"].toString() + ": " + proof.by));
    }
  }

  void schedules()
  {
    const QJsonArray given = cases()["schedules"].toArray();
    QVERIFY(!given.isEmpty());
    const QHash<QString, Cause> causes{{"viewer", Cause::Viewer}, {"network", Cause::Network}, {"failure", Cause::Failure}, {"timer", Cause::Timer}};
    for (const QJsonValue& one : given)
    {
      Schedule schedule;
      for (const QJsonValue& step : one["steps"].toArray())
      {
        const qint64 now = qint64(step[0].toDouble() * 1000);
        const QStringList words = step[1].toString().split(' ');
        const QString where = QStringLiteral("%1 at %2").arg(one["id"].toString()).arg(step[0].toDouble());
        if (words.first() == "ended") { schedule.end(step[2].toString(), now); continue; }
        if (words.first() == "through") { schedule.through(now); continue; }
        QVERIFY2(causes.contains(words.first()), qPrintable(where));
        const auto may = schedule.start(causes.value(words.first()), now, words.value(1) != "unwatched");
        const QString said = may == Schedule::May::Start ? "start" : may == Schedule::May::Join ? "join" : "wait";
        QVERIFY2(said == step[2].toString(), qPrintable(where + ": " + said));
      }
    }
  }

  // Twelve hours beside a server that is off, with a page that asks every five seconds.
  void aServerThatIsOff()
  {
    Schedule schedule;
    int rounds = 0;
    for (qint64 now = 0, ends = -1; now < 12 * 3600 * 1000LL; now += 1000)
    {
      if (now == ends) schedule.end("silent", now);
      const bool page = now % 5000 == 0 && schedule.start(Cause::Failure, now) == Schedule::May::Start;
      if (page || schedule.start(Cause::Timer, now) == Schedule::May::Start) { ++rounds; ends = now + 9000; }
    }
    QVERIFY2(rounds > 130 && rounds < 150, qPrintable(QString::number(rounds)));
  }

  // The rounds that end without the zone's own name servers end here as in the reference. The others
  // are for a later version: this one finds nothing, and must not claim anything.
  void rounds()
  {
    int own = 0, later = 0;
    for (const QJsonValue& one : cases()["rounds"].toArray())
    {
      const QString id = one["id"].toString(), action = one["expect"]["action"].toString(), name = host(one["host"].toString()).name;
      Watch test;
      const auto strings = [](const QJsonValue& list) { QStringList out; for (const QJsonValue& item : list.toArray()) out << item.toString(); return out; };
      // What the system says, at the end of the aliases.
      const auto system = [&](const QJsonValue& table) {
        QString at = name;
        QStringList found;
        for (int hop = 0; hop < 8; ++hop)
        {
          QString next;
          for (const char* kind : {" A", " AAAA"})
          {
            const QJsonValue answer = table[at + kind];
            for (const QString& record : strings(answer.isObject() ? answer["answer"] : answer))
            {
              const QStringList parts = record.split(' ');
              if (parts.value(2) == "CNAME" && parts.value(0) == at) next = parts.value(3);
              else if (" " + parts.value(2) == kind && !found.contains(parts.value(3))) found << parts.value(3);
            }
          }
          if (next.isEmpty()) break;
          at = next;
        }
        return found;
      };
      const QStringList now = system(one["router"]), then = one["routerLater"].isObject() ? system(one["routerLater"]) : now;
      test.stage->says = {strings(one["failed"]), now, then};
      const QJsonObject hosts = one["hosts"].toObject();
      for (auto it = hosts.begin(); it != hosts.end(); ++it) test.stage->hosts.insert(it.key(), it.value());
      test.stage->noNetwork = one["network"]["offline"].toBool();
      test.stage->proxied = one["network"]["proxy"].toBool();
      AddressWatch::Question asked;
      asked.base.setScheme(one["scheme"].toString());
      asked.base.setHost(one["host"].toString());
      asked.known = {one["known"]["serverId"].toString(), one["known"]["acceptsAnyCertificate"].toBool()};
      asked.event = one["trigger"].toVariant().toString();
      const auto answer = test.ask(asked);
      const QString said = QStringLiteral("%1: %2 %3").arg(id).arg(int(answer.what)).arg(answer.reason);
      for (const QString& address : strings(one["expect"]["notProbed"]))
        QVERIFY2(!test.stage->looked.contains(address), qPrintable(id + " looked at " + address));
      if (action == "renew" || action == "system")
      {
        ++own;
        QVERIFY2(answer.what == What::Again && answer.reason == one["expect"]["reason"].toString(), qPrintable(said));
        QCOMPARE(test.stage->renewed, 1);
        if (action == "system") QVERIFY2(test.stage->looked.contains(one["expect"]["address"].toString()), qPrintable(said));
        continue;
      }
      QVERIFY2(test.stage->renewed == 0, qPrintable(said));
      if (one["expect"]["reason"].toString() == "server-there") { ++own; QVERIFY2(answer.what == What::There, qPrintable(said)); continue; }
      QVERIFY2(answer.what == What::Away, qPrintable(said));
      action == "override" ? ++later : ++own;
      if (QStringList{"offline", "not-the-address", "stranger", "certificate", "unproven"}.contains(one["expect"]["reason"].toString()) && one["servers"].toObject().isEmpty())
        QCOMPARE(answer.reason, one["expect"]["reason"].toString());
    }
    QVERIFY2(own > 25 && later > 25, qPrintable(QStringLiteral("%1 %2").arg(own).arg(later)));
  }

  // At home: a number, or a name of this network. There is nothing to ask, but the server is looked for.
  void aServerWithoutAName()
  {
    for (const char* base : {"http://192.168.1.5:8096/emby", "http://nas.local:8096"})
    {
      Watch test;
      test.stage->says = {{"192.168.1.5"}};
      QCOMPARE(test.ask(question(base, "timeout", "server-1", Cause::Viewer)).what, What::Away);
      QVERIFY(test.stage->dropped.isEmpty());
      test.stage->hosts["192.168.1.5"] = QJsonObject{{"id", "server-1"}};
      QCOMPARE(test.ask(question(base, "timeout", "server-1", Cause::Viewer)).what, What::Again);
      QCOMPARE(test.stage->looked, QStringList({"192.168.1.5", "192.168.1.5"}));
    }
  }

  void theEntryGoesBeforeEveryFurtherQuestion()
  {
    Watch test;
    test.stage->says = {{"198.51.100.10"}, {"198.51.100.10"}, {"198.51.100.20"}};
    test.stage->hosts["198.51.100.20"] = QJsonObject{{"certificate", "valid"}};
    QElapsedTimer clock;
    clock.start();
    const auto answer = test.ask(question("https://nas.example.com", "timeout"));
    QCOMPARE(answer.what, What::Again);
    QVERIFY(clock.elapsed() >= 50);
    QCOMPARE(test.stage->lookups, 3);
    QCOMPARE(test.stage->dropped, QStringList({"nas.example.com", "nas.example.com"}));
    // Before the first question of a run, once for each name.
    Watch start;
    for (int i = 0; i < 3; ++i) start.watch.prepare(QUrl("https://nas.example.com:8920/emby"));
    start.watch.prepare(QUrl("http://192.168.1.5"));
    QCOMPARE(start.stage->dropped, QStringList("nas.example.com"));
    // Where the system has no such call, only the address in use is looked at.
    Watch other;
    other.stage->windows = false;
    other.stage->says = {{"198.51.100.10"}, {"198.51.100.20"}};
    other.stage->hosts["198.51.100.20"] = QJsonObject{{"certificate", "valid"}};
    other.watch.prepare(QUrl("https://nas.example.com"));
    QCOMPARE(other.ask(question("https://nas.example.com", "timeout")).what, What::Away);
    QCOMPARE(other.stage->lookups, 1);
    QVERIFY(other.stage->dropped.isEmpty());
  }

  void oneRoundForEverybody()
  {
    Watch test;
    test.stage->says = {{"198.51.100.10"}};
    test.stage->silenceMs = 30;
    test.stage->hosts["198.51.100.10"] = QJsonObject{{"certificate", "valid"}};
    QStringList told;
    QObject gone;
    const auto listen = [&](const char* who, const char* event, QObject* context) {
      test.watch.ask(question("https://nas.example.com", event), context, [&told, who](const AddressWatch::Answer& answer) { told << QStringLiteral("%1 %2").arg(who).arg(int(answer.what)); });
    };
    auto* left = new QObject;
    listen("slow", "slow", &gone);
    listen("failed", "refused", &gone);
    listen("left", "refused", left);
    delete left;
    // Another port is another server.
    test.watch.ask(question("https://nas.example.com:8443", "slow"), &gone, [&told](const AddressWatch::Answer&) { told << "other"; });
    QTRY_COMPARE(told.size(), 3);
    told.sort();
    QCOMPARE(told, QStringList({QStringLiteral("failed %1").arg(int(What::Again)), "other", QStringLiteral("slow %1").arg(int(What::There))}));
    QCOMPARE(test.stage->rounds, 2);
    QCOMPARE(test.stage->renewed, 1);
    // The next fault waits; the viewer does not.
    QCOMPARE(test.ask(question("https://nas.example.com", "refused")).what, What::Later);
    QVERIFY(test.watch.waitMs(QUrl("https://nas.example.com")) > 55000);
    QCOMPARE(test.ask(question("https://nas.example.com", "refused", "", Cause::Viewer)).what, What::Again);
    QCOMPARE(test.stage->rounds, 3);
  }

  void aSystemProxy()
  {
    Watch test;
    test.stage->proxied = true;
    test.stage->says = {{"198.51.100.10"}};
    // Nobody there, with or without it.
    QCOMPARE(test.ask(question("https://nas.example.com", "timeout", "", Cause::Viewer)).reason, QStringLiteral("silent"));
    QCOMPARE(test.stage->lookups, 1);
    QVERIFY(test.stage->dropped.isEmpty());
    // There, but only past the proxy: loading the page once more would not help.
    test.stage->hosts["198.51.100.10"] = QJsonObject{{"certificate", "valid"}};
    auto answer = test.ask(question("https://nas.example.com", "timeout", "", Cause::Viewer));
    QCOMPARE(answer.what, What::Away);
    QCOMPARE(answer.reason, QStringLiteral("proxy"));
    QCOMPARE(test.stage->renewed, 0);
    test.stage->hosts[""] = QJsonObject{{"certificate", "valid"}};
    QCOMPARE(test.ask(question("https://nas.example.com", "timeout", "", Cause::Viewer)).what, What::Again);
  }

  void aServerOnThisMachine()
  {
    Watch test;
    test.stage->noNetwork = true;
    test.stage->hosts["127.0.0.1"] = QJsonObject{{"id", "server-1"}};
    QCOMPARE(test.ask(question("http://127.0.0.1:8096", "refused", "server-1")).what, What::Again);
    QCOMPARE(test.ask(question("http://192.168.1.5:8096", "refused", "server-1")).reason, QStringLiteral("offline"));
  }

  void theStoredId()
  {
    const QString servers = QString::fromUtf8(QJsonDocument(QJsonObject{{"version", 1}, {"servers", QJsonArray{
      QJsonObject{{"mode", "custom"}, {"address", "http://nas.example.com:8096/"}, {"serverId", "0a1b2c3d-4e5f-6071-8293-a4b5c6d7e8f9"}},
      QJsonObject{{"mode", "custom"}, {"address", "https://nas.example.com/emby/"}, {"serverId", "second"}},
      QJsonObject{{"mode", "tigerest"}, {"address", "https://own.example/"}}}}}).toJson());
    QCOMPARE(storedId(servers, QUrl("https://nas.example.com:443/emby")), QStringLiteral("second"));
    QVERIFY(storedId(servers, QUrl("https://nas.example.com")).isEmpty());
    QVERIFY(storedId(servers, QUrl("http://nas.example.com")).isEmpty());
    QVERIFY(storedId(servers, QUrl("https://own.example")).isEmpty());
    QVERIFY(storedId("damaged", QUrl("https://own.example")).isEmpty());
    QVERIFY(sameId("0A1B2C3D4E5F60718293A4B5C6D7E8F9", storedId(servers, QUrl("http://nas.example.com:8096/"))));
    QVERIFY(!sameId("", ""));
  }

  // The page that did not come ----------------------------------------------------------------
  void aPageThatComes()
  {
    Watch test;
    AddressPage page(&test.watch, find);
    QSignalSpy loads(&page, &AddressPage::loadAgain);
    page.started(QUrl("https://nas.example.com/web/index.html"));
    page.loaded();
    QTest::qWait(100);
    QCOMPARE(test.stage->rounds, 0);
    // Slow, and the server is there: nothing happens to the attempt.
    test.stage->says = {{"198.51.100.10"}};
    test.stage->hosts["198.51.100.10"] = QJsonObject{{"certificate", "valid"}};
    page.started(QUrl("https://nas.example.com/web/index.html"));
    QTest::qWait(200);
    QCOMPARE(test.stage->rounds, 1);
    QCOMPARE(loads.count(), 0);
    QCOMPARE(page.text(), QString());
    page.loaded();
    // The chooser and other pages are no server's.
    page.started(QUrl("qrc:/web-client/extension/find-webclient.html"));
    page.failed(QUrl("qrc:/web-client/extension/find-webclient.html"), -6);
    QTest::qWait(100);
    QCOMPARE(test.stage->rounds, 1);
  }

  void aPageAtTheOldAddress()
  {
    Watch test;
    AddressPage page(&test.watch, find);
    page.setWatched(true);
    QSignalSpy loads(&page, &AddressPage::loadAgain);
    test.stage->says = {{"198.51.100.10"}, {"198.51.100.20"}};
    test.stage->hosts["198.51.100.20"] = QJsonObject{{"certificate", "valid"}};
    page.started(QUrl("https://nas.example.com/web/index.html"));
    page.failed(QUrl("https://nas.example.com/web/index.html"), -118);
    QCOMPARE(page.text(), AddressPage::trying());
    QTRY_COMPARE(loads.count(), 1);
    QCOMPARE(test.stage->renewed, 1);
    // It fails again: once for each round, and the next one is not due.
    page.started(QUrl("https://nas.example.com/web/index.html"));
    QCOMPARE(page.text(), AddressPage::trying());
    page.failed(QUrl("https://nas.example.com/web/index.html"), -118);
    QTRY_COMPARE(page.text(), AddressPage::away());
    QTest::qWait(300);
    QCOMPARE(loads.count(), 1);
    QCOMPARE(test.stage->rounds, 1);
    // F5 begins at once.
    page.started(QUrl("https://nas.example.com/web/index.html"));
    page.failed(QUrl("https://nas.example.com/web/index.html"), -118);
    QTRY_COMPARE(loads.count(), 2);
    page.started(QUrl("https://nas.example.com/web/index.html"));
    page.loaded();
    QCOMPARE(page.text(), QString());
  }

  // The page still hangs at the old address when the new one has proved good. The web engine gives the first attempt
  // up without a word, and the next thing heard is what became of the second.
  void aPageThatHangs()
  {
    Watch test;
    AddressPage page(&test.watch, find);
    page.setWatched(true);
    QSignalSpy loads(&page, &AddressPage::loadAgain);
    test.stage->says = {{"198.51.100.10"}, {"198.51.100.20"}};
    test.stage->hosts["198.51.100.20"] = QJsonObject{{"certificate", "valid"}};
    const QUrl address("https://nas.example.com/web/index.html");
    page.started(address);
    QTRY_COMPARE(loads.count(), 1);
    QCOMPARE(loads.first().first().toUrl(), address);
    page.failed(address, -118);
    QTRY_COMPARE(page.text(), AddressPage::away());
    QTest::qWait(300);
    QCOMPARE(loads.count(), 1);
    QCOMPARE(test.stage->rounds, 1);
    // F5 is the viewer's again.
    page.started(address);
    page.failed(address, -118);
    QTRY_COMPARE(loads.count(), 2);
    page.loaded();
    page.started(address);
    page.failed(address, -118);
    QTRY_COMPARE(loads.count(), 3);
  }

  void aServerThatComesBack()
  {
    Limits limits = quick();
    limits.retryAfterS = {1, 1, 1};
    Watch test(limits);
    AddressPage page(&test.watch, find);
    QSignalSpy loads(&page, &AddressPage::loadAgain);
    test.stage->says = {{"198.51.100.10"}};
    page.started(QUrl("https://nas.example.com/web/index.html"));
    page.failed(QUrl("https://nas.example.com/web/index.html"), -102);
    QTRY_COMPARE(page.text(), AddressPage::away());
    // Nobody looks: no repeat by itself.
    QTest::qWait(1300);
    QCOMPARE(test.stage->rounds, 1);
    page.setWatched(true);
    QTRY_COMPARE_WITH_TIMEOUT(test.stage->rounds, 2, 2000);
    QTRY_COMPARE(page.text(), AddressPage::away());
    test.stage->hosts["198.51.100.10"] = QJsonObject{{"certificate", "valid"}};
    QTRY_COMPARE_WITH_TIMEOUT(loads.count(), 1, 3000);
    QCOMPARE(test.stage->rounds, 3);
  }

  void whatIsSaid()
  {
    Watch test;
    AddressPage page(&test.watch, find);
    page.setWatched(true);
    const auto fail = [&](const char* address, int code) {
      page.started(QUrl(QLatin1String(address)));
      page.failed(QUrl(QLatin1String(address)), code);
    };
    // An answer of the server, or a load that was broken off, says nothing about its address.
    for (int code : {500, -3, -201, -310})
    {
      fail("https://nas.example.com/web/index.html", code);
      QTest::qWait(30);
      QCOMPARE(page.text(), QString());
    }
    QCOMPARE(test.stage->rounds, 0);
    test.stage->noNetwork = true;
    fail("https://nas.example.com/web/index.html", -106);
    QTRY_COMPARE(page.text(), AddressPage::offline());
    test.stage->noNetwork = false;
    test.stage->proxied = true;
    test.stage->says = {{"198.51.100.10"}};
    test.stage->hosts["198.51.100.10"] = QJsonObject{{"certificate", "valid"}};
    fail("https://nas.example.com/web/index.html", -118);
    QTRY_COMPARE(page.text(), AddressPage::proxy());
    // Over http without a stored id nothing can be proved, so nothing is promised.
    test.stage->proxied = false;
    test.stage->hosts["198.51.100.10"] = QJsonObject{{"id", "server-1"}};
    fail("http://unknown.example.com/web/index.html", -118);
    QCOMPARE(page.text(), AddressPage::trying());
    QTRY_COMPARE(page.text(), QString());
    page.left();
    QCOMPARE(page.text(), QString());
  }

private:
  static AddressWatch::Question find(const QUrl& page)
  {
    AddressWatch::Question question;
    if (page.scheme().startsWith("http")) question.base = page.resolved(QUrl("/"));
    return question;
  }
};

QTEST_GUILESS_MAIN(TestAddressWatch)
#include "test_address_watch.moc"
