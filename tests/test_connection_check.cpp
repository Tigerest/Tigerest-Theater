#include <QtTest/QtTest>
#include <QTcpServer>

#include "../src/player/ConnectionCheck.h"
#include "../src/utils/ReportDiagnostics.h"

class TestConnectionCheck : public QObject
{
  Q_OBJECT

  // The one line of a check, or nothing within the time.
  static QString check(const QUrl& url, int limitMs = 3000)
  {
    QObject owner;
    QStringList lines;
    ConnectionCheck::run(url, &owner, [&](const QString& line) { lines << line; }, limitMs);
    QElapsedTimer clock;
    clock.start();
    while (lines.isEmpty() && clock.elapsed() < limitMs + 2000)
      QTest::qWait(10);
    QTest::qWait(50);
    return lines.size() == 1 ? lines.first() : QStringLiteral("%1 lines").arg(lines.size());
  }

private slots:
  // What the libmpv of 3.3.9 logs with prefix "curl" before "loading failed".
  void causeOfAFailedLoad_data()
  {
    QTest::addColumn<QByteArray>("prefix");
    QTest::addColumn<QByteArray>("text");
    QTest::addColumn<QString>("cause");
    QTest::addColumn<bool>("connection");
    QTest::newRow("no answer") << QByteArray("curl") << QByteArray("error: Timeout was reached\n") << "Timeout was reached" << true;
    QTest::newRow("refused") << QByteArray("curl") << QByteArray("error: Could not connect to server\n") << "Could not connect to server" << true;
    QTest::newRow("no such name") << QByteArray("curl") << QByteArray("error: Could not resolve hostname\n") << "Could not resolve hostname" << true;
    QTest::newRow("404") << QByteArray("curl") << QByteArray("HTTP error 404\n") << "HTTP error 404" << false;
    QTest::newRow("other words of curl") << QByteArray("curl") << QByteArray("Stream error in the HTTP/2 framing layer, retrying (#1)\n") << "" << false;
    QTest::newRow("another module") << QByteArray("stream") << QByteArray("error: Timeout was reached\n") << "" << false;
  }
  void causeOfAFailedLoad()
  {
    QFETCH(QByteArray, prefix);
    QFETCH(QByteArray, text);
    QFETCH(QString, cause);
    QFETCH(bool, connection);
    QCOMPARE(ConnectionCheck::cause(prefix.constData(), text.constData()), cause);
    QCOMPARE(ConnectionCheck::isConnectionFault(cause), connection);
  }

  void saysWhetherANewConnectionIsAnswered()
  {
    QTcpServer server;
    QVERIFY(server.listen(QHostAddress::LocalHost));
    const quint16 port = server.serverPort();
    const QUrl url(QStringLiteral("http://127.0.0.1:%1/emby/Videos/1234/stream.mkv?api_key=private").arg(port));
    const QString answered = check(url);
    QVERIFY2(QRegularExpression("^Connection check: system proxy (none|manual|script|automatic detection only|unknown), "
                                "proxy variable (not )?set, new direct connection answered after \\d+ ms$").match(answered).hasMatch(), qPrintable(answered));
    // Nothing of the address, and nothing the report would take out again.
    for (const char* secret : {"127.0.0.1", "emby", "1234", "private"})
      QVERIFY2(!answered.contains(QLatin1String(secret)), qPrintable(answered));
    QCOMPARE(ReportDiagnostics::sanitize(answered), answered);

    server.close();
    const QString refused = check(url, 4000);
    QVERIFY2(refused.contains("new direct connection was refused after") || refused.contains("got no answer within"), qPrintable(refused));
  }

  void givesUp()
  {
    // Reserved for documentation: nobody answers. Some networks refuse it at once, and a proxy that takes
    // all of the machine's traffic answers for everybody.
    const QString line = check(QUrl(QStringLiteral("https://192.0.2.1/video.mkv")), 300);
    QVERIFY2(line.contains("got no answer within") || line.contains("failed after") || line.contains("was refused after") || line.contains("answered after"), qPrintable(line));
  }

  void asksNothingForAFile()
  {
    QStringList lines;
    ConnectionCheck::run(QUrl::fromLocalFile("C:/video.mkv"), this, [&](const QString& line) { lines << line; }, 100);
    ConnectionCheck::run(QUrl("memory://x"), this, [&](const QString& line) { lines << line; }, 100);
    QTest::qWait(250);
    QVERIFY(lines.isEmpty());
  }
};

QTEST_GUILESS_MAIN(TestConnectionCheck)
#include "test_connection_check.moc"
