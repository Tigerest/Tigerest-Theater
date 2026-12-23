#include "FlowRepeater.h"
#include "Icon.h"
#include "NativeKit.h"
#include "PictureStore.h"
#include "PosterField.h"
#include "WallData.h"
#include <QBuffer>
#include <QCryptographicHash>
#include <QDirIterator>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkProxy>
#include <QPainterPath>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQuickRenderControl>
#include <QQuickWindow>
#include <QRandomGenerator>
#include <QRawFont>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>
#include <rhi/qshader.h>

// What the native pages are made of, without a window: the shaders, the pictures, the repeater, the
// wall's data. How the parts look and behave is tests/native_pages_preview's business.

namespace {
QByteArray textOf(const QString &path) { QFile file(path); return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray(); }
QByteArray png(QSize size, QColor color, const char *format = "PNG")
{
    QImage image(size, QImage::Format_RGB32);
    image.fill(color);
    if (!color.isValid()) for (int y = 0; y < size.height(); ++y) for (int x = 0; x < size.width(); ++x) image.setPixel(x, y, QRandomGenerator::global()->generate());      // noise takes room
    QByteArray bytes;
    QBuffer to(&bytes);
    to.open(QIODevice::WriteOnly);
    image.save(&to, format);
    return bytes;
}

// Answers /<colour>-<w>x<h>.png?... with such a picture, /none with 404.
class Server : public QTcpServer
{
public:
    QStringList asked;
    QByteArray agent;
    int status = 0;
    Server()
    {
        connect(this, &QTcpServer::newConnection, this, [this] {
            QTcpSocket *socket = nextPendingConnection();
            connect(socket, &QTcpSocket::readyRead, socket, [this, socket] {
                const QByteArray head = socket->readAll();
                const QList<QByteArray> first = head.left(head.indexOf('\r')).split(' ');
                const QString path = QString::fromUtf8(first.value(1));
                if (first.value(0) == "GET") asked << path;
                if (const auto at = head.toLower().indexOf("user-agent: "); at >= 0) agent = head.mid(at + 12, head.indexOf('\r', at) - at - 12);
                const QStringList parts = path.section(u'?', 0, 0).mid(1).section(u'.', 0, 0).split(u'-');
                const QStringList size = parts.value(1).split(u'x');
                const bool none = path.startsWith(u"/none") || status;
                const QByteArray body = none ? QByteArray() : png({size.value(0).toInt(), size.value(1).toInt()}, QColor(parts.value(0)), path.contains(u".jpg") ? "JPG" : "PNG");
                socket->write("HTTP/1.1 " + (none ? QByteArray::number(status ? status : 404) + " No" : QByteArray("200 OK")) + "\r\nContent-Type: image/png\r\nConnection: close\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n");
                if (first.value(0) == "GET") socket->write(body);
                socket->disconnectFromHost();
            });
            connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        });
    }
    QString at(const QString &path) const { return QStringLiteral("http://127.0.0.1:%1/%2").arg(serverPort()).arg(path); }
};

struct Seen { bool done = false; PictureStore::Got got; };
std::shared_ptr<Seen> ask(PictureStore &store, const QString &source, QSize size, PictureStore::Treat treat = PictureStore::Whole, int urgency = 0, std::shared_ptr<std::atomic<bool>> dropped = {})
{
    auto seen = std::make_shared<Seen>();
    QObject *here = QCoreApplication::instance();
    store.fetch({source, size, treat, urgency, dropped, [seen, here](PictureStore::Got got) { QMetaObject::invokeMethod(here, [seen, got = std::move(got)] { seen->got = got; seen->done = true; }, Qt::QueuedConnection); }});
    return seen;
}
}

class NativeKitTest : public QObject
{
    Q_OBJECT
private slots:
    void initTestCase() { QNetworkProxy::setApplicationProxy(QNetworkProxy::NoProxy); }

    // No word of a title in two fonts: the Chinese serif ones have no Polish, Czech or Turkish.
    void aTitleHasOneFont()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        const QString serif = NativeKit::instance()->serif();
        for (const char *name : {"故乡的春天", "Amélie", "ハッピー☆ミルク♪", ""}) QCOMPARE(NativeKit::serifFor(QString::fromUtf8(name)), serif);
        for (const char *name : {"Łódź", "Příliš žluťoučký", "Işığı", "夏日来信 Łódź"}) {
            const QString text = QString::fromUtf8(name), family = NativeKit::serifFor(text);
            const auto all = [&text](const QString &one) {
                const QRawFont font = QRawFont::fromFont(QFont(one));
                return std::all_of(text.cbegin(), text.cend(), [&font](QChar c) { return c.script() != QChar::Script_Latin || font.supportsCharacter(c); });
            };
            if (all(serif)) QCOMPARE(family, serif);
            else if (family != serif) QVERIFY2(all(family), qPrintable(family));       // the same: this computer has none
        }
    }

    // One turn of the wheel stays one, however late its events are heard.
    void aWheelThatGoesOn()
    {
        NativeKit *kit = NativeKit::instance();
        QQuickWindow window;
        kit->watchWheel(&window);
        const auto turn = [&](quint64 at, Qt::ScrollPhase phase) {
            QWheelEvent event({5, 5}, {5, 5}, {0, -30}, {0, -60}, Qt::NoButton, Qt::NoModifier, phase, false);
            event.setTimestamp(at);
            QCoreApplication::sendEvent(&window, &event);
            return kit->wheelGesture();
        };
        const int first = turn(10000, Qt::ScrollBegin);
        QCOMPARE(turn(10016, Qt::ScrollUpdate), first);
        QTest::qWait(150);                                          // the page was being made
        QCOMPARE(turn(10032, Qt::ScrollBegin), first);              // how the first one after the fingers have left comes on the Mac
        QCOMPARE(turn(10300, Qt::ScrollMomentum), first);
        QCOMPARE(turn(10500, Qt::ScrollBegin), first + 1);
        QCOMPARE(turn(10700, Qt::NoScrollPhase), first + 2);
        QCOMPARE(turn(10760, Qt::NoScrollPhase), first + 2);
    }

    // Fingers that are back while the last stroke still runs out begin another at once.
    void aStrokeAfterOneThatRunsOut()
    {
        NativeKit *kit = NativeKit::instance();
        QQuickWindow window;
        kit->watchWheel(&window);
        const auto turn = [&](quint64 at, Qt::ScrollPhase phase) {
            QWheelEvent event({5, 5}, {5, 5}, phase == Qt::ScrollEnd ? QPoint() : QPoint(0, -30), {0, -60}, Qt::NoButton, Qt::NoModifier, phase, false);
            event.setTimestamp(at);
            QCoreApplication::sendEvent(&window, &event);
            return kit->wheelGesture();
        };
        const int first = turn(20000, Qt::ScrollBegin);
        QCOMPARE(turn(20010, Qt::ScrollMomentum), first);
        QCOMPARE(turn(20020, Qt::ScrollEnd), first);
        QCOMPARE(turn(20040, Qt::ScrollBegin), first + 1);
        QCOMPARE(turn(20050, Qt::ScrollUpdate), first + 1);
        QCOMPARE(turn(20060, Qt::ScrollMomentum), first + 1);
        QCOMPARE(turn(20070, Qt::ScrollBegin), first + 2);          // without an end
        QCOMPARE(turn(20080, Qt::ScrollMomentum), first + 2);
        QCOMPARE(turn(20090, Qt::ScrollUpdate), first + 3);         // nor a beginning
    }

    // A stroke goes one way and stays with the first that took it.
    void aStrokeHasOneOwner()
    {
        NativeKit *kit = NativeKit::instance();
        QQuickWindow window;
        kit->watchWheel(&window);
        auto row = std::make_unique<QQuickItem>(), page = std::make_unique<QQuickItem>();
        row->setParentItem(window.contentItem()); page->setParentItem(window.contentItem());
        quint64 at = 30000;
        const auto turn = [&](QPoint by, Qt::ScrollPhase phase) {
            at += 8;
            // As Qt does it: what goes both ways comes as two events, the second one with nothing in it.
            for (const QPoint part : by.x() && by.y() ? QList<QPoint>{by, {}} : QList<QPoint>{by}) {
                QWheelEvent event({5, 5}, {5, 5}, part, part * 2, Qt::NoButton, Qt::NoModifier, phase, false);
                event.setTimestamp(at);
                QCoreApplication::sendEvent(&window, &event);
            }
        };
        const auto begin = [&](QPoint by) { at += 500; turn({}, Qt::ScrollBegin); turn(by, Qt::ScrollUpdate); };
        begin({1, -2});
        QVERIFY(!kit->takesStroke(row.get(), true, true) && !kit->takesStroke(page.get(), false, true));      // too short to tell
        turn({1, -9}, Qt::ScrollUpdate);
        QVERIFY(!kit->takesStroke(row.get(), true, true));
        QVERIFY(!kit->takesStroke(page.get(), false, false));       // nowhere to go
        QVERIFY(kit->takesStroke(page.get(), false, true));
        turn({-40, 0}, Qt::ScrollUpdate);
        QVERIFY(!kit->takesStroke(row.get(), true, true));          // it turned later on, and stays
        QVERIFY(kit->takesStroke(page.get(), false, false));
        begin({-20, 12});                                           // slanted: the row's, where one is
        QVERIFY(kit->takesStroke(row.get(), true, true));
        QVERIFY(!kit->takesStroke(page.get(), false, true));
        turn({-20, 12}, Qt::ScrollBegin);                           // how the first one after the fingers have left may come
        QVERIFY(kit->takesStroke(row.get(), true, false));
        begin({-20, 12});
        QVERIFY(kit->takesStroke(page.get(), false, true));         // else the page's
        begin({-20, 2});
        QVERIFY(!kit->takesStroke(page.get(), false, true));
        // Fingers that rested on the pad go on with what they had.
        begin({-20, 2});
        QVERIFY(kit->takesStroke(row.get(), true, true));
        at += 400;
        turn({3, -20}, Qt::ScrollUpdate);
        QVERIFY(!kit->takesStroke(page.get(), false, true));
        QVERIFY(kit->takesStroke(row.get(), true, true));
        // Its owner goes with its page: fingers that go on find another, what only runs on does not.
        begin({0, -20});
        QVERIFY(kit->takesStroke(row.get(), false, true));
        row->setVisible(false);
        turn({0, -20}, Qt::ScrollMomentum);
        QVERIFY(!kit->takesStroke(page.get(), false, true));
        turn({0, -20}, Qt::ScrollUpdate);
        QVERIFY(kit->takesStroke(page.get(), false, true));
    }

    // A shader that was changed has to be baked again: tools/bake_shaders.py.
    void shadersAreBaked()
    {
        const QString root = QStringLiteral(SOURCE_ROOT);
        const QJsonObject told = QJsonDocument::fromJson(textOf(root + "/src/ui/native/shaders/baked.json")).object();
        const auto hash = [](const QByteArray &bytes) { return QString::fromLatin1(QCryptographicHash::hash(bytes, QCryptographicHash::Sha256).toHex()); };
        int sources = 0;
        for (QDirIterator all(root + "/src/ui/native/shaders", {"*.vert", "*.frag"}, QDir::Files); all.hasNext();) {
            const QString path = all.next(), name = all.fileName();
            ++sources;
            QVERIFY2(told.contains(name), qPrintable(name));
            QByteArray text = textOf(path);
            QCOMPARE(hash(text.replace("\r\n", "\n")), told[name][u"source"].toString());
            const QByteArray baked = textOf(root + "/resources/shaders/" + name + ".qsb");
            QCOMPARE(hash(baked), told[name][u"baked"].toString());
            const QShader shader = QShader::fromSerialized(baked);
            QVERIFY(shader.isValid());
            QSet<int> languages;
            for (const QShaderKey &key : shader.availableShaders()) languages << key.source();
            for (const int language : {QShader::SpirvShader, QShader::GlslShader, QShader::MslShader}) QVERIFY2(languages.contains(language), qPrintable(name));
            QVERIFY2(languages.contains(QShader::DxbcShader) || languages.contains(QShader::HlslShader), qPrintable(name));
            QCOMPARE(textOf(":/shaders/" + name + ".qsb"), baked);
        }
        QCOMPARE(sources, told.size());
    }

    void iconsCanBeRead()
    {
        QVERIFY(Icon::names().size() > 40);
        for (const QString &name : Icon::names()) {
            Icon icon;
            icon.setProperty("name", name);
            bool good = false;
            const QPainterPath path = Icon::pathOf(icon.property("path").toString().isEmpty() ? QStringLiteral("M0 0h1") : icon.property("path").toString(), &good);
            QVERIFY2(good && !path.isEmpty(), qPrintable(name));
        }
        bool good = true;
        Icon::pathOf(u"M4 4 L", &good);
        QVERIFY(!good);
        const QPainterPath circle = Icon::pathOf(u"M12 3a9 9 0 1 0 0 18a9 9 0 1 0 0-18z", &good);
        QVERIFY(good);
        QVERIFY(QRectF(3, 3, 18, 18).adjusted(-.1, -.1, .1, .1).contains(circle.boundingRect()) && circle.boundingRect().width() > 17.8);
    }

    // ---- pictures

    void picturesAreFetchedOnceAndKept()
    {
        QTemporaryDir folder;
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const QString source = server.at("red-400x600.png?tag=1&api_key=secret");
        {
            PictureStore store({.folder = folder.path(), .userAgent = "kit test"});
            const auto one = ask(store, source, {200, 300}), two = ask(store, source, {200, 300}), cut = ask(store, source, {100, 100}, PictureStore::Cover);
            QTRY_VERIFY(one->done && two->done && cut->done);
            QCOMPARE(one->got.image.size(), QSize(200, 300));
            QCOMPARE(cut->got.image.size(), QSize(100, 100));
            QCOMPARE(one->got.image.pixelColor(10, 10), QColor(Qt::red));
            QCOMPARE(server.asked.size(), 1);
            QCOMPARE(server.agent, "kit test");
            QVERIFY(!store.held(source, {200, 300}, PictureStore::Whole).isNull());
            store.forget();
            QVERIFY(store.held(source, {200, 300}, PictureStore::Whole).isNull());
        }
        // The same picture with another key, in another run: from the disk.
        PictureStore again({.folder = folder.path()});
        const auto one = ask(again, server.at("red-400x600.png?tag=1&api_key=other"), {200, 300});
        QTRY_VERIFY(one->done);
        QCOMPARE(one->got.image.size(), QSize(200, 300));
        QCOMPARE(server.asked.size(), 1);
        for (QDirIterator all(folder.path(), QDir::Files, QDirIterator::Subdirectories); all.hasNext();) { const QString path = all.next(); QVERIFY(!path.contains("127.0.0.1") && !path.contains("secret")); QVERIFY(!textOf(path).contains("secret")); }
    }

    void picturesOfAllKinds()
    {
        QTemporaryDir folder;
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        int made = 0;
        PictureStore store({.folder = folder.path(), .makers = {{"made", [&](const QString &, QSize size) { ++made; QImage image(size, QImage::Format_RGB32); image.fill(Qt::blue); return image; }}}});
        const auto data = ask(store, "data:image/png;base64," + png({20, 10}, Qt::green).toBase64(), {20, 10});
        const auto jpeg = ask(store, server.at("lime-80x40.jpg"), {80, 40});
        const auto mine = ask(store, "made:x", {50, 60});
        const auto none = ask(store, server.at("none"), {10, 10});
        const auto blur = ask(store, server.at("white-300x200.png"), {}, PictureStore::Blur);
        QTRY_VERIFY(data->done && jpeg->done && mine->done && none->done && blur->done);
        QCOMPARE(data->got.image.size(), QSize(20, 10));
        QCOMPARE(jpeg->got.image.size(), QSize(80, 40));
        QCOMPARE(mine->got.image.size(), QSize(50, 60)); QCOMPARE(made, 1);
        QVERIFY(none->got.image.isNull() && !none->got.away);
        QVERIFY(!blur->got.image.isNull() && blur->got.image.width() < 200);
        // Never larger than the server's own.
        const auto large = ask(store, server.at("red-40x60.png"), {400, 600});
        QTRY_VERIFY(large->done);
        QCOMPARE(large->got.image.size(), QSize(40, 60));
    }

    void droppedPicturesAreNotFetched()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        PictureStore store({});
        std::vector<std::shared_ptr<Seen>> gone;
        auto dropped = std::make_shared<std::atomic<bool>>(true);
        for (int at = 0; at < 20; ++at) gone.push_back(ask(store, server.at(QStringLiteral("red-10x%1.png").arg(10 + at)), {10, 10}, PictureStore::Whole, 1, dropped));
        const auto wanted = ask(store, server.at("blue-10x10.png"), {10, 10});
        QTRY_VERIFY(wanted->done);
        QTRY_COMPARE(store.pending(), 0);
        QCOMPARE(server.asked, QStringList{"/blue-10x10.png"});
    }

    void aServerThatComesBack()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const QString source = server.at("red-10x10.png");
        const quint16 port = server.serverPort();
        server.close();
        PictureStore store({});
        QSignalSpy back(&store, &PosterLoader::serverBack);
        const auto first = ask(store, source, {10, 10});
        QTRY_VERIFY_WITH_TIMEOUT(first->done, 10000);
        QVERIFY(first->got.image.isNull() && first->got.away);
        QVERIFY(store.away());
        QVERIFY(server.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(back.count() == 1, 10000);
        const auto second = ask(store, source, {10, 10});
        QTRY_VERIFY(second->done);
        QVERIFY(!second->got.image.isNull());
    }

    void theDiskStaysWithinItsLimit()
    {
        QTemporaryDir folder;
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QFile old(folder.filePath("0123456789abcdef0123456789abcdef01234567"));
        QVERIFY(old.open(QIODevice::WriteOnly));
        old.write(QByteArray(3 * 1024 * 1024, 'x'));
        old.close();
        QVERIFY(old.open(QIODevice::ReadWrite));
        old.setFileTime(QDateTime::currentDateTime().addDays(-40), QFileDevice::FileModificationTime);
        old.close();
        PictureStore store({.folder = folder.path(), .limit = 1024 * 1024});
        const auto one = ask(store, server.at("noise-200x200.png"), {200, 200});
        QTRY_VERIFY(one->done);
        QTRY_VERIFY(!old.exists());
        QCOMPARE(QDir(folder.path()).entryList(QDir::Files).size(), 1);
    }

    void widths()
    {
        QCOMPARE(PictureStore::filled("a?w={width}", 201), QString("a?w=300"));
        QCOMPARE(PictureStore::filled("a?w={width}", 300), QString("a?w=300"));
        QCOMPARE(PictureStore::filled("a", 300), QString("a"));
    }

    // ---- the repeater

    void theRepeaterKeepsItsItems()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQmlComponent component(&engine);
        component.setData("import QtQuick\nimport Tigerest.Native\nFlowRepeater { width: 500; columns: 5; cellHeight: 50; view: Qt.rect(0, 0, 500, 200); delegate: Item { property var modelData; property int index; property bool away: false } }", {});
        std::unique_ptr<FlowRepeater> flow(qobject_cast<FlowRepeater *>(component.create()));
        QVERIFY2(flow != nullptr, qPrintable(component.errorString()));
        QQuickRenderControl control;                                       // a window nobody sees: it lays out
        QQuickWindow window(&control);
        flow->setParentItem(window.contentItem());
        const auto list = [](const QStringList &keys) { QVariantList all; for (const QString &key : keys) all << QVariantMap{{"id", key}, {"text", "t" + key}}; return QVariant(all); };
        QStringList keys;
        for (int at = 0; at < 100; ++at) keys << QString::number(at);
        const auto settle = [&] { for (int at = 0; at < 200 && flow->advance(0.016f); ++at) QCoreApplication::processEvents(); };
        flow->show(list(keys), FlowRepeater::Enter);
        control.polishItems();
        settle();
        QCOMPARE(flow->count(), 100);
        QVERIFY(flow->alive() >= 20 && flow->alive() < 60);              // what is in sight, and a little more
        QPointer<QQuickItem> third = flow->itemAt(3);
        QVERIFY(third);
        QCOMPARE(third->property("modelData").toMap().value("text").toString(), QString("t3"));

        std::reverse(keys.begin(), keys.end());
        keys.removeAll("0"); keys.prepend("3");                            // twice in the list for a moment
        keys.removeLast(); keys.removeAll("3"); keys.prepend("3");
        flow->show(list(keys), FlowRepeater::Reorder);
        control.polishItems();
        QCOMPARE(flow->itemAt(0), third.data());                          // the same item, on its way from where it was
        const QPointF from = third->mapToItem(flow.get(), QPointF());
        QVERIFY(QLineF(from, {300, 0}).length() < 60);
        settle();
        QCOMPARE(third->mapToItem(flow.get(), QPointF()), QPointF(0, 0));
        QCOMPARE(flow->itemAt(0)->property("index").toInt(), 0);
        const int made = flow->made();
        for (int turn = 0; turn < 6; ++turn) { std::rotate(keys.begin(), keys.begin() + 30, keys.end()); flow->show(list(keys), FlowRepeater::Reorder); control.polishItems(); for (int at = 0; at < 3; ++at) flow->advance(0.016f); }
        settle();
        QVERIFY2(flow->made() - made < 60, qPrintable(QString::number(flow->made() - made)));     // delegates are used again
        QVERIFY(flow->alive() < 60);
        flow->setAway(keys[0], true);
        QVERIFY(flow->itemAt(0)->property("away").toBool());

        // The view goes back to the top while others come: what stays in sight begins where it was on the screen.
        QStringList all;
        for (int at = 0; at < 100; ++at) all << QString::number(at);
        flow->show(list(all), FlowRepeater::Quiet);
        control.polishItems(); settle();
        flow->setProperty("view", QRectF(0, 500, 500, 200));
        control.polishItems(); settle();
        QPointer<QQuickItem> middle = flow->itemAt(55);                     // 50 from the top of what is in sight
        QVERIFY(middle);
        all.removeAll("55"); all.prepend("55");
        flow->show(list(all), FlowRepeater::Reorder);
        flow->setProperty("view", QRectF(0, 0, 500, 200));
        control.polishItems();
        QCOMPARE(flow->itemAt(0), middle.data());
        QVERIFY(middle->mapToItem(flow.get(), QPointF()).y() < 60);
        settle();
        QCOMPARE(middle->mapToItem(flow.get(), QPointF()), QPointF(0, 0));

        NativeKit::instance()->setMotion(NativeKit::Off);
        flow->show(list({"3", "4"}), FlowRepeater::Reorder);
        control.polishItems();
        settle();
        QCOMPARE(flow->count(), 2);
        NativeKit::instance()->setMotion(NativeKit::Full);
        QCOMPARE(flow->next(0, 1, 0), 1);
        QCOMPARE(flow->next(1, 1, 0), -1);
    }

    // ---- the wall's data

    void theWallIsReadFromItsMessages()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        const QJsonArray start = QJsonDocument::fromJson(textOf(QStringLiteral(SOURCE_ROOT "/tests/fixtures/native-pages/wall/start.json"))).array();
        if (start.isEmpty()) QSKIP("no samples of the wall");
        QJsonObject works, view;
        for (const QJsonValue &one : start) { const QString topic = one[u"topic"].toString(); if (topic == u"wall.works") works = one[u"data"].toObject(); else if (topic == u"wall.view") view = one[u"data"].toObject(); }
        PosterField field;
        WallData wall;
        wall.setLibrary(works["lib"].toString());
        wall.setImageTemplate("sample:poster/{id}/{tag}/{width}");
        wall.setField(&field);
        QSignalSpy fed(&wall, &WallData::fed);
        const auto say = [](const char *topic, const QJsonObject &data) { NativeKit::consume(QString::fromLatin1(topic), QJsonDocument(data).toJson(QJsonDocument::Compact)); };
        say("wall.works", works);
        say("wall.view", view);
        QTRY_COMPARE(fed.count(), 1);
        const QJsonArray order = view["order"].toArray(), first = works["cards"].toArray()[order[0].toInt()].toArray();
        QCOMPARE(wall.total(), int(order.size()));
        QCOMPARE(field.count(), int(order.size()));
        QCOMPARE(wall.idAt(0), first[0].toString());
        QCOMPARE(wall.card(0)["title"].toString(), first[1].toString());
        QCOMPARE(wall.card(0)["second"].toString(), first[12].toString());
        QCOMPARE(wall.controls()["total"].toString(), view["controls"].toObject()[u"total"].toString());
        QVERIFY(wall.card(0)["poster"].toString().startsWith("sample:poster/"));
        QCOMPARE(fed[0][1].toInt(), int(PosterField::Enter));

        // Fewer of them in another order, one with other words; an older index is not for these cards.
        view["order"] = QJsonArray{order[5], order[1]};
        view["over"] = QJsonObject{{QString::number(order[1].toInt()), QJsonObject{{"ribbon", QStringLiteral("第 2 季")}, {"score", QJsonArray{QStringLiteral("9.1"), 2}}}}};
        view["reason"] = "facet"; view["seq"] = 90; view["focus"] = works["cards"].toArray()[order[1].toInt()].toArray()[0];
        say("wall.view", view);
        QTRY_COMPARE(fed.count(), 2);
        QCOMPARE(wall.total(), 2);
        QCOMPARE(wall.card(1)["ribbon"].toString(), QString("第 2 季"));
        QCOMPARE(wall.card(1)["scoreKind"].toInt(), 2);
        QCOMPARE(fed[1][1].toInt(), int(PosterField::Reorder));
        QCOMPARE(fed[1][2].toInt(), 1);
        view["rev"] = view["rev"].toInt() + 1;
        view["order"] = QJsonArray{};
        say("wall.view", view);
        // A page that is not in front takes it when it is back.
        wall.setPaused(true);
        view["rev"] = view["rev"].toInt() - 1; view["seq"] = 92; view["order"] = QJsonArray{order[0]};
        say("wall.view", view);
        QTest::qWait(150);
        QCOMPARE(wall.total(), 2);
        wall.setPaused(false);
        QTRY_COMPARE(wall.total(), 1);

        // For the list: a line for each season's name among the works.
        WallLines lines;
        lines.setWall(&wall);
        QVERIFY(!lines.headed());
        QCOMPARE(lines.rowCount(), 1);
        view["seq"] = 93; view["order"] = QJsonArray{order[0], order[1], order[2]};
        view["groups"] = QJsonArray{QJsonArray{0, QStringLiteral("2026 秋"), 2}, QJsonArray{2, QStringLiteral("2026 夏"), 1}, QJsonArray{3}};
        say("wall.view", view);
        QTRY_COMPARE(lines.rowCount(), 5);
        QVERIFY(lines.headed() && lines.isHead(0) && !lines.isHead(1) && !lines.isHead(2) && lines.isHead(3) && !lines.isHead(4));
        QCOMPARE(lines.data(lines.index(3), WallLines::Head).toString(), QStringLiteral("2026 夏"));
        QCOMPARE(lines.data(lines.index(0), WallLines::Many).toInt(), 2);
        QCOMPARE(lines.data(lines.index(3), WallData::Key).toString(), QStringLiteral("group-2026 夏"));
        QCOMPARE(lines.data(lines.index(4), WallData::Key).toString(), wall.idAt(2));
        QVERIFY(!lines.data(lines.index(1), WallLines::Head).isValid());
        view["seq"] = 94; view["order"] = QJsonArray{order[0]}; view.remove("groups");
        say("wall.view", view);
        QTRY_COMPARE(lines.rowCount(), 1);

        // Another wall made later has it all at once.
        WallData later;
        later.setLibrary(works["lib"].toString());
        QTRY_COMPARE(later.total(), 1);
        NativeKit::forget();
        WallData none;
        none.setLibrary(works["lib"].toString());
        QTest::qWait(30);
        QCOMPARE(none.total(), 0);
        // What is no JSON does no harm.
        NativeKit::consume("wall.view", "{");
        NativeKit::consume("wall.works", "[]");
        QTest::qWait(50);
    }
};

QTEST_MAIN(NativeKitTest)
#include "test_native_kit.moc"
