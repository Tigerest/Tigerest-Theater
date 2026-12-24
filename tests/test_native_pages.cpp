#include <QtTest/QtTest>
#include <QJSEngine>
#include <QJsonDocument>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlExpression>

#include "ui/NativePages.h"

// The C++ half of the bridge (src/ui/NativePages.h) against a page that says whatever it likes.
class TestNativePages : public QObject
{
  Q_OBJECT
private slots:
  void init();
  void cleanup();
  void onlyTheShownPageMayAttach_data();
  void onlyTheShownPageMayAttach();
  void theRestOfAttach();
  void connectsWithTheFirstPublish();
  void anotherDocumentIsAnotherEpoch();
  void aPageOnItsWayOut();
  void topics();
  void requests();
  void refusals();
  void timesOut();
  void accountChanges();
  void rawConsumers();
  void coveringReachesThePage();
  void failsOnce();
  void startupCover();
  void fromQml();

private:
  QVariantMap attach(const QVariantMap& more = {});
  int connected();
  std::unique_ptr<NativePages> pages;
  QUrl address;
};

static QVariantMap map(const QVariant& value) { return value.toMap(); }

void TestNativePages::init()
{
  pages = std::make_unique<NativePages>();
  address = QUrl("https://emby.example/web/index.html#!/home");
  pages->setPageAddress([this] { return address; });
}

void TestNativePages::cleanup() { pages.reset(); }

QVariantMap TestNativePages::attach(const QVariantMap& more)
{
  QVariantMap info{{"protocol", 1}, {"kind", "emby"}, {"version", "4.9.3.0"}, {"origin", "https://emby.example"},
                   {"methods", QStringList{"play", "open", "back", "menuRun", "home.load", "wall.text"}}};
  info.insert(more);
  return pages->attach(info);
}

int TestNativePages::connected()
{
  const int epoch = attach().value("epoch").toInt();
  pages->publish(epoch, "session", R"({"key":"a|s|u","signedIn":true})");
  return epoch;
}

void TestNativePages::onlyTheShownPageMayAttach_data()
{
  QTest::addColumn<QString>("shown");
  QTest::addColumn<QString>("said");
  QTest::addColumn<bool>("accepted");
  QTest::newRow("same") << "https://emby.example/web/index.html" << "https://emby.example" << true;
  QTest::newRow("default port") << "https://emby.example:443/web/" << "https://emby.example" << true;
  QTest::newRow("own port") << "http://10.0.0.2:8096/web/" << "http://10.0.0.2:8096" << true;
  QTest::newRow("other host") << "https://emby.example/" << "https://other.example" << false;
  QTest::newRow("other port") << "http://10.0.0.2:8096/web/" << "http://10.0.0.2:8097" << false;
  QTest::newRow("other scheme") << "http://emby.example/" << "https://emby.example" << false;
  QTest::newRow("chooser") << "qrc:///web-client/extension/find-webclient.html" << "qrc://" << false;
  QTest::newRow("blank") << "about:blank" << "null" << false;
  QTest::newRow("nothing said") << "https://emby.example/" << "" << false;
}

void TestNativePages::onlyTheShownPageMayAttach()
{
  QFETCH(QString, shown);
  QFETCH(QString, said);
  QFETCH(bool, accepted);
  address = QUrl(shown);
  const auto answer = attach({{"origin", said}});
  QCOMPARE(answer.value("accepted").toBool(), accepted);
  QCOMPARE(answer.value("epoch").toInt() > 0, accepted);
  if (!accepted)
    QCOMPARE(answer.value("reason").toString(), "address");
}

void TestNativePages::theRestOfAttach()
{
  QCOMPARE(attach({{"protocol", 2}}).value("reason").toString(), "protocol");
  QCOMPARE(attach({{"kind", "plex"}}).value("reason").toString(), "kind");
  QVERIFY(attach({{"kind", "jellyfin"}}).value("accepted").toBool());
  pages->setSwitch(false);
  QVERIFY(!pages->host()->enabled());
  QCOMPARE(attach().value("reason").toString(), "off");
  pages->setSwitch(true);
  QVERIFY(attach().value("accepted").toBool());
  pages->setPageAddress({});
  QCOMPARE(attach().value("reason").toString(), "address");
}

void TestNativePages::connectsWithTheFirstPublish()
{
  auto* host = pages->host();
  QSignalSpy asked(pages.get(), &NativePages::requested);
  const int epoch = attach().value("epoch").toInt();
  // The answer of attach has not reached the page yet: nothing may be asked of it.
  QVERIFY(!host->connected());
  bool ok = true;
  QVariant result;
  pages->request("play", {}, [&](bool o, const QVariant& r) { ok = o; result = r; });
  QCOMPARE(asked.size(), 0);
  QTRY_COMPARE(map(result).value("code").toString(), "gone");
  QVERIFY(!ok);

  // Whoever hears `connected` already finds the session.
  bool signedIn = false;
  connect(host, &NativePagesHost::connectedChanged, this, [&] { signedIn = host->session().value("signedIn").toBool(); });
  pages->publish(epoch, "session", R"({"key":"a|s|u","signedIn":true})");
  QVERIFY(host->connected() && signedIn);
  QCOMPARE(host->epoch(), epoch);
}

void TestNativePages::anotherDocumentIsAnotherEpoch()
{
  auto* host = pages->host();
  const int first = connected();
  pages->publish(first, "view", R"({"name":"home","phase":"shown"})");
  QString code;
  const QString id = pages->request("open", {{"to", "home"}}, [&](bool, const QVariant& r) { code = map(r).value("code").toString(); });
  QSignalSpy reset(host, &NativePagesHost::reset);
  const int second = attach().value("epoch").toInt();
  QCOMPARE(second, first + 1);
  QCOMPARE(code, "gone");
  QCOMPARE(reset.size(), 1);
  QVERIFY(!host->connected() && host->view().isEmpty() && host->session().isEmpty());
  // The old document is still talking.
  pages->publish(first, "view", R"({"name":"wall"})");
  pages->answer(first, id, true, "{}");
  QVERIFY(!host->connected() && host->view().isEmpty());
  pages->publish(second, "view", R"({"name":"item"})");
  QCOMPARE(host->view().value("name").toString(), "item");
  // A document of another server in the same view cannot go on with a guessed epoch.
  address = QUrl("https://other.example/");
  pages->publish(second, "view", R"({"name":"wall"})");
  QCOMPARE(host->view().value("name").toString(), "item");
}

void TestNativePages::aPageOnItsWayOut()
{
  auto* host = pages->host();
  const int epoch = connected();
  host->setCovering(true, "home");
  QVERIFY(host->covering());
  QString code;
  pages->request("open", {}, [&](bool, const QVariant& r) { code = map(r).value("code").toString(); });
  QSignalSpy told(pages.get(), &NativePages::covering);
  host->pageLeaving();
  QVERIFY(!host->connected() && !host->covering());
  QCOMPARE(code, "gone");
  QCOMPARE(told.size(), 0); // it hides its own pages until it is gone
  pages->publish(epoch, "view", R"({"name":"wall"})");
  QVERIFY(!host->connected());
  // It was a download, not another page.
  host->pageStayed();
  QVERIFY(host->connected() && host->covering());
  QCOMPARE(host->view().value("name").toString(), "wall");
}

void TestNativePages::topics()
{
  for (const char* name : {"session", "view", "item", "overlay", "playback", "userData", "library", "tour", "bar", "prefs", "home.model", "wall.works", "work.section"})
    QVERIFY2(NativePages::topicAllowed(name), name);
  for (const char* name : {"", "home", "home.", "home.a.b", "Home.model", "other.x", "wall.1", "wall.works ", "wall.works\n", "work.<b>"})
    QVERIFY2(!NativePages::topicAllowed(name), name);
  QVERIFY(!NativePages::topicAllowed("wall." + QString(41, 'a')));

  auto* host = pages->host();
  const int epoch = connected();
  QSignalSpy heard(host, &NativePagesHost::message);
  QTest::ignoreMessage(QtWarningMsg, "Native pages: unknown topic settings");
  pages->publish(epoch, "settings", "{}");
  pages->publish(epoch, "settings", "{}"); // said once
  QTest::ignoreMessage(QtWarningMsg, "Native pages: not JSON: item");
  pages->publish(epoch, "item", "{\"a\":");
  QTest::ignoreMessage(QtWarningMsg, "Native pages: not an object: view");
  pages->publish(epoch, "view", "[1]");
  QTest::ignoreMessage(QtWarningMsg, "Native pages: dropped, too large: item");
  pages->publish(epoch, "item", "\"" + QString(NativePages::MaxText, 'x') + "\"");
  QCOMPARE(heard.size(), 0);
  pages->publish(epoch, "item", R"({"item":{"Id":"7","RunTimeTicks":14400000000}})");
  pages->publish(epoch, "home.rows", "[1,2]");
  QCOMPARE(heard.size(), 2);
  QCOMPARE(heard.at(0).at(0).toString(), "item");
  QCOMPARE(map(map(heard.at(0).at(1)).value("item")).value("RunTimeTicks").toLongLong(), 14400000000LL);
  QCOMPARE(heard.at(1).at(1).toList().size(), 2);

  // The same state again is not news.
  QSignalSpy seen(host, &NativePagesHost::overlayChanged);
  pages->publish(epoch, "overlay", R"({"open":true,"input":true})");
  pages->publish(epoch, "overlay", R"({"input":true,"open":true})");
  QCOMPARE(seen.size(), 1);
  QVERIFY(host->overlay().value("open").toBool());
}

void TestNativePages::requests()
{
  const int epoch = connected();
  static const QRegularExpression form("^[a-zA-Z0-9-]{1,80}$");
  QSignalSpy asked(pages.get(), &NativePages::requested);
  bool ok = false;
  QVariant result;
  int calls = 0;
  const auto done = [&](bool o, const QVariant& r) { ok = o; result = r; ++calls; };
  const QString id = pages->request("play", {{"id", "42"}, {"position", 14400000000.0}}, done);
  QVERIFY(form.match(id).hasMatch());
  QCOMPARE(asked.size(), 1);
  QCOMPARE(asked.at(0).at(0).toInt(), epoch);
  QCOMPARE(asked.at(0).at(1).toString(), id);
  QCOMPARE(asked.at(0).at(2).toString(), "play");
  const auto sent = QJsonDocument::fromJson(asked.at(0).at(3).toString().toUtf8()).object();
  QCOMPARE(sent.value("id").toString(), "42");
  QCOMPARE(sent.value("position").toInteger(), 14400000000LL);
  pages->answer(epoch, "n1-99", true, "{}");
  pages->answer(epoch + 1, id, true, "{}");
  QCOMPARE(calls, 0);
  pages->answer(epoch, id, true, R"({"accepted":true})");
  pages->answer(epoch, id, true, "{}");
  QCOMPARE(calls, 1);
  QVERIFY(ok && map(result).value("accepted").toBool());

  // Any JSON value is an answer.
  pages->answer(epoch, pages->request("back", {}, done), true, "false");
  QVERIFY(ok);
  QCOMPARE(result, QVariant(false));
  pages->answer(epoch, pages->request("back", {}, done), true, "null");
  QVERIFY(ok && result.isNull());
  pages->answer(epoch, pages->request("back", {}, done), false, R"({"code":"signed-out","message":"x"})");
  QVERIFY(!ok);
  QCOMPARE(map(result).value("code").toString(), "signed-out");
  pages->answer(epoch, pages->request("back", {}, done), true, "{oops");
  QCOMPARE(map(result).value("code").toString(), "failed");
  pages->answer(epoch, pages->request("back", {}, done), true, "\"" + QString(NativePages::MaxText, 'x') + "\"");
  QCOMPARE(map(result).value("code").toString(), "too-large");

  // Cancelled: the page hears it, the callback never.
  QSignalSpy cancelled(pages.get(), &NativePages::cancelled);
  calls = 0;
  const QString dropped = pages->request("play", {}, done);
  pages->cancel(dropped);
  pages->cancel("n1-99");
  pages->answer(epoch, dropped, true, "{}");
  QCOMPARE(calls, 0);
  QCOMPARE(cancelled.size(), 1);
  QCOMPARE(cancelled.at(0).at(1).toString(), dropped);
}

void TestNativePages::refusals()
{
  connected();
  QSignalSpy asked(pages.get(), &NativePages::requested);
  const auto codeOf = [&](const QString& method, const QVariantMap& args) {
    QString code;
    bool before = true;
    pages->request(method, args, [&](bool, const QVariant& r) { code = map(r).value("code").toString(); QVERIFY(!before); });
    before = false; // never while the caller still waits for the id
    [&] { QTRY_VERIFY(!code.isEmpty()); }();
    return code;
  };
  QTest::ignoreMessage(QtWarningMsg, "Native pages: unknown method eval");
  QCOMPARE(codeOf("eval", {}), "invalid");
  QCOMPARE(codeOf("download", {}), "unavailable"); // known here, not offered by this page
  QCOMPARE(codeOf("wall.preset", {}), "unavailable");
  QCOMPARE(codeOf("play", {{"id", QString(NativePages::MaxArguments, 'x')}}), "too-large");
  QCOMPARE(asked.size(), 0);
  for (int i = 0; i < NativePages::MaxPending; ++i)
    pages->request("menuRun", {}, {});
  QCOMPARE(asked.size(), NativePages::MaxPending);
  QCOMPARE(codeOf("play", {}), "busy");
}

void TestNativePages::timesOut()
{
  const int epoch = connected();
  QSignalSpy cancelled(pages.get(), &NativePages::cancelled);
  QVariant result;
  int calls = 0;
  const QString id = pages->request("open", {}, [&](bool, const QVariant& r) { result = r; ++calls; }, 30);
  QTest::ignoreMessage(QtWarningMsg, "Native pages: no answer to open");
  QTRY_COMPARE(calls, 1);
  QCOMPARE(map(result).value("code").toString(), "timeout");
  QCOMPARE(cancelled.at(0).at(1).toString(), id);
  pages->answer(epoch, id, true, "{}");
  QCOMPARE(calls, 1);
  QCOMPARE(NativePages::timeoutFor("play"), 5000);
  QCOMPARE(NativePages::timeoutFor("open"), 30000); // a disk of the server may have to wake up
  QCOMPARE(NativePages::timeoutFor("menuRun"), 0); // Emby's own dialog may stay open
  QCOMPARE(NativePages::timeoutFor("wall.text"), 30000);
}

void TestNativePages::accountChanges()
{
  auto* host = pages->host();
  const int epoch = connected();
  pages->publish(epoch, "prefs", R"({"motion":"calm"})");
  pages->publish(epoch, "view", R"({"name":"home"})");
  host->setCovering(true, "home");
  QSignalSpy reset(host, &NativePagesHost::reset);
  // The same account again.
  pages->publish(epoch, "session", R"({"key":"a|s|u","signedIn":true,"serverName":"x"})");
  QCOMPARE(reset.size(), 0);
  QString code;
  pages->request("open", {}, [&](bool, const QVariant& r) { code = map(r).value("code").toString(); });
  pages->publish(epoch, "session", R"({"key":"a|s|other","signedIn":true})");
  QCOMPARE(reset.size(), 1);
  QCOMPARE(code, "signed-out");
  QVERIFY(host->connected() && !host->covering() && host->view().isEmpty());
  QCOMPARE(host->session().value("key").toString(), "a|s|other");
  QCOMPARE(host->prefs().value("motion").toString(), "calm");
  // The page is gone before the account is: who hears of the account finds no page to cover the web page for.
  pages->publish(epoch, "view", R"({"name":"home"})");
  QStringList order;
  QObject watch;
  connect(host, &NativePagesHost::sessionChanged, &watch, [&] { order << (host->view().isEmpty() ? "no page" : "a page"); });
  pages->publish(epoch, "session", R"({"key":"","signedIn":false})");
  QCOMPARE(reset.size(), 2);
  QVERIFY2(!order.isEmpty() && !order.contains("a page"), qPrintable(order.join(", ")));
  pages->publish(epoch, "session", R"({"key":"a|s|u","signedIn":true})");
  QCOMPARE(reset.size(), 2);
}

void TestNativePages::rawConsumers()
{
  auto* host = pages->host();
  const int epoch = connected();
  QSignalSpy heard(host, &NativePagesHost::message);
  QStringList got;
  const auto take = [&](const QString& topic, const QByteArray& json) { got << topic + QString::fromUtf8(json); };
  pages->publish(epoch, "wall.works", R"({"rev":1,"名":"字"})");
  pages->publish(epoch, "wall.view", R"({"seq":1})");
  pages->publish(epoch, "wall.view", R"({"seq":2})");
  QCOMPARE(heard.size(), 3);
  auto context = std::make_unique<QObject>();
  pages->setRawConsumer("wall.works", take, context.get());
  pages->setRawConsumer("wall.view", take, context.get());
  QVERIFY(got.isEmpty()); // the consumer may still be in its constructor
  QTRY_COMPARE(got, QStringList({R"(wall.works{"rev":1,"名":"字"})", R"(wall.view{"seq":2})"}));
  pages->publish(epoch, "wall.view", R"({"seq":3})");
  QCOMPARE(got.last(), R"(wall.view{"seq":3})");
  QCOMPARE(heard.size(), 3);
  // A library of more than ten thousand films is one message.
  pages->publish(epoch, "wall.works", "\"" + QString(NativePages::MaxText, 'x') + "\"");
  QCOMPARE(got.last().size(), qsizetype(10 + 2 + NativePages::MaxText));
  QTest::ignoreMessage(QtWarningMsg, "Native pages: dropped, too large: wall.works");
  pages->publish(epoch, "wall.works", "\"" + QString(NativePages::MaxWall, 'x') + "\"");
  QCOMPARE(got.size(), 4);
  pages->publish(epoch, "wall.strip", "{}");
  QCOMPARE(heard.size(), 4);
  // What arrived before its turn came is not told twice.
  got.clear();
  pages->setRawConsumer("wall.view", take, context.get());
  pages->publish(epoch, "wall.view", R"({"seq":4})");
  QCoreApplication::processEvents();
  QCOMPARE(got, QStringList{R"(wall.view{"seq":4})"});
  context.reset();
  got.clear();
  pages->publish(epoch, "wall.view", R"({"seq":5})");
  QVERIFY(got.isEmpty());
  QCOMPARE(heard.size(), 5);
  // Another account's works are never handed over.
  pages->publish(epoch, "session", R"({"key":"a|s|other","signedIn":true})");
  pages->setRawConsumer("wall.works", take);
  QCoreApplication::processEvents();
  QVERIFY(got.isEmpty());
}

void TestNativePages::coveringReachesThePage()
{
  auto* host = pages->host();
  QSignalSpy told(pages.get(), &NativePages::covering);
  host->setCovering(true, "home"); // before anybody is there
  QVERIFY(!host->covering());
  const int epoch = connected();
  QVERIFY(!host->covering()); // reset took it back
  host->setCovering(true, "home");
  host->setCovering(true, "home");
  host->setCovering(true, "wall");
  QCOMPARE(told.size(), 2);
  QCOMPARE(told.at(0), QVariantList({epoch, true, "home"}));
  QCOMPARE(told.at(1), QVariantList({epoch, true, "wall"}));
  // Professional mode or a failed page: the window comes first, whatever the stage says.
  host->setBlocked(true);
  QVERIFY(!host->covering());
  QCOMPARE(told.at(2), QVariantList({epoch, false, ""}));
  host->setBlocked(false);
  QCOMPARE(told.at(3), QVariantList({epoch, true, "wall"}));
  host->setCovering(false);
  QCOMPARE(told.size(), 5);
}

void TestNativePages::failsOnce()
{
  auto* host = pages->host();
  connected();
  host->setCovering(true, "home");
  QSignalSpy told(pages.get(), &NativePages::covering);
  QSignalSpy switched(host, &NativePagesHost::enabledChanged);
  QTest::ignoreMessage(QtWarningMsg, "Native pages are off, the web pages are used: no texture arrays");
  host->fail("no texture arrays");
  host->fail("again");
  QCOMPARE(switched.size(), 1);
  QVERIFY(!host->enabled() && !host->covering());
  QCOMPARE(told.size(), 1);
  QCOMPARE(attach().value("reason").toString(), "stage");
  pages->setSwitch(false);
  pages->setSwitch(true);
  QVERIFY(!host->enabled());
}

void TestNativePages::startupCover()
{
  auto* host = pages->host();
  QVERIFY(host->expected()); // nobody knows yet
  attach({{"kind", "plex"}});
  QVERIFY(!host->expected());
  host->pageLeaving();
  QVERIFY(host->expected());
  const int epoch = attach().value("epoch").toInt();
  pages->publish(epoch, "session", R"({"signedIn":false})");
  QVERIFY(host->expected()); // it says so at first in any case
  pages->publish(epoch, "view", R"({"name":"login"})");
  QVERIFY(!host->expected());
  pages->publish(epoch, "session", R"({"key":"a|s|u","signedIn":true})");
  pages->publish(epoch, "view", R"({"name":"home"})");
  QVERIFY(host->expected());
  pages->publish(epoch, "view", R"({"name":"other"})");
  QVERIFY(!host->expected());
  pages->publish(epoch, "view", R"({"name":"home"})");
  QVERIFY(host->expected());
  pages->setSwitch(false);
  QVERIFY(!host->expected());
}

void TestNativePages::fromQml()
{
  QQmlEngine engine;
  engine.rootContext()->setContextProperty("nativePages", pages->host());
  QObject box;
  engine.rootContext()->setContextProperty("box", &box);
  const int epoch = connected();
  const auto run = [&](const QString& code) {
    QQmlExpression expression(engine.rootContext(), nullptr, code);
    const QVariant value = expression.evaluate();
    if (expression.hasError())
      qWarning() << expression.error().toString();
    return value;
  };
  QSignalSpy asked(pages.get(), &NativePages::requested);
  run(R"(nativePages.call("open", {to: "item", item: {Id: "7", Tags: ["a", "b"]}, n: 3}, (ok, result) => { box.objectName = ok + ":" + result.list[1].name }))");
  QCOMPARE(asked.size(), 1);
  const auto sent = QJsonDocument::fromJson(asked.at(0).at(3).toString().toUtf8()).object();
  QCOMPARE(sent.value("item").toObject().value("Tags").toArray().at(1).toString(), "b");
  QCOMPARE(sent.value("n").toInt(), 3);
  pages->answer(epoch, asked.at(0).at(1).toString(), true, R"({"list":[{"name":"x"},{"name":"y"}]})");
  QCOMPARE(box.objectName(), "true:y");
  // Without arguments, without a callback, and with one that throws.
  pages->answer(epoch, run(R"(nativePages.call("back"))").toString(), true, "{}");
  QTest::ignoreMessage(QtWarningMsg, QRegularExpression("Native pages: the answer of back failed.*TypeError"));
  pages->answer(epoch, run(R"(nativePages.call("back", {}, (ok, result) => result.nothing.here))").toString(), true, "{}");
  QCOMPARE(run("nativePages.session.signedIn").toBool(), true);
  QCOMPARE(run("nativePages.overlay.open === true").toBool(), false);
  QVERIFY(run("nativePages.hostActions.includes('back')").toBool());
}

QTEST_GUILESS_MAIN(TestNativePages)
#include "test_native_pages.moc"
