#include "FlowRepeater.h"
#include "Icon.h"
#include "NativeKit.h"
#include "PictureStore.h"
#include "PosterField.h"
#include "WallData.h"
#include <QBuffer>
#include <QCryptographicHash>
#include <QDirIterator>
#include <QFontDatabase>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QNetworkProxy>
#include <QPainterPath>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlExpression>
#include <QQuickGraphicsConfiguration>
#include <QQuickRenderControl>
#include <QQuickRenderTarget>
#include <QQuickWindow>
#include <QRandomGenerator>
#include <QRawFont>
#include <QSslCertificate>
#include <QSslKey>
#include <QSslServer>
#include <QTcpServer>
#include <QTcpSocket>
#include <QTemporaryDir>
#include <QtTest>
#include <rhi/qrhi.h>
#include <rhi/qshader.h>
#ifdef Q_OS_MACOS
#include <fcntl.h>
#include <netinet/in.h>
#include <poll.h>
#include <sys/socket.h>
#include <unistd.h>
#endif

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
    QByteArray agent, more;                                  // more: further lines of an answer that is no picture
    int status = 0;
    QMap<QString, int> of;                                   // by the start of the path; -1: takes the question and says nothing; -2: breaks off in the middle of the picture
    qsizetype times(const QString &path) const { return asked.count(u'/' + path); }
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
                int say = path.startsWith(u"/none") ? 404 : status;
                for (auto one = of.cbegin(); one != of.cend(); ++one) if (path.startsWith(one.key())) say = one.value();
                if (say == -1) return;
                const bool none = say > 0;
                const QByteArray body = none ? QByteArray() : png({size.value(0).toInt(), size.value(1).toInt()}, QColor(parts.value(0)), path.contains(u".jpg") ? "JPG" : "PNG");
                socket->write("HTTP/1.1 " + (none ? QByteArray::number(say) + " No\r\n" + more : QByteArray("200 OK\r\n")) + "Content-Type: image/png\r\nConnection: close\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n");
                if (first.value(0) == "GET") socket->write(say == -2 ? body.first(body.size() / 2) : body);
                socket->disconnectFromHost();
            });
            connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
        });
    }
    QString at(const QString &path) const { return QStringLiteral("http://127.0.0.1:%1/%2").arg(serverPort()).arg(path); }
};

// A window nobody sees, drawn on a graphics card made of software where there is one; elsewhere (`draws` is false) everything
// happens but the drawing.
class Canvas
{
public:
#if defined(Q_OS_WIN)
    static constexpr auto Api = QSGRendererInterface::Direct3D11;
#else
    static constexpr auto Api = QSGRendererInterface::Null;
#endif
    static constexpr bool draws = Api != QSGRendererInterface::Null;
    QQuickRenderControl control;
    QQuickWindow window{&control};
    explicit Canvas(QSize size) : m_size(size)
    {
        QQuickGraphicsConfiguration graphics;
        graphics.setPreferSoftwareDevice(true);
        window.setGraphicsConfiguration(graphics);
        window.setColor(Qt::black);
        window.setGeometry(QRect(QPoint(), size));
        window.contentItem()->setSize(size);
    }
    ~Canvas() { if (m_texture) { m_target.reset(); m_pass.reset(); m_depth.reset(); m_texture.reset(); control.invalidate(); } }
    bool begin()
    {
        if (!control.initialize()) return false;
        QRhi *rhi = control.rhi();
        m_texture.reset(rhi->newTexture(QRhiTexture::RGBA8, m_size, 1, QRhiTexture::RenderTarget | QRhiTexture::UsedAsTransferSource));
        m_depth.reset(rhi->newRenderBuffer(QRhiRenderBuffer::DepthStencil, m_size));
        if (!m_texture->create() || !m_depth->create()) return false;
        QRhiTextureRenderTargetDescription description{QRhiColorAttachment(m_texture.get())};
        description.setDepthStencilBuffer(m_depth.get());
        m_target.reset(rhi->newTextureRenderTarget(description));
        m_pass.reset(m_target->newCompatibleRenderPassDescriptor());
        m_target->setRenderPassDescriptor(m_pass.get());
        if (!m_target->create()) return false;
        window.setRenderTarget(QQuickRenderTarget::fromRhiRenderTarget(m_target.get()));
        return true;
    }
    QImage frame()
    {
        control.polishItems();
        control.beginFrame();
        control.sync();
        control.render();
        QRhiReadbackResult read;
        if (draws) {
            QRhiResourceUpdateBatch *batch = control.rhi()->nextResourceUpdateBatch();
            batch->readBackTexture(QRhiReadbackDescription(m_texture.get()), &read);
            control.commandBuffer()->resourceUpdate(batch);
        }
        control.endFrame();
        return draws ? QImage(reinterpret_cast<const uchar *>(read.data.constData()), m_size.width(), m_size.height(), QImage::Format_RGBA8888_Premultiplied).copy() : QImage();
    }
private:
    QSize m_size;
    std::unique_ptr<QRhiTexture> m_texture;
    std::unique_ptr<QRhiRenderBuffer> m_depth;
    std::unique_ptr<QRhiTextureRenderTarget> m_target;
    std::unique_ptr<QRhiRenderPassDescriptor> m_pass;
};

std::unique_ptr<QQuickItem> itemOf(QQmlEngine &engine, const QByteArray &qml, QQuickWindow &window)
{
    QQmlComponent component(&engine);
    component.setData("import QtQuick\nimport Tigerest.Native\n" + qml, {});
    QObject *made = component.beginCreate(engine.rootContext());
    std::unique_ptr<QQuickItem> item(qobject_cast<QQuickItem *>(made));
    if (item) item->setParentItem(window.contentItem()); else qWarning("%s", qPrintable(component.errorString()));
    component.completeCreate();
    return item;
}

// Posters in a colour of their own, at once or when they are let go.
class Painter : public PosterLoader
{
public:
    bool holds = false;
    std::vector<Request> held;
    static QColor colorOf(const QString &key) { return QColor::fromHsv(key.toInt() * 47 % 360, 255, 255 - key.toInt() % 5 * 25); }
    void load(Request request) override
    {
        if (holds) return held.push_back(std::move(request));
        if (request.layer.width() > 4000) return request.done({}, false);
        QImage image(request.layer, QImage::Format_RGBA8888_Premultiplied);
        image.fill(colorOf(request.poster));
        request.done(image, false);
    }
};
QJsonArray cards(int from, int many)
{
    QJsonArray all;
    for (int at = from; at < from + many; ++at) all << QJsonObject{{"key", QString::number(at)}, {"title", QString::number(at)}, {"poster", QString::number(at)}};
    return all;
}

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
    void initTestCase()
    {
        QNetworkProxy::setApplicationProxy(QNetworkProxy::NoProxy);
        qunsetenv("QT_QUICK_BACKEND");
        QQuickWindow::setSceneGraphBackend(QStringLiteral("rhi"));          // the offscreen platform asks for the software renderer
        QQuickWindow::setGraphicsApi(Canvas::Api);
    }

    // Freeze the wall preset's highlight halfway through a fade. Overlapping
    // end caps would blend twice, leaving bright semicircles beside the text.
    void fadingWallMark()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({180, 36});
        QVERIFY(canvas.begin());
        const auto mark = itemOf(engine, R"(
            import "qrc:/native/wall"
            WallMark { color: '#ffb638'; target: Item { x: 10; width: 140; height: 36 } }
        )", canvas.window);
        QVERIFY(mark);
        QTRY_COMPARE(mark->property("to").toReal(), 150.);
        QTRY_COMPARE(mark->opacity(), 1.);
        mark->setOpacity(.5);
        const auto image = canvas.frame();
        if (Canvas::draws) {
            const QColor center = image.pixelColor(80, 18);
            QVERIFY(center.red() >= 126 && center.red() <= 129);
            for (int x = 13; x < 147; ++x) QCOMPARE(image.pixelColor(x, 18), center);
            QCOMPARE(image.pixelColor(11, 1), QColor(Qt::black));
        }
    }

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

    // A menu that was asked for waits for its entries until somebody does something else. Two fingers that click have lain on the
    // touchpad and leave it, and a Mac tells both, with nothing in it.
    void fingersThatOnlyLieThere()
    {
        NativeKit *kit = NativeKit::instance();
        QQuickWindow window;
        kit->watchWheel(&window);
        QSignalSpy touched(kit, &NativeKit::touched);
        const auto turn = [&](QPoint points, QPoint angle, Qt::ScrollPhase phase) {
            QWheelEvent event({5, 5}, {5, 5}, points, angle, Qt::NoButton, Qt::NoModifier, phase, false);
            QCoreApplication::sendEvent(&window, &event);
            const qsizetype many = touched.size();
            touched.clear();
            return many;
        };
        QCOMPARE(turn({}, {}, Qt::ScrollBegin), 0);
        QCOMPARE(turn({0, -1}, {0, -2}, Qt::ScrollUpdate), 0);
        QCOMPARE(turn({1, 0}, {2, 0}, Qt::ScrollEnd), 0);
        QCOMPARE(turn({}, {}, Qt::ScrollBegin), 0);
        QCOMPARE(turn({0, -3}, {0, -6}, Qt::ScrollUpdate), 0);
        QCOMPARE(turn({0, -3}, {0, -6}, Qt::ScrollUpdate), 1);
        // They stand still and click where they are, then they go.
        QMouseEvent press(QEvent::MouseButtonPress, QPointF(5, 5), QPointF(5, 5), QPointF(5, 5), Qt::RightButton, Qt::RightButton, Qt::NoModifier);
        QCoreApplication::sendEvent(&window, &press);
        QCOMPARE(touched.size(), 1);
        touched.clear();
        QCOMPARE(turn({0, -1}, {0, -2}, Qt::ScrollUpdate), 0);
        QCOMPARE(turn({}, {}, Qt::ScrollEnd), 0);
        QCOMPARE(turn({5, 0}, {10, 0}, Qt::ScrollBegin), 1);
        QCOMPARE(turn({0, -30}, {0, -60}, Qt::ScrollMomentum), 0);
        // While that runs out a key or the release of a button asks: the end of it is nobody's wish either.
        QKeyEvent key(QEvent::KeyPress, Qt::Key_Menu, Qt::NoModifier);
        QCoreApplication::sendEvent(&window, &key);
        QCOMPARE(touched.size(), 1);
        touched.clear();
        QCOMPARE(turn({}, {}, Qt::ScrollEnd), 0);
        QCOMPARE(turn({0, -9}, {0, -18}, Qt::ScrollBegin), 1);
        QMouseEvent release(QEvent::MouseButtonRelease, QPointF(5, 5), QPointF(5, 5), QPointF(5, 5), Qt::RightButton, Qt::NoButton, Qt::NoModifier);
        QCoreApplication::sendEvent(&window, &release);
        QCOMPARE(turn({0, -2}, {0, -4}, Qt::ScrollEnd), 0);
        QCOMPARE(turn({}, {0, 120}, Qt::NoScrollPhase), 1);          // a wheel with notches tells no points on Windows
    }

#if defined(Q_OS_MACOS) || defined(Q_OS_WIN)
    // Nothing of the window is in sight, for example because the program is hidden: Qt has no other word for that on a Mac.
    void aWindowOutOfSight()
    {
        NativeKit *kit = NativeKit::instance();
        QQuickWindow window;
        window.resize(100, 100);
        kit->watchWheel(&window);
        QSignalSpy changed(kit, &NativeKit::seenChanged);
        window.show();
        QTRY_VERIFY(window.isExposed());
        QVERIFY(kit->seen());
        for (const bool on : {false, true, false, true}) {
            window.setVisible(on);
            QTRY_COMPARE(kit->seen(), on);
        }
        QCOMPARE(changed.size(), 4);
    }
#endif

    // The page changes between the two halves of a double click. (With pages, a bar and fingers: wall-doubled.json of the preview.)
    void theSecondHalfOfADoubleClick()
    {
        NativeKit *kit = NativeKit::instance();
        QQmlEngine engine;
        QQuickWindow window;
        kit->watchWheel(&window);
        const auto pages = itemOf(engine, "Item { width: 200; height: 200; property int heard: 0; property int twice: 0; Repeater { model: 2; MouseArea { objectName: 'page' + index; width: 200; height: 200; visible: index === 0; acceptedButtons: Qt.AllButtons; onPressed: ++parent.heard; onDoubleClicked: ++parent.twice } } }", window);
        QQuickItem *first = pages->childItems().value(0), *next = pages->childItems().value(1);
        QVERIFY(first && next);
        quint64 now = 50000;
        const auto send = [&](QEvent::Type type, QPointF at, Qt::MouseButton button) {
            QMouseEvent event(type, at, at, at, button, type == QEvent::MouseButtonRelease ? Qt::NoButton : button, Qt::NoModifier);
            event.setTimestamp(now += 40);
            QCoreApplication::sendEvent(&window, &event);
        };
        // What the pages hear of both halves, and of a third click.
        const auto heard = [&](bool turned, QPointF then, Qt::MouseButton button) {
            now += 1000;
            first->setVisible(true); next->setVisible(false);
            kit->turnedTo(first);
            pages->setProperty("heard", 0); pages->setProperty("twice", 0);
            send(QEvent::MouseButtonPress, {50, 50}, button); send(QEvent::MouseButtonRelease, {50, 50}, button);
            if (turned) { first->setVisible(false); next->setVisible(true); kit->turnedTo(next); }
            send(QEvent::MouseButtonPress, then, button);
            if (then == QPointF(50, 50)) send(QEvent::MouseButtonDblClick, then, button);
            send(QEvent::MouseButtonRelease, then, button);
            const int two = pages->property("heard").toInt();
            send(QEvent::MouseButtonPress, then, button); send(QEvent::MouseButtonRelease, then, button);
            return QString("%1 %2 %3").arg(two).arg(pages->property("twice").toInt()).arg(pages->property("heard").toInt());
        };
        QCOMPARE(heard(false, {50, 50}, Qt::LeftButton), "2 1 3");
        QCOMPARE(heard(true, {50, 50}, Qt::LeftButton), "1 0 2");
        QCOMPARE(heard(true, {90, 50}, Qt::LeftButton), "2 0 3");    // at another place it is no double click
        QCOMPARE(heard(true, {50, 50}, Qt::BackButton), "2 1 3");    // twice Back is two pages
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
            // OpenGL 3.0, which knows texture arrays already, has GLSL 130; 3.2 and ES 3 are what everything newer reads.
            for (const QShaderVersion &one : {QShaderVersion(130), QShaderVersion(150), QShaderVersion(300, QShaderVersion::GlslEs)}) QVERIFY2(shader.availableShaders().contains(QShaderKey(QShader::GlslShader, one)), qPrintable(name));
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

    // How often it is asked meanwhile, with seconds of 10 ms: every eight for two minutes, then every thirty. One that has said it is
    // too much is left alone sooner.
    void aServerThatStaysAway()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const auto asked = [&](int status, int from, int to) {
            server.status = status;
            server.asked.clear();
            PictureStore::Options options;
            options.second = 10;
            PictureStore store(options);
            const auto picture = ask(store, server.at("red-10x10.png"), {10, 10});
            [&] { QTRY_VERIFY(picture->done && picture->got.away); }();
            QTest::qWait(10 * from);
            const qsizetype before = server.asked.size();
            QTest::qWait(10 * (to - from));
            return server.asked.size() - before;
        };
        const qsizetype early = asked(503, 0, 115), late = asked(503, 130, 220);
        QVERIFY2(early >= 9, qPrintable(QString::number(early)));       // 2 4 8 8 8 …: 15; with 2 4 8 16 30 30 it would be 6
        QVERIFY2(late <= 6, qPrintable(QString::number(late)));         // 16 30 30: 3 or 4; every eight it would be 11
        // The first answer to 429 holds a real second. Then it is as if it began: 2 4 8 16 30.
        const qsizetype held = asked(429, 100, 200);
        QVERIFY2(held >= 1 && held <= 7, qPrintable(QString::number(held)));
    }

    // The network went away in the middle of a picture: that is no word about the picture. It is asked for once more, but not for ever.
    void aPictureThatBreaksOff()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        server.of["/red"] = -2;
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({500, 500});
        const auto picture = itemOf(engine, "Picture { width: 80; height: 80; source: \"" + server.at("red-100x100.png").toUtf8() + "\" }", canvas.window);
        QTRY_VERIFY(picture->property("failed").toBool());
        server.of.clear();
        QTRY_VERIFY_WITH_TIMEOUT(picture->property("ready").toBool(), 5000);
        server.of["/blue"] = -2;
        const auto other = itemOf(engine, "Picture { width: 80; height: 80; source: \"" + server.at("blue-100x100.png").toUtf8() + "\" }", canvas.window);
        QElapsedTimer clock;
        clock.start();
        for (int more = 0; clock.elapsed() < 2500; ++more) { if (more % 10 == 0) ask(*PictureStore::instance(), server.at(QStringLiteral("green-10x%1.png").arg(10 + more)), {10, 10}); QTest::qWait(10); }
        QVERIFY(other->property("failed").toBool());
        QVERIFY2(server.times("blue-100x100.png") <= 5, qPrintable(QString::number(server.times("blue-100x100.png"))));
    }

    // One that is not there, while the window is drawn to another size by hand.
    void aMissingPictureIsNotAskedForAtEverySize()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({500, 500});
        const auto picture = itemOf(engine, "Picture { width: 80; height: 80; source: \"" + server.at("none").toUtf8() + "\" }", canvas.window);
        QTRY_VERIFY(picture->property("failed").toBool());
        for (int at = 0; at < 60; ++at) { picture->setSize(QSizeF(81 + at, 81 + at)); QTest::qWait(10); }
        QTest::qWait(400);
        QVERIFY(picture->property("failed").toBool());
        QVERIFY2(server.times("none") <= 3, qPrintable(QString::number(server.times("none"))));
    }

#ifdef Q_OS_MACOS
    // src/utils/osx/RefusedConnection.c: what connect() says when it is asked how it went, as Qt asks it.
    void aConnectionSaysHowItWent()
    {
        QTcpServer server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const auto answers = [](quint16 port) {
            sockaddr_in to{};
            to.sin_family = AF_INET;
            to.sin_port = htons(port);
            to.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
            const int one = ::socket(AF_INET, SOCK_STREAM, 0);
            ::fcntl(one, F_SETFL, O_NONBLOCK);
            QList<int> said;
            for (int time = 0; time < 4; ++time) {
                said << (::connect(one, reinterpret_cast<const sockaddr*>(&to), sizeof to) == 0 ? 0 : errno);
                pollfd ready{one, POLLOUT, 0};
                ::poll(&ready, 1, 1000);
            }
            ::close(one);
            return said;
        };
        QCOMPARE(answers(server.serverPort()), (QList<int>{EINPROGRESS, EISCONN, EISCONN, EISCONN}));
        const quint16 nobody = server.serverPort();
        server.close();
        QCOMPARE(answers(nobody), (QList<int>{EINPROGRESS, ECONNREFUSED, EINVAL, EINVAL}));
    }

    // A refused connection is known at once, and the server's other address is tried.
    void aServerAtOneOfTwoAddresses_data()
    {
        QTest::addColumn<QHostAddress>("address");
        QTest::newRow("IPv4") << QHostAddress(QHostAddress::LocalHost);
        QTest::newRow("IPv6") << QHostAddress(QHostAddress::LocalHostIPv6);
    }
    void aServerAtOneOfTwoAddresses()
    {
        QFETCH(QHostAddress, address);
        Server server;
        QVERIFY(server.listen(address));
        PictureStore store({});
        const auto one = ask(store, QStringLiteral("http://localhost:%1/red-10x10.png").arg(server.serverPort()), {10, 10});
        QTRY_VERIFY_WITH_TIMEOUT(one->done, 2000);
        QVERIFY(!one->got.image.isNull());
    }

    // One that only takes long to connect is not refused.
    void aServerThatIsSlowToConnect()
    {
        Server server;
        server.setListenBacklogSize(1);
        QVERIFY(server.listen(QHostAddress::LocalHost));
        server.pauseAccepting();
        std::vector<std::unique_ptr<QTcpSocket>> queue;
        do {
            queue.push_back(std::make_unique<QTcpSocket>());
            queue.back()->connectToHost(QHostAddress::LocalHost, server.serverPort());
        } while (queue.back()->waitForConnected(300) && queue.size() < 20);
        QVERIFY2(queue.size() < 20, "it still takes connections");
        PictureStore store({});
        const auto one = ask(store, server.at("red-10x10.png"), {10, 10});
        QTest::qWait(2500);
        QVERIFY(!one->done && !store.away());
        QCOMPARE(::listen(int(server.socketDescriptor()), 50), 0);      // room for all who wait
        server.resumeAccepting();
        QTRY_VERIFY_WITH_TIMEOUT(one->done, 10000);
        QVERIFY(!one->got.image.isNull());
    }
#endif

    // The community's service hangs, Emby does not.
    void aSilentServerHoldsUpNoOther()
    {
        Server silent, good;
        QVERIFY(silent.listen(QHostAddress::LocalHost) && good.listen(QHostAddress::LocalHost));
        silent.of["/"] = -1;
        PictureStore store({});
        for (int at = 0; at < 20; ++at) ask(store, silent.at(QStringLiteral("red-10x%1.png").arg(10 + at)), {10, 10});
        QTRY_VERIFY(silent.asked.size() >= 6);
        std::vector<std::shared_ptr<Seen>> all;
        for (int at = 0; at < 12; ++at) all.push_back(ask(store, good.at(QStringLiteral("red-10x%1.png").arg(10 + at)), {10, 10}));
        QTRY_VERIFY_WITH_TIMEOUT(std::all_of(all.begin(), all.end(), [](const auto &one) { return one->done && !one->got.image.isNull(); }), 4000);
        QVERIFY(!store.away());
    }

    // A wall with a picture that is damaged (500), one that is not there (404) and one the gate gives up on (504), while others go on
    // coming: none of them is asked for again and again.
    void aBrokenPictureIsLeftAlone()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        server.of = {{"/broken", 500}, {"/gate", 504}};
        PictureStore store({});
        PosterField field;
        field.setManualClock(true);
        field.setLoader(&store);
        field.setSize({800, 600});
        QJsonArray wall;
        for (const char *name : {"broken", "none", "gate", "red-20x30.png", "blue-20x30.png"}) wall << QJsonObject{{"key", name}, {"poster", server.at(name)}};
        field.setCards(wall, PosterField::Enter);
        QElapsedTimer clock;
        clock.start();
        for (int more = 0; clock.elapsed() < 2500; ++more) { field.advance(0.016f); if (more % 10 == 0) ask(store, server.at(QStringLiteral("red-10x%1.png").arg(10 + more)), {10, 10}); QTest::qWait(10); }
        QCOMPARE(server.times("red-20x30.png"), 1);
        QCOMPARE(server.times("broken"), 1);
        QCOMPARE(server.times("none"), 1);
        QVERIFY2(server.times("gate") >= 2 && server.times("gate") <= 5, qPrintable(QString::number(server.times("gate"))));      // it might have passed
        field.setLoader(nullptr);
    }

    // Too many at once: nothing more is sent before it wants to hear of us again.
    void aServerThatHasHadEnough()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        server.status = 429; server.more = "Retry-After: 3\r\n";
        PictureStore store({});
        QSignalSpy back(&store, &PosterLoader::serverBack);
        std::vector<std::shared_ptr<Seen>> all;
        for (int at = 0; at < 20; ++at) all.push_back(ask(store, server.at(QStringLiteral("red-10x%1.png").arg(10 + at)), {10, 10}));
        QTRY_VERIFY(store.away());
        QTest::qWait(1200);
        QVERIFY2(server.asked.size() <= 9, qPrintable(QString::number(server.asked.size())));
        QCOMPARE(back.count(), 0);
        server.status = 0;
        QTRY_COMPARE_WITH_TIMEOUT(back.count(), 1, 6000);
        QCOMPARE(back[0][0].toString(), server.at({}));
        int came = 0;
        QTRY_VERIFY_WITH_TIMEOUT(std::all_of(all.begin(), all.end(), [](const auto &one) { return one->done; }), 4000);
        for (const auto &one : all) { came += !one->got.image.isNull(); QVERIFY(!one->got.image.isNull() || one->got.away); }
        QVERIFY(came >= 11);                                        // those that had waited came without being asked for again
    }

    void aFinerPictureComesWithTheServer()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const quint16 port = server.serverPort();
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({500, 500});
        const auto item = itemOf(engine, "Picture { width: 80; height: 80; source: \"" + server.at("red-{width}x{width}.png").toUtf8() + "\" }", canvas.window);
        QVERIFY(item);
        QTRY_VERIFY(item->property("ready").toBool());
        QCOMPARE(server.asked, QStringList{"/red-100x100.png"});
        server.close();
        item->setSize({350, 350});
        QTRY_VERIFY_WITH_TIMEOUT(PictureStore::instance()->away(), 10000);
        QVERIFY(server.listen(QHostAddress::LocalHost, port));
        QTRY_VERIFY_WITH_TIMEOUT(server.asked.count("/red-400x400.png") >= 2, 10000);       // the probe, then the picture
        QTRY_VERIFY(!PictureStore::instance()->held(server.at("red-400x400.png"), {352, 352}, PictureStore::Whole).isNull());
        QVERIFY(item->property("ready").toBool());
    }

    // Ctrl and +: the pages are drawn larger, and what is in them is made anew for it.
    void aLargerPageHasFinerPictures()
    {
        Server server;
        QVERIFY(server.listen(QHostAddress::LocalHost));
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({500, 500});
        QVERIFY(canvas.begin());
        const auto picture = itemOf(engine, "Picture { width: 80; height: 80; source: \"" + server.at("red-{width}x{width}.png").toUtf8() + "\" }", canvas.window);
        QTRY_VERIFY(picture->property("ready").toBool());
        const auto icon = itemOf(engine, "Icon { name: 'next' }", canvas.window);
        for (int at = 0; at < 5; ++at) { canvas.frame(); QTest::qWait(10); }
        QSignalSpy changed(&canvas.control, &QQuickRenderControl::sceneChanged);
        PictureStore::instance()->setProperty("zoom", 3.0);
        QVERIFY(changed.count() > 0);                               // the icon, before anything else has moved
        QTRY_VERIFY(server.asked.contains("/red-300x300.png"));
    }

    // The bundle a system keeps its certificates in, when Qt does not find it by itself.
    void theClientsOwnCertificatesCount()
    {
        if (!QSslSocket::supportsSsl()) QSKIP("no TLS here");
        const QString root = QStringLiteral(SOURCE_ROOT "/tests/fixtures/rife-download/");
        const QSslCertificate certificate(textOf(root + "loopback-cert.pem"));
        const QSslKey key(textOf(root + "loopback-test-key.pem"), QSsl::Rsa);
        QVERIFY(!certificate.isNull() && !key.isNull());
        QSslServer server;
        QSslConfiguration own = QSslConfiguration::defaultConfiguration();
        own.setLocalCertificate(certificate); own.setPrivateKey(key); own.setPeerVerifyMode(QSslSocket::VerifyNone);
        server.setSslConfiguration(own);
        connect(&server, &QTcpServer::pendingConnectionAvailable, &server, [&server] {
            while (QTcpSocket *socket = server.nextPendingConnection()) {
                const auto answer = [socket] { if (!socket->readAll().contains("\r\n\r\n")) return; const QByteArray body = png({10, 10}, Qt::red); socket->write("HTTP/1.1 200 OK\r\nContent-Type: image/png\r\nConnection: close\r\nContent-Length: " + QByteArray::number(body.size()) + "\r\n\r\n" + body); socket->disconnectFromHost(); };
                connect(socket, &QTcpSocket::readyRead, socket, answer);
                if (socket->bytesAvailable()) answer();
            }
        });
        QVERIFY(server.listen(QHostAddress::LocalHost));
        const QString source = QStringLiteral("https://127.0.0.1:%1/a.png").arg(server.serverPort());
        PictureStore plain({});
        const auto refused = ask(plain, source, {10, 10});
        QTRY_VERIFY(refused->done);
        QVERIFY(refused->got.image.isNull());
#ifdef Q_OS_MACOS
        QSKIP("macOS trusts no server's certificate that is good for 79 years; there the client uses the system's own list");
#endif
        PictureStore store({.tls = [certificate] { QSslConfiguration tls = QSslConfiguration::defaultConfiguration(); tls.setCaCertificates({certificate}); return tls; }});
        const auto one = ask(store, source, {10, 10});
        QTRY_VERIFY(one->done);
        QVERIFY(!one->got.image.isNull());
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

    // The whole of a wide logo in a higher box: nothing above and below it, though its letters touch its edges.
    void aPictureThatDoesNotFillItsBox()
    {
        if (!Canvas::draws) QSKIP("no graphics to look at");
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({300, 420});
        QVERIFY(canvas.begin());
        const QByteArray look = "Picture { width: 300; height: 200; fade: 0; source: \"data:image/png;base64," + png({400, 100}, Qt::red).toBase64() + "\"; ";
        const auto whole = itemOf(engine, look + "contain: true }", canvas.window), cut = itemOf(engine, look + "y: 210 }", canvas.window);
        QImage seen;
        QTRY_VERIFY(whole->property("ready").toBool() && cut->property("ready").toBool());
        for (int at = 0; at < 10; ++at) { QTest::qWait(10); seen = canvas.frame(); }
        QCOMPARE(seen.pixelColor(150, 100), QColor(Qt::red));
        for (const int y : {10, 60, 140, 190}) QCOMPARE(seen.pixelColor(150, y), QColor(Qt::black));
        for (const int y : {64, 135}) QCOMPARE(seen.pixelColor(150, y), QColor(Qt::red));
        for (const QPoint at : {QPoint(150, 210), QPoint(299, 310), QPoint(0, 310), QPoint(150, 409)}) QCOMPARE(seen.pixelColor(at), QColor(Qt::red));      // no edge of its own where it is cut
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
        // Delegates are used again: other ones in sight take those that have gone.
        const auto turns = [&](int frames) { const int made = flow->made(); for (int turn = 0; turn < 6; ++turn) { std::rotate(keys.begin(), keys.begin() + 30, keys.end()); flow->show(list(keys), FlowRepeater::Reorder); control.polishItems(); for (int at = 0; at < frames; ++at) flow->advance(0.016f); } return flow->made() - made; };
        const int calm = turns(30);
        QVERIFY2(calm <= 5, qPrintable(QString::number(calm)));
        // Faster than they fade (0.18 s): the ones on their way out of three or four turns are there at once, and then no more are made.
        const int quick = turns(3), again = turns(3);
        QVERIFY2(quick <= 60 && again == 0, qPrintable(QString("%1 %2").arg(quick).arg(again)));
        settle();
        QVERIFY(flow->alive() < 60);
        flow->setAway(keys[0], true);
        QVERIFY(flow->itemAt(0)->property("away").toBool());
        // The line goes out of sight while its picture flies. Whoever is given its delegate has a picture.
        const auto look = [&](qreal y) { flow->setProperty("view", QRectF(0, y, 500, 200)); control.polishItems(); settle(); };
        look(700);
        QVERIFY(!flow->itemAt(0));
        flow->setAway(keys[0], false);
        for (const qreal y : {400, 0, 600, 0}) { look(y); for (int at = 0; at < flow->count(); ++at) if (const QQuickItem *one = flow->itemAt(at)) QVERIFY2(!one->property("away").toBool(), qPrintable(QString::number(at))); }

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

    // Items that say themselves how large they are (the filters above the wall): one that is used again for another entry has another
    // width in the middle of the reorder, and later one more. The others go on to their places all the same.
    void whatIsAsWideAsItSaysSlides()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQmlComponent component(&engine);
        component.setData("import QtQuick\nimport Tigerest.Native\nFlowRepeater { width: 900; layout: FlowRepeater.Wrap; gapX: 10; delegate: Item { property var modelData; property int index; property real more: 0; implicitWidth: modelData.wide + more; implicitHeight: 30 } }", {});
        std::unique_ptr<FlowRepeater> flow(qobject_cast<FlowRepeater *>(component.create()));
        QVERIFY2(flow != nullptr, qPrintable(component.errorString()));
        QQuickRenderControl control;
        QQuickWindow window(&control);
        flow->setParentItem(window.contentItem());
        const auto list = [](std::initializer_list<std::pair<const char *, int>> all) { QVariantList out; for (const auto &one : all) out << QVariantMap{{"id", QString(one.first)}, {"wide", one.second}}; return QVariant(out); };
        const auto settle = [&] { for (int at = 0; at < 200 && flow->advance(0.016f); ++at) control.polishItems(); };
        const auto x = [&](int index) { return flow->itemAt(index)->mapToItem(flow.get(), QPointF()).x(); };
        flow->show(list({{"a", 50}, {"b", 60}, {"c", 70}}), FlowRepeater::Quiet);
        control.polishItems(); settle();
        flow->show(list({{"a", 50}, {"c", 70}}), FlowRepeater::Reorder);
        control.polishItems(); settle();
        QCOMPARE(x(1), 60.0);
        const int made = flow->made();
        flow->show(list({{"d", 200}, {"a", 50}, {"c", 70}}), FlowRepeater::Reorder);
        control.polishItems();
        QCOMPARE(flow->made(), made);                                     // the item of b
        QVERIFY2(x(1) < 1 && x(2) < 61, qPrintable(QString("%1 %2").arg(x(1)).arg(x(2))));      // on their way from where they were
        for (int at = 0; at < 6; ++at) flow->advance(0.016f);
        const qreal under = x(2);
        QVERIFY2(under > 61 && under < 269, qPrintable(QString::number(under)));
        flow->itemAt(0)->setProperty("more", 40);                         // its icon came
        control.polishItems();
        QVERIFY2(std::abs(x(2) - under) < 1, qPrintable(QString("%1 %2").arg(x(2)).arg(under)));
        settle();
        QCOMPARE(x(1), 250.0);
        QCOMPARE(x(2), 310.0);
    }

    // In a wave none is made long before its turn, and each is there when it comes: what is new costs both threads.
    void aWaveIsMadeAsItComes()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQmlComponent component(&engine);
        component.setData("import QtQuick\nimport Tigerest.Native\nFlowRepeater { width: 500; columns: 1; cellHeight: 20; view: Qt.rect(0, 0, 500, 400); delegate: Item { property var modelData; property int index } }", {});
        std::unique_ptr<FlowRepeater> flow(qobject_cast<FlowRepeater *>(component.create()));
        QVERIFY2(flow != nullptr, qPrintable(component.errorString()));
        QQuickRenderControl control;
        QQuickWindow window(&control);
        flow->setParentItem(window.contentItem());
        QVariantList all;
        for (int at = 0; at < 60; ++at) all << QVariantMap{{"id", QString::number(at)}};
        flow->show(all, FlowRepeater::Enter);
        control.polishItems();
        QVERIFY2(flow->made() >= 1 && flow->made() <= 4, qPrintable(QString::number(flow->made())));
        for (float since = 0; since < 0.4f; since += 0.01f) {
            flow->advance(0.01f);
            for (int at = 0; at < 20; ++at) QVERIFY2(flow->itemAt(at) || 0.04f + 0.022f * float(at) > since, qPrintable(QString("%1 at %2").arg(at).arg(since)));
        }
        for (int at = 0; at < 60; ++at) flow->advance(0.016f);
        for (int at = 0; at < 20; ++at) QVERIFY(flow->itemAt(at));
        QVERIFY(!flow->advance(0.016f));
    }

    // One more at the end while all others stay where they are: it comes all the way, though nothing else moves.
    void theOnlyNewOneComes()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQmlComponent component(&engine);
        component.setData("import QtQuick\nimport Tigerest.Native\nFlowRepeater { width: 500; columns: 5; cellHeight: 50; view: Qt.rect(0, 0, 500, 200); delegate: Item { property var modelData; property int index } }", {});
        std::unique_ptr<FlowRepeater> flow(qobject_cast<FlowRepeater *>(component.create()));
        QVERIFY2(flow != nullptr, qPrintable(component.errorString()));
        QQuickRenderControl control;
        QQuickWindow window(&control);
        flow->setParentItem(window.contentItem());
        QVariantList all;
        for (int at = 0; at < 20; ++at) {
            all << QVariantMap{{"id", QString::number(at)}};
            flow->show(all, at ? FlowRepeater::Reorder : FlowRepeater::Quiet);
            control.polishItems();
            int turns = 0;
            while (flow->advance(0.016f) && turns < 200) ++turns;         // until its clock stops
            QVERIFY(turns < 200);
            QVERIFY(flow->itemAt(at));
            QVERIFY2(flow->itemAt(at)->parentItem()->opacity() == 1, qPrintable(QString("%1 stays at %2").arg(at).arg(flow->itemAt(at)->parentItem()->opacity())));
        }
    }

    // Tab goes on to the next one that is seen, also after the entries have changed places and taken each other's items.
    void tabGoesFromOneToTheNext()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQmlComponent component(&engine);
        component.setData("import QtQuick\nimport Tigerest.Native\nFlowRepeater { width: 500; columns: 5; cellHeight: 50; view: Qt.rect(0, 0, 500, 200); delegate: Item { property var modelData; property int index; activeFocusOnTab: true } }", {});
        std::unique_ptr<FlowRepeater> flow(qobject_cast<FlowRepeater *>(component.create()));
        QVERIFY2(flow != nullptr, qPrintable(component.errorString()));
        QQuickRenderControl control;
        QQuickWindow window(&control);
        flow->setParentItem(window.contentItem());
        const auto show = [&](const QList<int> &keys) {
            QVariantList all;
            for (const int key : keys) all << QVariantMap{{"id", QString::number(key)}};
            flow->show(all, FlowRepeater::Reorder);
            control.polishItems();
            for (int at = 0; at < 200 && flow->advance(0.016f); ++at) QCoreApplication::processEvents();
        };
        for (const QList<int> &keys : {QList<int>{0, 1, 2, 3, 4, 5, 6, 7, 8, 9}, QList<int>{7, 3, 11, 0, 9, 12, 1}, QList<int>{12, 0, 1, 2, 3, 4, 7, 8}}) {
            show(keys);
            for (int at = 0; at + 1 < keys.size(); ++at) QCOMPARE(flow->itemAt(at)->nextItemInFocusChain(), flow->itemAt(at + 1));
        }
    }

    // The same while a row is scrolled, there and back: the items that went out at one end come in again at the other, and nothing else
    // moves, so there is no coming to rest.
    void tabGoesOnWhileTheRowScrolls()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQuickRenderControl control;
        QQuickWindow window(&control);
        // With nothing beside it Tab would go round, and from the last box to the first one.
        auto scope = itemOf(engine, "FocusScope { Item { width: 9; height: 9; activeFocusOnTab: true } FlowRepeater { objectName: 'flow'; layout: FlowRepeater.Row; cellWidth: 100; cellHeight: 50; view: Qt.rect(0, 0, 500, 50); delegate: Item { property var modelData; property int index; activeFocusOnTab: true } } Item { width: 9; height: 9; activeFocusOnTab: true } }", window);
        auto *flow = scope ? scope->findChild<FlowRepeater *>("flow") : nullptr;
        QVERIFY(flow);
        QVariantList all;
        for (int at = 0; at < 40; ++at) all << QVariantMap{{"id", QString::number(at)}};
        flow->show(all, FlowRepeater::Quiet);
        control.polishItems();
        for (int at = 0; at < 200 && flow->advance(0.016f); ++at) QCoreApplication::processEvents();
        const int made = flow->made();
        for (int step = 0; step <= 280; ++step) {
            flow->setProperty("view", QRectF(25 * (step <= 140 ? step : 280 - step), 0, 500, 50));
            for (int at = 0; at + 1 < flow->count(); ++at)
                if (QQuickItem *one = flow->itemAt(at), *next = flow->itemAt(at + 1); one && next) QVERIFY2(one->nextItemInFocusChain() == next, qPrintable(QString("step %1: after %2").arg(step).arg(at)));
        }
        QVERIFY2(flow->made() - made < 12, qPrintable(QString::number(flow->made() - made)));      // they were used again
    }

    // Who hears that an item is there may put the view elsewhere at once: a row does with motion off, when the keyboard's one comes in half
    // out of sight. What that brings into sight is made once, and all of it.
    void anItemMovesTheViewAsItComes()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQuickRenderControl control;
        QQuickWindow window(&control);
        auto row = itemOf(engine, "Item { property int at: 0; FlowRepeater { objectName: 'flow'; motion: Kit.Off; layout: FlowRepeater.Row; cellWidth: 100; cellHeight: 50; view: Qt.rect(parent.at, 0, 350, 50); onItemShown: index => { if (index === 3) parent.at += 60 } delegate: Item { property var modelData; property int index } } }", window);
        auto *flow = row ? row->findChild<FlowRepeater *>("flow") : nullptr;
        QVERIFY(flow);
        for (const int first : {0, 100, 200}) {                            // others each time
            QVariantList all;
            for (int at = 0; at < 40; ++at) all << QVariantMap{{"id", QString::number(first + at)}};
            row->setProperty("at", 0);
            flow->show(all, FlowRepeater::Quiet);
            control.polishItems();
            QCOMPARE(row->property("at").toInt(), 60);
            for (int at = 0; at < 200 && flow->advance(0.016f); ++at) QCoreApplication::processEvents();
            QMap<int, int> many;
            for (const QQuickItem *box : flow->childItems()) if (box->isVisible()) ++many[box->childItems().first()->property("index").toInt()];
            for (int at = 0; at <= 5; ++at) QVERIFY2(many.value(at) == 1, qPrintable(QString("%1 is there %2 times").arg(at).arg(many.value(at))));
            QCOMPARE(flow->alive(), int(many.size()));
        }
    }

    // The same when another list comes: the first one that goes says so, or the row is shorter and stands past its end, and the view turns
    // back while the items still have their old places in a list that was longer.
    void anItemMovesTheViewAsItGoes_data()
    {
        QTest::addColumn<QByteArray>("motion");
        QTest::addColumn<QByteArray>("how");
        for (const char *motion : {"Off", "Full"}) {
            QTest::addRow("%s, one goes", motion) << QByteArray(motion) << QByteArray("view: Qt.rect(parent.at, 0, 350, 50); onItemGone: index => { parent.gone.push(index); parent.at = 0 }");
            QTest::addRow("%s, it is shorter", motion) << QByteArray(motion) << QByteArray("view: Qt.rect(Math.max(0, Math.min(parent.at, implicitWidth - 350)), 0, 350, 50); onItemGone: index => { parent.gone.push(index) }");
        }
    }

    void anItemMovesTheViewAsItGoes()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQuickRenderControl control;
        QQuickWindow window(&control);
        QFETCH(QByteArray, motion);
        QFETCH(QByteArray, how);
        auto row = itemOf(engine, "Item { property int at: 0; property var gone: []; FlowRepeater { objectName: 'flow'; motion: Kit." + motion + "; layout: FlowRepeater.Row; cellWidth: 100; cellHeight: 50; " + how + " delegate: Item { property var modelData; property int index } } }", window);
        auto *flow = row ? row->findChild<FlowRepeater *>("flow") : nullptr;
        QVERIFY(flow);
        const auto list = [](int first, int many) { QVariantList all; for (int at = 0; at < many; ++at) all << QVariantMap{{"id", QString::number(first + at)}}; return all; };
        const auto rest = [&] { for (int at = 0; at < 200 && flow->advance(0.016f); ++at) QCoreApplication::processEvents(); };
        row->setProperty("at", 19650);
        flow->show(list(0, 200), FlowRepeater::Quiet);
        control.polishItems();
        rest();
        QVERIFY(flow->itemAt(199));
        QQmlExpression(qmlContext(row.get()), row.get(), "gone = []").evaluate();
        const int there = flow->alive();
        flow->show(list(1000, 6), FlowRepeater::Reorder);
        control.polishItems();
        QVERIFY(flow->property("view").toRectF().x() <= 250);
        rest();
        QVariantList gone = row->property("gone").value<QJSValue>().toVariant().toList();
        QCOMPARE(gone.size(), there);
        std::sort(gone.begin(), gone.end(), [](const QVariant &a, const QVariant &b) { return a.toInt() < b.toInt(); });
        QVERIFY2(std::adjacent_find(gone.cbegin(), gone.cend()) == gone.cend(), "one goes twice");
        QMap<int, int> many;
        for (const QQuickItem *box : flow->childItems()) if (box->isVisible()) ++many[box->childItems().first()->property("index").toInt()];
        for (int at = 0; at <= 5; ++at) QVERIFY2(many.value(at) == 1 && flow->itemAt(at) && flow->itemAt(at)->property("modelData").toMap().value("id") == QString::number(1000 + at), qPrintable(QString("%1 is there %2 times").arg(at).arg(many.value(at))));
        QCOMPARE(flow->alive(), int(many.size()));
    }

    // The keyboard was at an entry, then the wheel took it far out of sight, or it is not in the list any more: whoever is given its item
    // has not been chosen by anybody.
    void theKeyboardStaysWithItsEntry()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQuickRenderControl control;
        QQuickWindow window(&control);
        auto scope = itemOf(engine, "FocusScope { FlowRepeater { objectName: 'flow'; width: 500; columns: 5; cellHeight: 50; view: Qt.rect(0, 0, 500, 200); delegate: Item { property var modelData; property int index } } }", window);
        auto *flow = scope ? scope->findChild<FlowRepeater *>("flow") : nullptr;
        QVERIFY(flow);
        const auto list = [](int from, int to) { QVariantList all; for (int at = from; at < to; ++at) all << QVariantMap{{"id", QString::number(at)}}; return QVariant(all); };
        const auto settle = [&] { control.polishItems(); for (int at = 0; at < 200 && flow->advance(0.016f); ++at) QCoreApplication::processEvents(); };
        const auto look = [&](qreal y) { flow->setProperty("view", QRectF(0, y, 500, 200)); settle(); };
        const auto chosen = [&] { QStringList all; for (int at = 0; at < flow->count(); ++at) if (const QQuickItem *one = flow->itemAt(at); one && one->hasFocus()) all << one->property("modelData").toMap()["id"].toString(); return all.join(' '); };
        flow->show(list(0, 200), FlowRepeater::Quiet);
        settle();
        flow->itemAt(3)->setFocus(true);
        for (const qreal y : {300, 700, 1200, 1700, 900, 0}) { look(y); QCOMPARE(chosen(), QString("3")); }
        QVERIFY(flow->alive() < 80);
        flow->show(list(4, 200), FlowRepeater::Reorder);
        settle();
        for (const qreal y : {300, 700, 1200, 1700, 900, 0}) { look(y); QCOMPARE(chosen(), QString()); }
    }

    // ---- the wall

    // Zoomed out and in again: what the many small cards took is given back, and no card goes dark meanwhile.
    void theWallGivesItsLayersBack()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({1600, 900});
        QVERIFY(canvas.begin());
        Painter painter;
        PosterField field(canvas.window.contentItem());
        field.setManualClock(true);
        field.setLoader(&painter);
        QImage seen;
        const auto zoom = [&](qreal by) { field.setZoom(by); field.setSize(QSizeF(canvas.window.size()) / by); field.setScale(by); field.setTransformOrigin(QQuickItem::TopLeft); };
        const auto run = [&](int frames) { for (int at = 0; at < frames; ++at) { field.advance(0.016f); seen = canvas.frame(); QTest::qWait(1); } };
        // In the middle of each poster in sight its own colour, in the middle of the window's height or where it is seen at all.
        const auto wrong = [&] {
            QStringList all;
            if (Canvas::draws) for (int at = 0; at < field.count(); ++at) {
                const QRectF rect = field.mapRectToScene(field.posterRect(at));
                const QPoint middle = rect.center().toPoint();
                if (!seen.rect().contains(middle)) continue;
                const QColor want = Painter::colorOf(field.keyAt(at)), is = seen.pixelColor(middle);
                if (std::abs(want.red() - is.red()) + std::abs(want.green() - is.green()) + std::abs(want.blue() - is.blue()) > 12) all << QString("%1: %2 not %3").arg(at).arg(is.name(), want.name());
            }
            return all.join(", ");
        };
        zoom(2);
        field.setCards(cards(0, 1500), PosterField::Quiet);
        run(100);
        const int few = field.numbers().layers;
        QVERIFY(few > 20);
        QCOMPARE(wrong(), QString());
        zoom(0.5);
        run(100);
        const int many = field.numbers().layers;
        QVERIFY2(many > 6 * few, qPrintable(QString::number(many)));
        QCOMPARE(wrong(), QString());
        painter.holds = true;
        zoom(2);
        run(6);                                                     // the new pictures are not here yet: the old ones are shown, wherever they are
        QCOMPARE(field.numbers().layers, many);
        QCOMPARE(wrong(), QString());
        zoom(1.8);                                                  // and once more before they were
        run(6);
        QCOMPARE(wrong(), QString());
        painter.holds = false;
        for (auto &one : std::exchange(painter.held, {})) painter.load(std::move(one));
        run(120);
        QVERIFY2(field.numbers().layers <= 2 * few, qPrintable(QString::number(field.numbers().layers)));
        QVERIFY(field.filled());
        QCOMPARE(wrong(), QString());
        // Back to many, with a wall that is somewhere else.
        field.setScrollY(3000);
        zoom(0.5);
        run(100);
        QCOMPARE(wrong(), QString());
        painter.held.clear();
    }

    // The filter by season gives a work the poster of that season: the one before is seen until it is there, and goes when there is none.
    void theOldPosterStaysUntilTheNewOne()
    {
        if (!Canvas::draws) QSKIP("nothing is seen here");
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({900, 600});
        QVERIFY(canvas.begin());
        Painter painter;
        PosterField field(canvas.window.contentItem());
        field.setManualClock(true);
        field.setLoader(&painter);
        field.setSize({900, 600});
        QImage seen;
        const auto run = [&](int frames) { for (int at = 0; at < frames; ++at) { field.advance(0.016f); seen = canvas.frame(); QTest::qWait(1); } };
        const auto shows = [&](int poster) {
            const QColor want = Painter::colorOf(QString::number(poster)), is = seen.pixelColor(field.posterRect(1).center().toPoint());
            return std::abs(want.red() - is.red()) + std::abs(want.green() - is.green()) + std::abs(want.blue() - is.blue()) <= 12;
        };
        const auto with = [](const QString &poster) { QJsonArray all = cards(0, 3); QJsonObject one = all[1].toObject(); one["poster"] = poster; all[1] = one; return all; };
        field.setCards(cards(0, 3), PosterField::Quiet);
        run(60);
        QVERIFY(shows(1));
        painter.holds = true;
        field.setCards(with("5"), PosterField::Reorder);
        run(30);
        QCOMPARE(painter.held.size(), size_t(1));
        QCOMPARE(painter.held[0].poster, "5");
        QVERIFY2(shows(1), "it was dark while the new one was on its way");
        field.setCards(with("7"), PosterField::Reorder);            // and another one before that came
        run(10);
        QVERIFY(shows(1));
        for (auto &one : std::exchange(painter.held, {})) { QImage image(one.layer, QImage::Format_RGBA8888_Premultiplied); image.fill(Painter::colorOf(one.poster)); one.done(image, false); }
        run(30);
        QVERIFY(shows(7));
        QCOMPARE(field.waiting(), 0);
        // The server does not answer: what is there stays, and the new one is asked for again. It has none: the old one is not this one's.
        field.setCards(with("8"), PosterField::Reorder);
        run(10);
        for (auto &one : std::exchange(painter.held, {})) one.done({}, true);
        run(10);
        QVERIFY(shows(7));
        QVERIFY(field.filled());
        field.retry();
        run(10);
        QCOMPARE(painter.held.size(), size_t(1));
        for (auto &one : std::exchange(painter.held, {})) one.done({}, false);
        run(10);
        QVERIFY(!shows(7));
        QVERIFY(field.filled());
        field.setCards(with("1"), PosterField::Reorder);
        run(10);
        for (auto &one : std::exchange(painter.held, {})) { QImage image(one.layer, QImage::Format_RGBA8888_Premultiplied); image.fill(Painter::colorOf(one.poster)); one.done(image, false); }
        run(40);
        QVERIFY(shows(1));
        field.setCards(with(""), PosterField::Reorder);
        run(10);
        QVERIFY(!shows(1));
    }

    // Until the captions are painted for a new size the old ones are shown: at their place, not cut off or gone.
    void theTitlesStayWhileTheSizeChanges()
    {
        if (!Canvas::draws) QSKIP("nothing is seen here");
        if (QFontDatabase::families().isEmpty()) QFontDatabase::addApplicationFont(qEnvironmentVariable("SystemRoot") + "/Fonts/segoeui.ttf");      // the offscreen platform has none
        if (QFontDatabase::families().isEmpty()) QSKIP("no font to write with");
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({900, 700});
        QVERIFY(canvas.begin());
        Painter painter;
        PosterField field(canvas.window.contentItem());
        field.setManualClock(true);
        field.setLoader(&painter);
        QImage seen;
        qreal zoomed = 1;
        const auto zoom = [&](qreal by) { zoomed = by; field.setZoom(by); field.setSize(QSizeF(canvas.window.size()) / by); field.setScale(by); field.setTransformOrigin(QQuickItem::TopLeft); };
        const auto run = [&](int frames) { for (int at = 0; at < frames; ++at) { field.advance(0.016f); seen = canvas.frame(); QTest::qWait(1); } };
        // From where to where the title of the first card has light in it, below its poster and the ring around that, in the item's own measure.
        const auto title = [&] {
            const QRectF rect = field.mapRectToScene(field.posterRect(0)).toRect();
            int first = -1, last = -1;
            for (int y = int(rect.bottom() + 4 * zoomed); y < std::min<int>(seen.height(), int(rect.bottom() + 60 * zoomed)); ++y)
                for (int x = int(rect.left()); x < rect.left() + rect.width() / 2; ++x) if (qGray(seen.pixel(x, y)) > 150) { if (first < 0) first = y; last = y; break; }
            return first < 0 ? QPointF(-1, -1) : QPointF((first - rect.bottom()) / zoomed, (last - rect.bottom()) / zoomed);
        };
        const auto near = [](QPointF a, QPointF b) { return std::abs(a.x() - b.x()) < 2.5 && std::abs(a.y() - b.y()) < 2.5; };
        const auto said = [](QPointF a, QPointF b) { return QString("%1 to %2, was %3 to %4").arg(a.x()).arg(a.y()).arg(b.x()).arg(b.y()); };
        zoom(1);
        field.setCards(cards(0, 12), PosterField::Quiet);
        run(80);
        const QPointF usual = title();
        QVERIFY2(usual.x() > 5 && usual.y() - usual.x() > 5, qPrintable(said(usual, usual)));
        for (const qreal by : {1.5, 0.8, 2.0}) {
            painter.holds = true;                                   // the new pictures take their time, so the old textures stay
            zoom(by);
            run(4);
            QVERIFY2(near(title(), usual), qPrintable(QString::number(by) + ": " + said(title(), usual)));
            painter.holds = false;
            for (auto &one : std::exchange(painter.held, {})) painter.load(std::move(one));
            run(100);
            QVERIFY2(near(title(), usual), qPrintable(QString::number(by) + " when done: " + said(title(), usual)));
        }
    }

    // A texture that cannot be made this time is no reason to give the native pages up: only one that never can.
    void aTextureThatFailsOnce()
    {
        if (!Canvas::draws) QSKIP("nothing fails here");
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({900, 600});
        QVERIFY(canvas.begin());
        Painter painter;
        PosterField field(canvas.window.contentItem());
        field.setLoader(&painter);
        QSignalSpy unsupported(&field, &PosterField::unsupported);
        field.setSize({34000, 600});                               // two cards as wide as no texture may be
        field.setLeastWidth(16900);
        field.setCards(cards(0, 4), PosterField::Quiet);
        const auto run = [&](int ms) { QElapsedTimer clock; clock.start(); while (clock.elapsed() < ms) { canvas.frame(); QTest::qWait(10); } };
        run(100);
        field.setLeastWidth(144);
        field.setSize({900, 600});
        run(900);
        QCOMPARE(unsupported.count(), 0);
        QVERIFY(field.filled());
        field.setSize({34000, 600});
        field.setLeastWidth(16900);
        run(1800);
        QCOMPARE(unsupported.count(), 1);
    }

    // The button went down on a card, newer data came, the button goes up: it was a click.
    void aClickWhileDataComes()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        Canvas canvas({900, 600});
        Painter painter;
        PosterField field(canvas.window.contentItem());
        field.setLoader(&painter);
        field.setSize({900, 600});
        field.setCards(cards(0, 40), PosterField::Quiet);
        QSignalSpy opened(&field, &PosterField::opened);
        const auto mouse = [&](QEvent::Type type, QPointF at, Qt::MouseButton button) {
            QMouseEvent event(type, at, at, at, button, type == QEvent::MouseButtonPress ? Qt::LeftButton : Qt::NoButton, Qt::NoModifier);
            QCoreApplication::sendEvent(&canvas.window, &event);
        };
        const QPointF at = field.posterRect(2).center();
        const auto click = [&](const QJsonArray &between, PosterField::Change change) {
            mouse(QEvent::MouseMove, at, Qt::NoButton);
            mouse(QEvent::MouseButtonPress, at, Qt::LeftButton);
            field.setCards(between, change);
            mouse(QEvent::MouseButtonRelease, at, Qt::LeftButton);
        };
        click(cards(0, 40), PosterField::Quiet);
        QCOMPARE(opened.count(), 1);
        QCOMPARE(opened[0][0].toInt(), 2);
        QCOMPARE(field.hoverIndex(), 2);                            // it stays raised as well
        click(cards(5, 30), PosterField::Reorder);                  // another one lies there now
        QCOMPARE(opened.count(), 1);
        click(cards(0, 0), PosterField::Quiet);
        QCOMPARE(opened.count(), 1);
    }

    // The page of a wall is made while its cards are here already: it goes to where the wall was left, once it has a size.
    void aPageMadeAfterItsData()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQuickRenderControl control;
        QQuickWindow window(&control);
        QJsonArray works, order;
        for (int at = 0; at < 300; ++at) { works << QJsonArray{QString::number(at), QString("w%1").arg(at), "", "", "", "", 0, 0, 0, "", 0, "x"}; order << at; }
        const auto say = [](const char *topic, const QJsonObject &data) { NativeKit::consume(QString::fromLatin1(topic), QJsonDocument(data).toJson(QJsonDocument::Compact)); };
        const auto page = [&](const QJsonObject &left) {
            say("wall.works", {{"lib", "late"}, {"rev", 1}, {"cards", works}});
            QJsonObject view{{"lib", "late"}, {"rev", 1}, {"seq", 1}, {"order", order}, {"reason", "back"}, {"focus", "250"}};
            for (auto one = left.begin(); one != left.end(); ++one) view[one.key()] = one.value();
            say("wall.view", view);
            QTest::qWait(60);
            auto item = itemOf(engine, "Item { id: page; width: 900; height: 600; property real at: -1; property int on: -2; WallData { library: 'late'; field: field; onFed: (y, change, focus) => { page.at = y; page.on = focus } } PosterField { id: field; anchors.fill: parent } }", window);
            QTest::qWait(30);
            const QList<QQuickItem *> fields = item->childItems();
            return std::make_pair(std::move(item), qobject_cast<PosterField *>(fields.value(0)));
        };
        const auto [byWork, field] = page({});
        QVERIFY(field);
        QCOMPARE(field->count(), 300);
        QCOMPARE(byWork->property("on").toInt(), 250);
        QVERIFY(byWork->property("at").toReal() > 600);
        QCOMPARE(byWork->property("at").toReal(), field->scrollFor(250, field->topPad(), field->bottomPad()));
        const auto [scrolled, other] = page({{"scroll", 1234}});
        QCOMPARE(scrolled->property("at").toReal(), 1234.0);
        // Not laid out, and asked all the same.
        PosterField bare;
        bare.setCards(cards(0, 10), PosterField::Reorder, 0, 3);
        QCOMPARE(bare.scrollFor(3, 0, 0), 0.0);
        QVERIFY(bare.cardRect(3).isNull() && !bare.move(0, 1));
        bare.setSize({900, 600});
        QVERIFY(!bare.cardRect(3).isNull());
        bare.setSize({0, 600});
        bare.setCards(cards(0, 400), PosterField::Reorder, 0, 390);
        QVERIFY(bare.cardRect(390).isNull());
        NativeKit::forget();
    }

    // Back from a work: the card is brought into sight, then the cards say the same place once more, then newer data comes.
    void toldTwiceWhereToStand()
    {
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQuickRenderControl control;
        QQuickWindow window(&control);
        QJsonArray works, order;
        for (int at = 0; at < 300; ++at) { works << QJsonArray{QString::number(at), QString("w%1").arg(at), "", "", "", "", 0, 0, 0, "", 0, "x"}; order << at; }
        const auto say = [](const char *topic, const QJsonObject &data) { NativeKit::consume(QString::fromLatin1(topic), QJsonDocument(data).toJson(QJsonDocument::Compact)); };
        const auto view = [&](int seq, const QJsonObject &rest) {
            QJsonObject one{{"lib", "twice"}, {"rev", 1}, {"seq", seq}, {"order", order}};
            for (auto each = rest.begin(); each != rest.end(); ++each) one[each.key()] = each.value();
            say("wall.view", one);
            QTest::qWait(60);
        };
        say("wall.works", {{"lib", "twice"}, {"rev", 1}, {"cards", works}});
        view(1, {{"reason", "open"}, {"focus", "0"}});
        // As WallPage.qml does it: the page scrolls, and the field follows the page.
        auto page = itemOf(engine, "Item { id: page; width: 900; height: 600; property real stands: 0; WallData { library: 'twice'; field: field; onFed: (y, change, focus) => { if (Math.abs(y - page.stands) > .5) page.stands = y } } PosterField { id: field; anchors.fill: parent; scrollY: page.stands } }", window);
        QTest::qWait(30);
        auto *field = qobject_cast<PosterField *>(page->childItems().value(0));
        QVERIFY(field);
        const qreal place = field->scrollFor(250, field->topPad(), field->bottomPad());
        QVERIFY(place > 600);
        page->setProperty("stands", place);
        view(2, {{"reason", "back"}, {"focus", "250"}, {"scroll", QJsonValue::Null}});
        QCOMPARE(page->property("stands").toReal(), place);
        QCOMPARE(field->scrollY(), place);
        QVERIFY(field->cardRect(250).y() < 600);
        view(3, {{"reason", "data"}, {"focus", "250"}, {"keep", true}});
        QCOMPARE(page->property("stands").toReal(), place);
        QCOMPARE(field->scrollY(), place);
        NativeKit::forget();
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
