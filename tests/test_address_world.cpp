#include <QtTest/QtTest>
#include <QSslConfiguration>
#include <QSslKey>
#include <QSslServer>
#include <QSslSocket>
#include <QTcpServer>
#include <QTcpSocket>

#include "system/AddressWorld.h"

using namespace AddressRules;

namespace
{
// Made for this test with openssl, one key for all: signed by ca.pem for nas.example.com (server) and other.example.com
// (other), by nobody (self), and past its time (expired). No machine trusts them.
const QString Certs = QStringLiteral(FIXTURES "/address-certs/");

QSslConfiguration serverTls(const QString& certificate)
{
  QFile key(Certs + "key.pem");
  if (!key.open(QIODevice::ReadOnly)) qFatal("no key");
  auto tls = QSslConfiguration::defaultConfiguration();
  tls.setLocalCertificate(QSslCertificate::fromPath(Certs + certificate).value(0));
  tls.setPrivateKey(QSslKey(&key, QSsl::Rsa));
  return tls;
}

// Writes down every byte it is sent, and says what it is told to.
struct Server
{
  QSslServer secure;
  QTcpServer plain;
  QList<QByteArray> heard;
  QByteArray says;
  int connections = 0;
  QTcpServer& server;

  explicit Server(const QByteArray& answer, const QString& certificate = {}) : says(answer), server(certificate.isEmpty() ? plain : secure)
  {
    if (!certificate.isEmpty()) secure.setSslConfiguration(serverTls(certificate));
    QObject::connect(&server, &QTcpServer::pendingConnectionAvailable, &server, [this] { take(); });
    if (!server.listen(QHostAddress::LocalHost)) qFatal("no port");
  }
  void take()
  {
    while (QTcpSocket* socket = server.nextPendingConnection())
    {
      ++connections;
      const int at = int(heard.size());
      heard.append(QByteArray());
      const auto read = [this, socket, at] {
        heard[at] += socket->readAll();
        if (!heard[at].endsWith("\r\n\r\n") || says.isEmpty()) return;
        socket->write(says);
        socket->disconnectFromHost();
      };
      QObject::connect(socket, &QTcpSocket::readyRead, socket, read);
      if (socket->bytesAvailable()) read();
    }
  }
  QUrl base(const char* scheme, const char* host = "nas.example.com", const char* path = "") const
  {
    return QUrl(QStringLiteral("%1://%2:%3%4").arg(QLatin1String(scheme), QLatin1String(host)).arg(server.serverPort()).arg(QLatin1String(path)));
  }
};

QByteArray answer(const QByteArray& body, const QByteArray& head = "HTTP/1.1 200 OK\r\n")
{
  return head + "Content-Type: application/json\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\nConnection: close\r\n\r\n" + body;
}
const QByteArray Emby = answer("{\"ServerName\":\"NAS\",\"Id\":\"server-1\"}");
const char* const Here = "127.0.0.1";
}

class TestAddressWorld : public QObject
{
  Q_OBJECT

  int m_renewed = 0;
  std::unique_ptr<SystemAddressWorld> world(bool anyCertificate = false, int proofMs = 0)
  {
    SystemAddressWorld::Setup setup;
    setup.userAgent = [] { return QByteArray("TigerestTheater/test"); };
    setup.tls = [anyCertificate] {
      auto tls = QSslConfiguration::defaultConfiguration();
      if (anyCertificate) tls.setPeerVerifyMode(QSslSocket::VerifyNone);
      else tls.setCaCertificates(QSslCertificate::fromPath(Certs + "ca.pem"));
      return tls;
    };
    setup.renewPage = [this] { ++m_renewed; };
    if (proofMs) setup.limits.proofTimeoutMs = proofMs;
    return std::make_unique<SystemAddressWorld>(setup);
  }
  static Seen look(SystemAddressWorld& world, const QUrl& base, const QString& address, const Known& known = {}, qint64* took = nullptr)
  {
    Seen seen;
    bool told = false;
    QElapsedTimer clock;
    clock.start();
    world.look(base, address, known, [&](const Seen& what) { if (told) qFatal("told twice"); told = true; seen = what; });
    if (!QTest::qWaitFor([&] { return told; }, 12000)) qFatal("nothing was told");
    if (took) *took = clock.elapsed();
    QTest::qWait(30);
    return seen;
  }

private slots:
  void initTestCase()
  {
    qInfo() << "TLS by" << QSslSocket::activeBackend();
    QVERIFY(QSslSocket::supportsSsl());
  }

  // THE rule: whoever has the address now learns nothing about the viewer before he has proved to be the server.
  void nothingSecretIsSent()
  {
    Server http(Emby);
    auto own = world();
    QUrl base = http.base("http", "nas.example.com", "/emby/");
    base.setUserName("viewer");
    base.setPassword("password");
    base.setQuery("api_key=token&userId=viewer");
    base.setFragment("!/home?token=1");
    const Seen seen = look(*own, base, Here);
    QCOMPARE(seen.state, Seen::Answered);
    QCOMPARE(seen.id, QStringLiteral("server-1"));
    QCOMPARE(http.heard.size(), 1);
    const QByteArray heard = http.heard.first();
    QVERIFY2(heard.startsWith("GET /emby/System/Info/Public HTTP/1.1\r\n"), heard.constData());
    const QByteArray host = "nas.example.com:" + QByteArray::number(http.server.serverPort());
    QStringList names;
    for (const QByteArray& line : heard.trimmed().split('\n').mid(1))
    {
      const QByteArray name = line.left(line.indexOf(':')).toLower(), value = line.mid(line.indexOf(':') + 1).trimmed();
      names << QString::fromLatin1(name);
      if (name == "host") QCOMPARE(value, host);
      if (name == "user-agent") QCOMPARE(value, QByteArray("TigerestTheater/test"));
    }
    names.sort();
    // Every header is known here. A new one has to be looked at before it is added.
    for (const QString& name : names)
      QVERIFY2(QStringList({"host", "user-agent", "accept-encoding", "accept-language", "connection", "cache-control", "pragma"}).contains(name), qPrintable(name));
    QVERIFY(names.contains("host"));
    for (const char* secret : {"viewer", "password", "token", "api_key", "ookie", "uthorization"})
      QVERIFY2(!heard.contains(secret), secret);
  }

  // With a valid certificate not one byte of HTTP goes there at all.
  void aValidCertificateIsEnough()
  {
#ifdef Q_OS_MACOS
    QSKIP("macOS trusts no server certificate that is valid for more than 825 days, and one of fewer would run out here");
#endif
    Server https(Emby, "server.pem");
    auto own = world();
    const Seen seen = look(*own, https.base("https"), Here);
    QCOMPARE(seen.state, Seen::Answered);
    QCOMPARE(seen.certificate, QStringLiteral("valid"));
    QVERIFY(accept(true, seen, {}).good);
    for (const QByteArray& heard : https.heard) QVERIFY2(heard.isEmpty(), heard.constData());
  }

  void aCookieOfTheServerIsNotSentBack()
  {
    Server http(answer("{\"Id\":\"server-1\"}", "HTTP/1.1 200 OK\r\nSet-Cookie: session=secret; Path=/\r\n"));
    auto own = world();
    look(*own, http.base("http"), Here);
    look(*own, http.base("http"), Here);
    QCOMPARE(http.heard.size(), 2);
    QVERIFY(!http.heard.at(1).toLower().contains("cookie"));
  }

  void aRedirectIsNotFollowed()
  {
    Server target(Emby);
    Server http("HTTP/1.1 302 Found\r\nLocation: " + target.base("http", "127.0.0.1").toEncoded() + "/System/Info/Public\r\nContent-Length: 0\r\nConnection: close\r\n\r\n");
    auto own = world();
    const Seen seen = look(*own, http.base("http"), Here);
    QCOMPARE(seen.state, Seen::Answered);
    QVERIFY(seen.id.isEmpty());
    QCOMPARE(target.connections, 0);
    QCOMPARE(accept(false, seen, {"server-1", false}).by, QStringLiteral("stranger"));
  }

  void otherCertificates_data()
  {
    QTest::addColumn<QString>("certificate");
    QTest::addColumn<QString>("fault");
    QTest::newRow("for another name") << "other.pem" << "other-name";
    QTest::newRow("expired") << "expired.pem" << "expired";
    QTest::newRow("self-made") << "self.pem" << "untrusted";
  }
  void otherCertificates()
  {
    QFETCH(QString, certificate);
    QFETCH(QString, fault);
    Server https(Emby, certificate);
    auto own = world();
    qint64 took = 0;
    const Seen seen = look(*own, https.base("https"), Here, {"server-1", false}, &took);
    // For an unknown authority Windows may look around for longer than the limit.
    if (seen.state == Seen::Answered) QCOMPARE(seen.certificate, fault);
    QVERIFY(!accept(true, seen, {"server-1", false}).good);
    QVERIFY2(took < 5000, qPrintable(QString::number(took)));
    for (const QByteArray& heard : https.heard) QVERIFY2(heard.isEmpty(), heard.constData());
  }

  void anyCertificateIsAccepted()
  {
    Server https(Emby, "self.pem");
    auto own = world(true);
    qint64 took = 0;
    const Known known{"server-1", true};
    const Seen seen = look(*own, https.base("https"), Here, known, &took);
    QCOMPARE(seen.state, Seen::Answered);
    QCOMPARE(seen.id, QStringLiteral("server-1"));
    QCOMPARE(accept(true, seen, known).by, QStringLiteral("identity"));
    QVERIFY2(took < 2000, qPrintable(QString::number(took)));
    // Nobody complains about the certificate, and that must not count as a valid one.
    QCOMPARE(accept(true, seen, {"server-2", true}).by, QStringLiteral("stranger"));
    QVERIFY(!accept(true, seen, {{}, true}).good);
    QVERIFY(!https.heard.value(0).toLower().contains("cookie") && !https.heard.value(0).toLower().contains("token"));
  }

  void somebodyElse()
  {
    auto own = world();
    const Known known{"server-1", false};
    for (const QByteArray& says : {answer("{\"Id\":\"server-2\"}"), answer("<html>router</html>"), answer("{}", "HTTP/1.1 404 Not Found\r\n"),
                                   answer("{\"Id\":\"server-1\"}", "HTTP/1.1 500 Internal Server Error\r\n")})
    {
      Server http(says);
      QVERIFY(!accept(false, look(*own, http.base("http"), Here, known), known).good);
    }
    // Plain http, or nothing at all, where TLS was expected.
    Server http(Emby);
    QVERIFY(!accept(true, look(*own, http.base("https"), Here, known), known).good);
  }

  void nobody()
  {
    auto own = world(false, 700);
    Server silent({});
    qint64 took = 0;
    for (const char* scheme : {"http", "https"})
    {
      QCOMPARE(look(*own, silent.base(scheme), Here, {}, &took).state, Seen::Silent);
      QVERIFY2(took < 2500, qPrintable(QString::number(took)));
    }
    // A closed port. Windows takes two seconds to say so, so with this limit it counts as silent.
    silent.server.close();
    QUrl base("http://nas.example.com:9");
    QVERIFY(look(*own, base, Here).state != Seen::Answered);
  }

  void theOrdinaryLookup()
  {
    auto own = world();
    QStringList found;
    bool told = false;
    own->lookUp("localhost", [&](const QStringList& addresses) { found = addresses; told = true; });
    QVERIFY(!told);
    QTRY_VERIFY_WITH_TIMEOUT(told, 10000);
    QVERIFY(found.contains("127.0.0.1") || found.contains("::1"));
    // Dropping an entry that is not there, by a call that may not be there.
    own->drop("tigerest-test.example.com");
    own->renew();
    QCOMPARE(m_renewed, 1);
  }

  void whatARequestSays()
  {
    QNetworkAccessManager network;
    const auto event = [&](const QUrl& url, int limitMs = 0) {
      QNetworkRequest request(url);
      if (limitMs) request.setTransferTimeout(limitMs);
      std::unique_ptr<QNetworkReply> reply(network.get(request));
      QList<QSslError> errors;
      connect(reply.get(), &QNetworkReply::sslErrors, reply.get(), [&](const QList<QSslError>& all) { errors = all; });
      if (!QTest::qWaitFor([&] { return reply->isFinished(); }, 15000)) qFatal("not finished");
      return SystemAddressWorld::eventOf(reply.get(), errors);
    };
    Server refuses(answer("{}", "HTTP/1.1 403 Forbidden\r\n"));
    QCOMPARE(event(refuses.base("http", Here)), QString());
    Server silent({});
    QCOMPARE(event(silent.base("http", Here), 300), QStringLiteral("timeout"));
    Server other(Emby, "server.pem");
    const QString certificate = event(other.base("https", Here), 8000);
    QVERIFY2(certificate == "certificate-other-name" || certificate == "certificate-untrusted" || certificate == "timeout", qPrintable(certificate));
    const QUrl gone = silent.base("http", Here);
    silent.server.close();
    QCOMPARE(event(gone), QStringLiteral("refused"));
  }
};

QTEST_GUILESS_MAIN(TestAddressWorld)
#include "test_address_world.moc"
