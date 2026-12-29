// The native pages without the client: see README.md.
#include "FakeHost.h"
#include "Meter.h"
#include "NativeKit.h"
#include "Pictures.h"
#include "Player.h"
#include "PosterField.h"
#include "WallCard.h"
#include <QCommandLineParser>
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QPointer>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlIncubationController>
#include <QQuickGraphicsConfiguration>
#include <QQuickItem>
#include <QQuickRenderControl>
#include <QQuickRenderTarget>
#include <QQuickWindow>
#include <QScreen>
#include <QStandardPaths>
#include <QColorSpace>
#include <QSurfaceFormat>
#include <rhi/qrhi.h>
#ifdef Q_OS_MACOS
#include <ApplicationServices/ApplicationServices.h>
#endif

namespace {
// The window's scene drawn into a texture, on this thread, at most `hz` times a second and only when
// something changed: as many frames as a window would draw.
class Offscreen : public QObject
{
public:
    Offscreen(QSize size, int hz, bool timestamps, Meter *meter) : m_meter(meter)
    {
        window = std::make_unique<QQuickWindow>(&m_control);
        QQuickGraphicsConfiguration graphics;
        graphics.setTimestamps(timestamps);
        window->setGraphicsConfiguration(graphics);
        window->setColor(Qt::black);
        window->setGeometry(0, 0, size.width(), size.height());
        window->contentItem()->setSize(size);
        const auto wanted = [this] { m_wanted = true; };
        connect(&m_control, &QQuickRenderControl::renderRequested, this, wanted);
        connect(&m_control, &QQuickRenderControl::sceneChanged, this, wanted);
        m_pace.setTimerType(Qt::PreciseTimer);
        m_pace.setInterval(std::max(1, 1000 / hz));
        connect(&m_pace, &QTimer::timeout, this, [this] { if (m_wanted) frame(false); });
    }
    ~Offscreen() override { close(); }
    bool begin()
    {
        if (!m_control.initialize()) return false;
        fit();
        workedMs(nullptr, m_worked);
        m_pace.start();
        return true;
    }
    void close() { if (!m_texture) return; m_pace.stop(); free(); m_control.invalidate(); }
    void resize(QSize size) { window->setGeometry(0, 0, size.width(), size.height()); window->contentItem()->setSize(size); free(); fit(); m_wanted = true; }
    QImage frame(bool take)
    {
        m_wanted = false;
        m_control.polishItems();
        m_control.beginFrame();
        m_control.sync();
        const float gui = workedMs(nullptr, m_worked);         // everything since the last frame: scripts, bindings, polish, sync
        m_control.render();
        QRhiReadbackResult read;
        if (take) {
            QRhiResourceUpdateBatch *batch = m_control.rhi()->nextResourceUpdateBatch();
            batch->readBackTexture(QRhiReadbackDescription(m_texture.get()), &read);
            m_control.commandBuffer()->resourceUpdate(batch);
        }
        const float gpu = float(m_control.commandBuffer()->lastCompletedGpuTime() * 1000);
        m_control.endFrame();
        m_meter->add(gui, workedMs(nullptr, m_worked), gpu);
        if (!take) return {};
        const QImage image = QImage(reinterpret_cast<const uchar *>(read.data.constData()), read.pixelSize.width(), read.pixelSize.height(), QImage::Format_RGBA8888_Premultiplied).copy();
        workedMs(nullptr, m_worked);
        return m_control.rhi()->isYUpInFramebuffer() ? image.mirrored() : image;
    }
    std::unique_ptr<QQuickWindow> window;
private:
    void free() { m_target.reset(); m_pass.reset(); m_depth.reset(); m_texture.reset(); }
    void fit()
    {
        QRhi *rhi = m_control.rhi();
        const QSize size = window->size() * window->effectiveDevicePixelRatio();
        m_texture.reset(rhi->newTexture(QRhiTexture::RGBA8, size, 1, QRhiTexture::RenderTarget | QRhiTexture::UsedAsTransferSource));
        m_depth.reset(rhi->newRenderBuffer(QRhiRenderBuffer::DepthStencil, size));
        if (!m_texture->create() || !m_depth->create()) qFatal("no texture of %dx%d", size.width(), size.height());
        QRhiTextureRenderTargetDescription description{QRhiColorAttachment(m_texture.get())};
        description.setDepthStencilBuffer(m_depth.get());
        m_target.reset(rhi->newTextureRenderTarget(description));
        m_pass.reset(m_target->newCompatibleRenderPassDescriptor());
        m_target->setRenderPassDescriptor(m_pass.get());
        if (!m_target->create()) qFatal("no render target");
        QQuickRenderTarget to = QQuickRenderTarget::fromRhiRenderTarget(m_target.get());
        to.setDevicePixelRatio(window->effectiveDevicePixelRatio());
        window->setRenderTarget(to);
    }
    QQuickRenderControl m_control;
    std::unique_ptr<QRhiTexture> m_texture;
    std::unique_ptr<QRhiRenderBuffer> m_depth;
    std::unique_ptr<QRhiTextureRenderTarget> m_target;
    std::unique_ptr<QRhiRenderPassDescriptor> m_pass;
    Meter *m_meter;
    QTimer m_pace;
    quint64 m_worked = 0;
    bool m_wanted = true;
};

// The two threads of a real window.
void watch(QQuickWindow *window, Meter *meter)
{
    struct Work { void *gui = nullptr; quint64 guiAt = 0, renderAt = 0; float guiMs = 0; };
    auto work = std::make_shared<Work>();
#ifdef Q_OS_WIN
    DuplicateHandle(GetCurrentProcess(), GetCurrentThread(), GetCurrentProcess(), &work->gui, THREAD_QUERY_LIMITED_INFORMATION, FALSE, 0);
#elif defined(Q_OS_MACOS)
    // Called on the interface's thread; beforeSynchronizing comes on the one that draws.
    work->gui = reinterpret_cast<void *>(quintptr(pthread_mach_thread_np(pthread_self())));
#endif
    QObject::connect(window, &QQuickWindow::beforeSynchronizing, window, [work] { work->guiMs = workedMs(work->gui, work->guiAt); }, Qt::DirectConnection);
    QObject::connect(window, &QQuickWindow::frameSwapped, window, [work, window, meter] {
        float gpu = 0;
        if (auto *chain = window->swapChain()) if (auto *commands = chain->currentFrameCommandBuffer()) gpu = float(commands->lastCompletedGpuTime() * 1000);
        meter->add(work->guiMs, workedMs(nullptr, work->renderAt), gpu);
    }, Qt::DirectConnection);
}

// --slow: names what kept the interface's thread busy for longer than that.
class App : public QGuiApplication
{
public:
    using QGuiApplication::QGuiApplication;
    double most = 0;
    bool notify(QObject *to, QEvent *event) override
    {
        if (most <= 0 || m_inside) return QGuiApplication::notify(to, event);
        const QByteArray name = to->metaObject()->className() + QByteArray(" ") + to->objectName().toUtf8();
        const int type = event->type();
        quint64 at = 0;
        workedMs(nullptr, at);
        m_inside = true;
        const bool taken = QGuiApplication::notify(to, event);
        m_inside = false;
        if (const float ms = workedMs(nullptr, at); ms > most) qInfo("slow %6.2f ms  %s, event %d", ms, name.constData(), type);
        return taken;
    }
private:
    bool m_inside = false;
};

// A window that is measured or looked at beside other work must not answer the real mouse.
class Deaf : public QObject
{
    bool eventFilter(QObject *, QEvent *event) override
    {
        switch (event->type()) {
        case QEvent::MouseMove: case QEvent::MouseButtonPress: case QEvent::MouseButtonRelease: case QEvent::Wheel: case QEvent::Enter: case QEvent::Leave: case QEvent::HoverMove: return event->spontaneous();
        default: return false;
        }
    }
};
}

int main(int argc, char **argv)
{
    // Before the application is there: a size in --size is a size in pixels divided by --scale, whatever screen this is.
    bool window = false, hidden = false;
    double scale = 0;
    qputenv("QT_ASSUME_STDERR_HAS_CONSOLE", "1");
    for (int at = 1; at < argc; ++at) {
        const QByteArray one(argv[at]);
        if (one == "--scale" && at + 1 < argc) scale = QByteArray(argv[at + 1]).toDouble();
        window |= one == "--window";
        hidden |= one == "--shot" || one == "--script" || one == "--bench";
    }
    hidden &= !window;
    if (scale > 0 || hidden) {
        qputenv("QT_ENABLE_HIGHDPI_SCALING", "0");
        double own = 1;
#ifdef Q_OS_MACOS
        // The two pixels to a point of a Retina screen are not Qt's and stay: they are taken off here.
        if (qgetenv("QT_QPA_PLATFORM") != "offscreen") if (CGDisplayModeRef mode = CGDisplayCopyDisplayMode(CGMainDisplayID())) {
            if (const size_t points = CGDisplayModeGetWidth(mode)) own = double(CGDisplayModeGetPixelWidth(mode)) / double(points);
            CGDisplayModeRelease(mode);
        }
#endif
        if (scale > 0 || own != 1) qputenv("QT_SCALE_FACTOR", QByteArray::number((scale > 0 ? scale : 1) / own));
    }
#ifdef Q_OS_MACOS
    // As the client asks for it: colours as they are meant, and an OpenGL that has arrays of textures.
    QSurfaceFormat format = QSurfaceFormat::defaultFormat();
    format.setVersion(3, 2);
    format.setProfile(QSurfaceFormat::CoreProfile);
    format.setColorSpace(QColorSpace::SRgb);
    QSurfaceFormat::setDefaultFormat(format);
#endif
    App app(argc, argv);
    QGuiApplication::setApplicationName("native_pages_preview");
    QCommandLineParser parser;
    parser.setApplicationDescription("The native pages without the client. README.md beside the sources says more.");
    parser.addHelpOption();
    parser.addOptions({
        {"samples", "folder with start.json and answers.json or answers.js", "folder"},
        {"page", "kit, or a .qml file, in place of the stage", "page", "stage"},
        {"qml-dir", "where the pages are read from (src/ui/native of these sources, unless --packed)", "folder", NATIVE_QML_DIR},
        {"packed", "the pages as they are built into the program"},
        {"size", "window size", "WxH", "1600x900"},
        {"scale", "device pixels to a pixel", "n"},
        {"zoom", "the page's own zoom (Ctrl +)", "n", "1"},
        {"shot", "picture after --after ms, then the end", "file"},
        {"after", "ms", "ms", "1500"},
        {"script", "steps.json, then the end", "file"},
        {"set", "a property of the page, before it is seen; may be given more than once", "name=value"},
        {"shots", "folder for the pictures of a script", "folder", "."},
        {"slow", "name what takes the interface's thread longer than this", "ms"},
        {"bench", "measure the parts marked in the script; without one a scroll and a click through the page"},
        {"window", "a window also with --shot, --script or --bench"},
        {"screen", "which screen (0, 1, ...); without it the last one", "n"},
        {"hz", "frames a second at most, without a window", "n", "60"},
        {"latency", "ms until a call is answered", "ms", "30"},
        {"motion", "full, calm or off", "motion"},
        {"api", "d3d11, gl, vulkan, metal, software, null (draws nothing: for tests)", "api"},
        {"works", "check: nothing may be written to the log as a warning"}});
    parser.process(app);

    const QString api = parser.value("api");
    if (!api.isEmpty()) QQuickWindow::setGraphicsApi(api == "gl" ? QSGRendererInterface::OpenGL : api == "vulkan" ? QSGRendererInterface::Vulkan : api == "metal" ? QSGRendererInterface::Metal : api == "software" ? QSGRendererInterface::Software : api == "null" ? QSGRendererInterface::Null : QSGRendererInterface::Direct3D11);
    if (api != "software") { qunsetenv("QT_QUICK_BACKEND"); if (QGuiApplication::platformName() == "offscreen") QQuickWindow::setSceneGraphBackend("rhi"); }      // that platform asks for the software renderer
    const QStringList numbers = parser.value("size").split(u'x');
    const QSize size(numbers.value(0).toInt(), numbers.value(1).toInt());
    if (size.isEmpty()) { qCritical("--size WxH"); return 2; }
    const bool measured = parser.isSet("bench");
    app.most = parser.value("slow").toDouble();

    static std::atomic<int> s_warnings{0};
    static QtMessageHandler s_before = qInstallMessageHandler([](QtMsgType type, const QMessageLogContext &context, const QString &text) { if (type != QtDebugMsg && type != QtInfoMsg && !text.contains("font directory") && !text.contains("is used before its declaration") && !text.startsWith("Populating font family aliases")) ++s_warnings; s_before(type, context, text); });
    qSetMessagePattern("%{if-warning}WARNING %{endif}%{if-critical}ERROR %{endif}%{message}");

    QQmlEngine engine;
    FakeHost host;
    if (parser.isSet("samples") && !host.load(parser.value("samples"))) return 2;
    host.setLatency(parser.value("latency").toInt());
    if (parser.isSet("motion")) { QVariantMap prefs = host.prefs(); prefs["motion"] = parser.value("motion"); host.publish("prefs", prefs); }
    NativeKit::Options options;                                  // no folder: the disk is left alone
    options.makers = previewPictures(host.folder().isEmpty() ? QDir::currentPath() : host.folder());
    NativeKit::install(&engine, options);
    readyForLabels();      // the made-up posters have a title, painted in the pool of the pictures
    engine.rootContext()->setContextProperty("nativePages", &host);

    const bool packed = parser.isSet("packed");
    const QString folder = QDir(parser.value("qml-dir")).absolutePath();
    const QUrl base = packed ? QUrl("qrc:/native/") : QUrl::fromLocalFile(folder + u'/');
    QQmlComponent component(&engine);
    const QString page = parser.value("page");
    if (page == "stage") component.loadUrl(base.resolved(QUrl("NativeStage.qml")));
    else {
        // Read as if it lay beside the stage, so that import "kit" finds the parts either way.
        QFile file(page == "kit" ? QStringLiteral(PREVIEW_DIR "/KitPage.qml") : page);
        if (!file.open(QIODevice::ReadOnly)) { qCritical("no page %s", qPrintable(file.fileName())); return 2; }
        component.setData(file.readAll(), base.resolved(QUrl("KitPage.qml")));
    }
    if (component.isError()) { for (const QQmlError &one : component.errors()) qCritical().noquote() << one.toString(); return 1; }

    Meter meter;
    std::unique_ptr<Offscreen> offscreen;
    std::unique_ptr<QQuickWindow> shown;
    QQuickWindow *view = nullptr;
    Deaf deaf;
    if (hidden) {
        offscreen = std::make_unique<Offscreen>(size, std::max(1, parser.value("hz").toInt()), measured, &meter);
        view = offscreen->window.get();
    } else {
        shown = std::make_unique<QQuickWindow>();
        view = shown.get();
        view->setColor(Qt::black);
        view->setTitle("native_pages_preview");
        const auto screens = QGuiApplication::screens();
        QScreen *screen = screens.value(parser.isSet("screen") ? parser.value("screen").toInt() : int(screens.size()) - 1, screens.last());
        view->setScreen(screen);
        view->resize(size);
        view->setPosition(screen->geometry().center() - QPoint(size.width() / 2, size.height() / 2));
        // Beside somebody's work: it neither takes the keyboard nor answers the real mouse when a script plays.
        if (parser.isSet("script") || measured || parser.isSet("shot")) { view->setFlag(Qt::WindowDoesNotAcceptFocus); view->installEventFilter(&deaf); QQuickGraphicsConfiguration graphics; graphics.setTimestamps(true); view->setGraphicsConfiguration(graphics); }
        watch(view, &meter);
    }

    // As in the client: what is made in advance is made in small parts between the frames.
    engine.setIncubationController(view->incubationController());
    QObject *made = component.create();
    std::unique_ptr<QQuickItem> root(qobject_cast<QQuickItem *>(made));
    if (!root) { for (const QQmlError &one : component.errors()) qCritical().noquote() << one.toString(); return 1; }
    const auto fit = [&] { root->setSize(view->size()); };
    root->setParentItem(view->contentItem());
    fit();
    QObject::connect(view, &QQuickWindow::widthChanged, root.get(), fit);
    QObject::connect(view, &QQuickWindow::heightChanged, root.get(), fit);
    std::unique_ptr<QObject> pinch;
    if (root->property("zoom").isValid()) {
        root->setProperty("zoom", parser.value("zoom").toDouble());
        QQmlComponent over(&engine, QUrl::fromLocalFile(QStringLiteral(PREVIEW_DIR "/Pinch.qml")));
        pinch.reset(over.createWithInitialProperties({{"page", QVariant::fromValue(root.get())}, {"parent", QVariant::fromValue(view->contentItem())}}));
        if (!pinch) { for (const QQmlError &one : over.errors()) qCritical().noquote() << one.toString(); return 1; }
    }
    for (const QString &one : parser.values("set")) if (!root->setProperty(qPrintable(one.section('=', 0, 0)), one.section('=', 1))) { qCritical("the page has no %s", qPrintable(one.section('=', 0, 0))); return 2; }
    root->setFocus(true);
    root->forceActiveFocus();
    if (offscreen && !offscreen->begin()) { qCritical("no graphics"); return 3; }
    if (shown) shown->show();
    host.pages = &engine;
    host.meter = &meter;
    host.start();

    Player player(view, &engine, &host, &meter, [&] { return offscreen ? offscreen->frame(true) : shown->grabWindow(); }, parser.value("shots"));
    player.resize = [&](QSize to) { if (offscreen) offscreen->resize(to); else shown->resize(to); };
    int result = 0;
    const auto end = [&](int failed) {
        if (measured) fputs(qPrintable(meter.report()), stdout);
        result = failed || (parser.isSet("works") && s_warnings) ? 1 : 0;
        QCoreApplication::exit(result);
    };
    if (parser.isSet("script")) {
        QFile file(parser.value("script"));
        QJsonParseError error;
        const QJsonArray steps = file.open(QIODevice::ReadOnly) ? QJsonDocument::fromJson(file.readAll(), &error).array() : QJsonArray();
        if (steps.isEmpty()) { qCritical("no steps in %s: %s", qPrintable(file.fileName()), qPrintable(error.errorString())); return 2; }
        QTimer::singleShot(0, &player, [&, steps] { player.play(steps, end); });
    } else if (measured) {
        const QPointF middle(size.width() / 2.0, size.height() / 2.0);
        const QJsonArray at{middle.x(), middle.y()};
        player.play({QJsonObject{{"wait", 1500}}, QJsonObject{{"mark", "scroll down"}}, QJsonObject{{"wheel", 20}, {"at", at}, {"ms", 70}}, QJsonObject{{"wait", 700}}, QJsonObject{{"mark", "scroll up"}}, QJsonObject{{"wheel", -20}, {"at", at}, {"ms", 70}}, QJsonObject{{"wait", 700}}, QJsonObject{{"mark", "pointer"}}, QJsonObject{{"move", QJsonArray{size.width() * 0.1, size.height() * 0.7}}, {"ms", 700}}, QJsonObject{{"move", QJsonArray{size.width() * 0.9, size.height() * 0.6}}, {"ms", 900}}, QJsonObject{{"mark", ""}}, QJsonObject{{"wait", 900}}, QJsonObject{{"still", 0}}}, end);
    } else if (parser.isSet("shot")) {
        const QString file = parser.value("shot");
        QTimer::singleShot(parser.value("after").toInt(), &player, [&, file] { player.save(file); end(0); });
    }
    const int code = app.exec();
    // The nodes go while the device still stands.
    pinch.reset(); root.reset();
    if (offscreen) offscreen->close();
    shown.reset(); offscreen.reset();
    return code;
}
