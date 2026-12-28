#import "TigerestPages.h"

#include "MobilePages.h"
#include "PageRelay.h"

#include <QColor>
#include <QDebug>
#include <QDir>
#include <QEvent>
#include <QGuiApplication>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickView>
#include <QWindow>
#include <memory>
#import <objc/runtime.h>

// Qt's iOS plugin names the app's main() in a start-up trampoline that a UIKit app never enters. The
// reference has to be met inside this framework: left to the app, it is bound when the app starts, and
// archiving strips main() from the app's exports, so every archived build would end there.
__attribute__((visibility("hidden"))) int main(int, char **) { return 1; }

namespace {
class EmbeddedQuickView final : public QQuickView
{
public:
    using QQuickView::QQuickView;

protected:
    bool event(QEvent *event) override
    {
        // The iOS plugin activates the top-level window on first touch.
        // Here that is a plain UIKit container, which cannot take focus.
        // Activate its Quick child before dispatching a tap to a TextInput,
        // without taking the keyboard away from a WebKit login or sheet.
        if ((event->type() == QEvent::TouchBegin || event->type() == QEvent::MouseButtonPress)
            && QGuiApplication::focusWindow() != this)
            requestActivate();
        return QQuickView::event(event);
    }
};
}

// QWindow::fromWinId retains the UIView. Keep ownership of the QWindow on
// the host, never on the view, and clear this non-owning link before teardown.
@interface TGPageCanvas : UIView
@property (nonatomic, assign) QQuickView *stage;
- (void)syncSurface;
@end

@implementation TGPageCanvas
- (void)syncSurface
{
    if (!_stage)
        return;
    // Qt's iOS window checks its own visibility and geometry, not the
    // visibility of a foreign UIKit ancestor. Avoid exposing Metal before
    // attachment, or leaving an offscreen surface rendering under video.
    const QRect area = QRectF::fromCGRect(self.bounds).toRect();
    if (!self.window || area.isEmpty()) {
        _stage->hide();
        return;
    }
    // The canvas reaches the edges of the window. What the system lays over them, and where the web page
    // begins (the corner of the safe area), is told together with the size, so that no frame is drawn in between.
    // Above a docked keyboard the canvas ends at the keyboard, and its own bottom inset is 0.
    if (auto *root = _stage->rootObject()) {
        const UIEdgeInsets safe = self.safeAreaInsets;
        root->setProperty("insets", QStringLiteral("%1,%2,%3,%4").arg(safe.left).arg(safe.top).arg(safe.right).arg(safe.bottom));
        root->setProperty("webOrigin", QStringLiteral("%1,%2").arg(safe.left).arg(safe.top));
    }
    // The child window uses points relative to the canvas, including on iPad.
    if (_stage->geometry() != area)
        _stage->setGeometry(area);
    _stage->setVisible(!self.hidden);
}
- (void)didMoveToWindow
{
    [super didMoveToWindow];
    [self syncSurface];
}
- (void)setHidden:(BOOL)hidden
{
    [super setHidden:hidden];
    [self syncSurface];
}
- (void)layoutSubviews
{
    [super layoutSubviews];
    [self syncSurface];
}
- (void)safeAreaInsetsDidChange
{
    [super safeAreaInsetsDidChange];
    [self syncSurface];
}
@end

// Qt draws at the pace of a display link that asks for no rate, and an iPhone gives such a link 60 frames
// (QTBUG-117756). Its own method that makes the link is wrapped, to ask for all the screen can do. At rest
// Qt pauses the link as before. Before Qt starts: it makes the link as it finds the screen.
static void askForEveryFrame(void)
{
    const SEL name = NSSelectorFromString(@"displayLinkWithBlock:");
    const Method method = class_getInstanceMethod(UIScreen.class, name);
    if (!method)
        return;
    using Make = CADisplayLink *(*)(UIScreen *, SEL, id);
    const Make make = reinterpret_cast<Make>(method_getImplementation(method));
    method_setImplementation(method, imp_implementationWithBlock(^CADisplayLink *(UIScreen *screen, id tick) {
        CADisplayLink *link = make(screen, name, tick);
        const float most = screen.maximumFramesPerSecond;
        if (most > 60)
            link.preferredFrameRateRange = CAFrameRateRangeMake(MIN(80, most), most, most);
        return link;
    }));
}

@implementation TGNativePages {
    TGPageCanvas *_container;
    std::unique_ptr<QWindow> _parent;
    std::unique_ptr<QQuickView> _stage;
    std::unique_ptr<PageRelay> _relay;
}

- (nullable instancetype)init
{
    if (!(self = [super init]))
        return nil;
    NSAssert(NSThread.isMainThread, @"UIKit and Qt Quick share the main thread");
    // The iOS platform plugin integrates with the existing CFRunLoop. Construct
    // Qt after UIApplicationMain, once per process; do not call exec().
    if (!QCoreApplication::instance()) {
        static char name[] = "TigerestTheater";
        static char *args[] = {name, nullptr};
        static int count = 1;
        const QString workingDirectory = QDir::currentPath();
        askForEveryFrame();
        static QGuiApplication application(count, args);
        application.setQuitOnLastWindowClosed(false);
        QDir::setCurrent(workingDirectory);
    }
    _container = [[TGPageCanvas alloc] initWithFrame:CGRectZero];
    _container.clipsToBounds = YES;
    _container.hidden = YES;
    _parent.reset(QWindow::fromWinId(reinterpret_cast<WId>((__bridge void *)_container)));
    if (!_parent)
        return nil;
    _stage = std::make_unique<EmbeddedQuickView>(_parent.get());
    _stage->setColor(QColor(9, 11, 17));
    _stage->setResizeMode(QQuickView::SizeRootObjectToView);
    MobilePages::install(_stage->engine());
    _stage->setSource(QUrl(QStringLiteral("qrc:/mobile/MobileStage.qml")));
    auto *root = _stage->rootObject();
    if (!root || _stage->status() != QQuickView::Ready)
        return nil;
    if (!root->setProperty("webAbove", true))
        return nil;
    __weak TGNativePages *weakSelf = self;
    _relay = std::make_unique<PageRelay>();
    // A scene-graph initialization failure would otherwise abort the app.
    // Defer the fallback until after Qt has unwound the rendering operation.
    QObject::connect(_stage.get(), &QQuickWindow::sceneGraphError, _relay.get(),
        [weakSelf](QQuickWindow::SceneGraphError, const QString &message) {
            qWarning() << "Qt Quick renderer unavailable:" << message;
            auto block = weakSelf.rendererFailed;
            if (block) block();
        }, Qt::QueuedConnection);
    _relay->deliver = [weakSelf](const QString &json) {
        auto block = weakSelf.outbound;
        if (block) block(json.toNSString());
    };
    _relay->present = [weakSelf](bool on) {
        auto block = weakSelf.shown;
        if (block) block(on);
    };
    // A dialog hands touch to WebKit but keeps Qt drawing. Sign-out, a web
    // route, or starting video must also remove the canvas itself immediately.
    _relay->updateDrawing = [weakSelf, root] {
        weakSelf.canvas.hidden = !root->property("drawing").toBool();
    };
    _relay->back = [weakSelf] {
        auto block = weakSelf.unhandledBack;
        if (block) block();
    };
    if (!QObject::connect(root, SIGNAL(outbound(QString)), _relay.get(), SLOT(outbound(QString)))
        || !QObject::connect(root, SIGNAL(shown(bool)), _relay.get(), SLOT(shown(bool)))
        || !QObject::connect(root, SIGNAL(drawingChanged()), _relay.get(), SLOT(drawingChanged()))
        || !QObject::connect(root, SIGNAL(unhandledBack()), _relay.get(), SLOT(unhandledBack())))
        return nil;
    _container.stage = _stage.get();
    return self;
}

- (UIView *)canvas { return _container; }

// Qt runs on UIKit's loop here, without exec(). What QML lets go of during a call from Swift is marked
// for a loop that never starts, so the page of the last account stayed drawn under the next one. It is
// deleted as soon as the call has returned: asked for by type, Qt deletes what was marked at this level.
- (void)settle
{
    QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete);
}

- (BOOL)receive:(NSString *)json address:(NSString *)address
{
    const bool taken = QMetaObject::invokeMethod(_stage->rootObject(), "receive", Qt::DirectConnection,
        Q_ARG(QString, QString::fromNSString(json)), Q_ARG(QString, QString::fromNSString(address)));
    [self settle];
    return taken;
}

- (BOOL)control:(NSString *)action
{
    const bool taken = QMetaObject::invokeMethod(_stage->rootObject(), "control", Qt::DirectConnection,
        Q_ARG(QString, QString::fromNSString(action)));
    [self settle];
    return taken;
}

- (NSInteger)itemCount { return _stage->rootObject()->findChildren<QQuickItem *>().size(); }

- (void)dealloc
{
    _container.stage = nullptr;
    _relay.reset();
    _stage.reset();
    _parent.reset();
}
@end
