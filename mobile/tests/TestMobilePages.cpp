#include "MobilePages.h"
#include "NativeKit.h"
#include "PosterField.h"
#include <QQuickRenderControl>
#include <QGuiApplication>
#include <QInputMethodEvent>
#include <QJSValue>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickView>
#include <QStandardPaths>
#include <QTcpServer>
#include <QtTest>
#include <algorithm>
#include <memory>

namespace {
QString json(const QJsonArray &array)
{
    return QString::fromUtf8(QJsonDocument(array).toJson(QJsonDocument::Compact));
}

QQuickItem *findItem(QQuickItem *root, const QString &name)
{
    if (!root || !root->isVisible()) return nullptr;
    if (root->objectName() == name) return root;
    for (auto *child : root->childItems())
        if (auto *found = findItem(child, name)) return found;
    return nullptr;
}

// One page of the libraries by itself, with a server made up in QML. No frame is drawn.
struct Page
{
    QQmlEngine engine;
    QQuickRenderControl control;
    QQuickWindow window{&control};
    std::unique_ptr<QQuickItem> item;
    QPointingDevice *finger = QTest::createTouchDevice(QInputDevice::DeviceType::TouchScreen);
    QString error;

    explicit Page(const QByteArray &qml, QSize size = {360, 760})
    {
        NativeKit::install(&engine, {});
        window.resize(size);
        NativeKit::instance()->watchWheel(&window);
        QQmlComponent component(&engine);
        component.setData("import QtQuick\nimport \"qrc:/native/wall\"\nimport \"qrc:/native/kit\"\n" + qml, {});
        item.reset(qobject_cast<QQuickItem *>(component.beginCreate(engine.rootContext())));
        error = component.errorString();
        if (!item) return;
        item->setParentItem(window.contentItem());
        item->setSize(size);
        component.completeCreate();
    }
    QQuickItem *find(const QString &name) { polish(); return findItem(item.get(), name); }
    void polish()
    {
        const auto all = [](auto &&self, QQuickItem *one) -> void { one->ensurePolished(); for (auto *child : one->childItems()) self(self, child); };
        all(all, item.get());
    }
    QVariant ask(const char *function)
    {
        QVariant said;
        QMetaObject::invokeMethod(item.get(), function, Q_RETURN_ARG(QVariant, said));
        return said;
    }
    void tap(QPointF at)
    {
        QTest::touchEvent(&window, finger).press(0, at.toPoint(), &window);
        QTest::touchEvent(&window, finger).release(0, at.toPoint(), &window);
    }
    // What a keyboard has not finished yet, and what it has.
    void compose(QQuickItem *field, const QString &open, const QString &done = {})
    {
        QInputMethodEvent event(open, {});
        if (!done.isEmpty()) event.setCommitString(done);
        QCoreApplication::sendEvent(field, &event);
    }
};

// Where the text of a Field is typed.
QQuickItem *inputOf(QQuickItem *field)
{
    if (field->inherits("QQuickTextInput")) return field;
    for (auto *child : field->childItems())
        if (auto *found = inputOf(child)) return found;
    return nullptr;
}

// Everything of the page that a finger can press, as far as a touch counts for it.
void targets(QQuickItem *item, QQuickItem *page, QList<std::pair<QString, QRectF>> &all)
{
    if (!item->isVisible() || !item->isEnabled()) return;
    if (item->property("reach").isValid() && item->isVisible()) {
        const auto by = item->property("reach").value<QJSValue>();
        QRectF rect = item->boundingRect();
        if (by.isArray()) rect.adjust(-by.property(0).toNumber(), -by.property(1).toNumber(), by.property(2).toNumber(), by.property(3).toNumber());
        all << std::pair(item->objectName().isEmpty() ? item->property("text").toString() : item->objectName(), item->mapRectToItem(page, rect));
    }
    for (auto *child : item->childItems()) targets(child, page, all);
}

const char library[] = R"(
    LibraryPage {
        id: page
        current: true
        view: ({libraryId: "d", browse: {id: "d", title: "文件夹", kind: "folder"}})
        property var asked: []
        property var titles: ["Friday", "Friend", "水果"]
        property var pictures: ({})
        QtObject {
            id: server
            property var bar: ({})
            property var session: ({})
            function call(method, args, done) {
                if (method === "wall.browse") {
                    page.asked = page.asked.concat([args.text]);
                    const rows = page.titles.filter(one => one.toLowerCase().includes(args.text)).map(one => ({id: one, title: one, kind: "photo", type: "Photo", full: page.pictures[one] || ""}));
                    Qt.callLater(() => done(true, {rows: rows, total: rows.length, next: -1}));
                }
                return "";
            }
        }
        function said() { return asked.join("|") }
        function names() { return rows.map(one => one.title).join("|") }
        function forget() { asked = [] }
        Component.onCompleted: { Theme.width = Qt.binding(() => page.width); Theme.height = Qt.binding(() => page.height); Theme.prefs = {motion: "off"}; Ui.host = server; enterDirectory("open") }
    })";
}

class TestMobilePages : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        MobilePages::install(nullptr);
    }

    void embeddedStage()
    {
        QQuickView view;
        QStringList warnings;
        connect(view.engine(), &QQmlEngine::warnings, this, [&](const QList<QQmlError> &errors) {
            for (const auto &error : errors) warnings << error.toString();
        });
        view.setResizeMode(QQuickView::SizeRootObjectToView);
        view.resize(360, 760);
        view.setSource(QUrl("qrc:/mobile/MobileStage.qml"));
        QCOMPARE(view.status(), QQuickView::Ready);
        QVERIFY(QFile::exists(":/shaders/wall.frag.qsb"));
        QVERIFY(QFile::exists(":/web-client/extension/home-art/tigerest.png"));
        auto *root = view.rootObject();
        QSignalSpy out(root, SIGNAL(outbound(QString)));
        QSignalSpy shown(root, SIGNAL(shown(bool)));
        QSignalSpy back(root, SIGNAL(unhandledBack()));
        QSignalSpy drawing(root, SIGNAL(drawingChanged()));
        QVERIFY(drawing.isValid());
        QVERIFY(out.isValid() && shown.isValid() && back.isValid());
        const QString url = "https://fixture.invalid/web/index.html";
        auto frame = [&](const QString &text) {
            QVERIFY(QMetaObject::invokeMethod(root, "receive", Q_ARG(QString, text), Q_ARG(QString, url)));
        };
        auto control = [&](const QString &name) {
            QVERIFY(QMetaObject::invokeMethod(root, "control", Q_ARG(QString, name)));
        };
        auto attach = [&](const QString &origin) {
            frame(json({"attach", "document", QJsonObject{{"protocol", 1}, {"kind", "emby"}, {"origin", origin},
                        {"methods", QJsonArray{"home.start", "home.folder", "home.library", "wall.browse", "play", "back", "wall.ready", "work.start", "menu", "ui", "open"}}}}));
        };
        auto event = [&](int i) { return QJsonDocument::fromJson(out.at(i).first().toString().toUtf8()).array(); };
        attach("https://other.invalid");
        QCOMPARE(out.size(), 1);
        QCOMPARE(event(0).at(2).toObject().value("reason").toString(), "address");
        attach("https://fixture.invalid");
        QCOMPARE(out.size(), 2);
        const auto answer = event(1).at(2).toObject();
        QVERIFY(answer.value("accepted").toBool());
        const int epoch = answer.value("epoch").toInt();
        auto publish = [&](const QString &name, const QString &body) { frame(json({"publish", epoch, name, body})); };
        publish("session", R"({"signedIn":true,"key":"one","serverName":"测试"})");
        publish("prefs", R"({"motion":"off"})");
        publish("view", R"({"name":"home"})");
        QTRY_VERIFY(root->property("presenting").toBool());
        QVERIFY(findItem(root, "foot-library"));
        QVERIFY(!findItem(root, "bar-full"));
        root->setSize(QSizeF(1080, 2280));
        root->setProperty("logicalWidth", 360.0);
        QTRY_VERIFY(findItem(root, "foot-library"));
        QCOMPARE(root->property("pageZoom").toDouble(), 3.0);
        root->setProperty("logicalWidth", 0.0);
        root->setSize(QSizeF(360, 760));
        bool requested = false;
        for (int i = 0; i < out.size(); ++i) {
            const auto cmd = event(i);
            if (cmd.first() == "requested" && cmd.at(3) == "home.start") {
                requested = true;
                frame(json({"answer", epoch, cmd.at(2), true, "{}"}));
            }
        }
        QVERIFY(requested);
        publish("home.status", R"({"state":"ready"})");
        publish("home.folders", R"({"items":[{"id":"f1","visible":true,"name":"动作"},{"id":"f2","visible":true,"name":"番剧"}]})");
        // No frame is drawn here. Lay out the library delegates explicitly.
        auto *folders = findItem(root, "folders");
        QVERIFY(folders);
        auto *list = folders->property("list").value<QQuickItem *>();
        QVERIFY(list);
        list->ensurePolished();
        QVERIFY(findItem(root, "folder-f2"));
        auto *folder = findItem(root, "folder-f2");
        auto *finger = QTest::createTouchDevice(QInputDevice::DeviceType::TouchScreen);
        const auto touchFolder = [&] {
            const QPoint at = folder->mapToScene(folder->boundingRect().center()).toPoint();
            QTest::touchEvent(&view, finger).press(0, at, &view);
            QTest::qWait(95);
            QTest::touchEvent(&view, finger).release(0, at, &view);
        };
        const int before = out.size();
        auto requests = [&] {
            QStringList calls;
            for (int i = before; i < out.size(); ++i) {
                const auto cmd = event(i);
                if (cmd.first() == "requested") calls << cmd.at(3).toString();
            }
            return calls;
        };
        touchFolder();
        QTRY_COMPARE_WITH_TIMEOUT(requests(), QStringList{"home.folder"}, 1200);
        QTRY_VERIFY(folder->property("marked").toBool());
        touchFolder();
        QTRY_COMPARE_WITH_TIMEOUT(requests(), QStringList({"home.folder", "home.library"}), 1200);
        // A long touch only opens the action menu. Changing the banner
        // must require a separate tap, even on a different folder.
        auto *other = findItem(root, "folder-f1");
        QVERIFY(other);
        const QPoint hold = other->mapToScene(other->boundingRect().center()).toPoint();
        QSignalSpy longPress(other, SIGNAL(pressAndHold()));
        QTest::touchEvent(&view, finger).press(0, hold, &view);
        QTRY_COMPARE_WITH_TIMEOUT(longPress.size(), 1, 1500);
        auto polish = [&](auto &&self, QQuickItem *item) -> void {
            item->ensurePolished();
            for (auto *child : item->childItems()) self(self, child);
        };
        polish(polish, root);
        QTest::touchEvent(&view, finger).release(0, hold, &view);
        QCOMPARE(requests(), QStringList({"home.folder", "home.library"}));
        auto *edit = findItem(root, "menu-folder-banner");
        QVERIFY(edit);
        QVERIFY(edit->height() >= 44);
        const QPoint pick = edit->mapToScene(edit->boundingRect().center()).toPoint();
        QTest::touchEvent(&view, finger).press(0, pick, &view);
        QTest::touchEvent(&view, finger).release(0, pick, &view);
        QTRY_COMPARE_WITH_TIMEOUT(requests(), QStringList({"home.folder", "home.library", "ui"}), 1200);
        const auto args = QJsonDocument::fromJson(event(out.size() - 1).at(4).toString().toUtf8()).object();
        QCOMPARE(args.value("open").toString(), "homeBanner");
        QCOMPARE(args.value("id").toString(), "f1");
        const auto bar = json({"publish", epoch, "bar", R"({"folders":[{"id":"f1","name":"动作"},{"id":"f2","name":"番剧"}]})"});
        frame("#" + bar.left(8));
        frame("+" + bar.mid(8, 12));
        frame("=" + bar.mid(20));
        QVERIFY(QMetaObject::invokeMethod(findItem(root, "foot-library"), "click"));
        QTRY_VERIFY(findItem(root, "menu-f1"));
        control("back");
        QCOMPARE(back.size(), 0);
        control("back");
        QCOMPARE(back.size(), 1);
        control("pause");
        QVERIFY(!root->property("presenting").toBool());
        publish("overlay", R"({"open":true,"input":true,"why":"settings"})");
        control("resume");
        QVERIFY(!root->property("presenting").toBool());
        root->setProperty("webAbove", true);
        QVERIFY(root->property("drawing").toBool());
        QVERIFY(!drawing.isEmpty());
        QVERIFY(findItem(root, "foot-library"));
        QVERIFY(!findItem(root, "foot-library")->isEnabled());
        publish("overlay", R"({"open":false})");
        QVERIFY(root->property("presenting").toBool());
        // The browser keeps navigation local. A photo album can contain
        // videos and folders, so the server's MediaType isn't a leaf test.
        int startOfResponses = out.size();
        const auto respond = [&](const QString &method, const QString &result) {
            const auto requested = [&]() {
                for (int i = startOfResponses; i < out.size(); ++i) {
                    const auto packet = event(i);
                    if (packet.size() > 3 && packet.first() == "requested" && packet.at(3) == method) return i;
                }
                return -1;
            };
            QTRY_VERIFY_WITH_TIMEOUT(requested() >= 0, 1500);
            startOfResponses = requested() + 1;
            const auto request = event(startOfResponses - 1);
            frame(json({"answer", epoch, request.at(2), true, result}));
        };
        publish("home.browse", R"({"id":"course","title":"视频课","kind":"folder"})");
        QTRY_VERIFY(findItem(root, "library-browser"));
        respond("wall.browse", R"({"rows":[{"id":"a","kind":"folder","title":"力学","type":"PhotoAlbum"},{"id":"b","kind":"video","title":"复盘"}],"total":2,"next":-1})");
        polish(polish, root);
        auto *browser = findItem(root, "library-browser");
        QCOMPARE(browser->property("selected").toString(), "a");
        auto *field = qobject_cast<PosterField *>(findItem(browser, "posters"));
        QVERIFY(field);
        QCOMPARE(field->count(), 2);
        QVERIFY(findItem(browser, "wall-search"));
        QVERIFY(findItem(browser, "wall-look"));
        QVERIFY(findItem(browser, "wall-sort"));
        QVERIFY(!findItem(browser, "wall-schedule"));
        QVERIFY(QMetaObject::invokeMethod(field, "opened", Q_ARG(int, 0)));
        respond("wall.browse", R"({"rows":[{"id":"pic","kind":"photo","title":"板书"}],"total":1,"next":-1})");
        polish(polish, root);
        QCOMPARE(field->count(), 1);
        QCOMPARE(field->keyAt(0), "pic");
        QVERIFY(QMetaObject::invokeMethod(field, "opened", Q_ARG(int, 0)));
        QVERIFY(findItem(root, "directory-preview"));
        control("back");
        QVERIFY(!findItem(root, "directory-preview"));
        control("back");
        polish(polish, root);
        QCOMPARE(field->count(), 2);
        QCOMPARE(field->keyAt(1), "b");
        QCOMPARE(field->focusIndex(), 0);
        control("back");
        QCOMPARE(back.size(), 1);
        QVERIFY(findItem(root, "folders"));
        QVERIFY(root->property("presenting").toBool());
        // The original home route has no libraryId. It must compare equal to
        // the empty parentId normalized by follow() on the way back.
        publish("view", R"({"name":"home","params":{},"viewId":1})");
        publish("home.browse", R"({"id":"tigerest-favorites","title":"我的收藏","kind":"favorites"})");
        respond("wall.browse", R"({"rows":[{"id":"show","type":"Series","kind":"folder","title":"作品"}],"total":1,"next":-1})");
        publish("view", R"({"name":"item","itemId":"show","itemType":"Series","phase":"before"})");
        publish("view", R"({"name":"item","itemId":"show","itemType":"Series","phase":"shown"})");
        control("back");
        respond("back", R"({"handled":true})");
        QCOMPARE(back.size(), 1);
        publish("view", R"({"name":"home","params":{},"viewId":1,"isBack":true,"phase":"before"})");
        publish("view", R"({"name":"home","params":{},"viewId":1,"isBack":true,"phase":"shown"})");
        QTRY_VERIFY(findItem(root, "library-browser") && findItem(root, "library-browser")->property("selected").toString() == "show");
        control("back");
        QTRY_VERIFY(findItem(root, "folders"));
        publish("home.browse", R"({"id":"other","title":"复盘","kind":"folder"})");
        respond("wall.browse", R"({"rows":[],"total":0,"next":-1})");
        publish("view", R"({"name":"schedule","phase":"shown","libraryId":"anime","viewId":2})");
        QTRY_VERIFY(!findItem(root, "library-browser"));
        QTRY_VERIFY(findItem(root, "wall-back"));
        publish("view", R"({"name":"item","itemId":"video","itemType":"Video"})");
        respond("wall.browse", R"({"item":{"id":"video","kind":"video","title":"复盘"}})");
        QTRY_VERIFY(findItem(root, "directory-preview"));
        QVERIFY(root->property("presenting").toBool());
        publish("view", R"({"name":"favorites"})");
        respond("wall.browse", R"({"rows":[],"total":0,"next":-1})");
        QVERIFY(root->property("presenting").toBool());
        publish("view", R"({"name":"home"})");
        // No window is exposed in this test. Resize the root as the platform
        // does when iPad multitasking or a screen rotation changes the pane.
        root->setSize(QSizeF(1024, 740));
        QTRY_VERIFY(findItem(root, "bar-library"));
        QVERIFY(!findItem(root, "foot-library"));
        publish("view", R"({"name":"wall","libraryId":"series"})");
        QTRY_VERIFY(findItem(root, "wall-back"));
        publish("wall.open", R"({"lib":"series","name":"动画","type":"tvshows"})");
        publish("wall.works", R"({"lib":"series","rev":1,"scheduleName":"新番时间表","cards":[["anim","海边小镇"],["new","下一站"]]})");
        publish("wall.view", R"({"lib":"series","rev":1,"seq":1,"order":[0,1],"reason":"open","controls":{}})");
        QTRY_VERIFY(findItem(root, "posters") && findItem(root, "posters")->property("count").toInt() == 2);
        // The route can arrive frames before the new order. Cached cards
        // must not flash at their final positions before being dealt again.
        auto *cached = qobject_cast<PosterField *>(findItem(root, "posters"));
        QVERIFY(cached);
        // On iOS the canvas is already in safe-area points, even at 2x / 3x.
        // Rotate, resize the iPad split and dock the keyboard on the same page.
        root->setProperty("webAbove", true);
        cached->setFocusIndex(1);
        publish("wall.open", R"({"lib":"series","name":"动画与长篇电视剧 · 自建媒体库","type":"tvshows"})");
        publish("bar", R"({"watch":{"shown":true},"messages":{"shown":true},"update":{"shown":true}})");
        for (const auto size : {QSize(393, 759), QSize(734, 369), QSize(812, 375), QSize(1024, 1322),
                                QSize(1366, 970), QSize(1080, 760), QSize(1366, 970), QSize(834, 1110),
                                QSize(507, 970), QSize(320, 700), QSize(393, 432), QSize(1024, 740)}) {
            root->setSize(size);
            if (size.width() == 1080)
                publish("bar", R"({"nowPlaying":{"title":"音乐"},"watch":{"shown":true},"messages":{"shown":true},"update":{"shown":true}})");
            QCoreApplication::processEvents();
            // This view is never exposed. Polish the nested rows manually so
            // late music and account buttons contribute their real widths.
            for (const auto *name : {"bar-music", "wall-tools", "wall-ordering"})
                if (auto *item = findItem(root, name)) item->ensurePolished();
            QCOMPARE(root->property("pageZoom").toDouble(), 1.);
            QCOMPARE(cached->focusIndex(), 1);
            QCOMPARE(cached->keyAt(1), "new");
            QVERIFY(cached->isVisible());
            QVERIFY(cached->columns() >= 2);
            QVERIFY(cached->posterRect(1).right() <= cached->width());
            const auto description = QString("%1x%2").arg(size.width()).arg(size.height());
            QList<QRectF> buttons;
            for (const auto *name : {"wall-back", "wall-name", "wall-tools", "wall-search", "wall-ordering"}) {
                auto *item = findItem(root, name);
                QVERIFY2(item, name);
                const QRectF rect = item->mapRectToItem(root, item->boundingRect());
                QVERIFY2(!rect.isEmpty() && root->boundingRect().contains(rect), qPrintable(description + " " + name));
                for (const auto &other : buttons)
                    QVERIFY2(!rect.intersects(other), qPrintable(description + " overlap " + name));
                buttons.append(rect);
            }
            if (size.width() == 320) {
                // At least two Chinese characters, ellipsis and library chevron.
                QVERIFY(findItem(root, "wall-name")->width() >= 80);
                QVERIFY(findItem(root, "bar-pause"));
                QVERIFY(!findItem(root, "bar-song"));
            }
            if (size.height() < 400) {
                // Leave room for the first poster in a short landscape window.
                QVERIFY2(cached->posterRect(0).bottom() <= size.height(), qPrintable(description));
                QVERIFY(findItem(root, "wall-filters"));
                auto *sort = findItem(root, "wall-sort");
                QVERIFY(sort);
                QCOMPARE(sort->property("glyph").toString(), "sort");
            }
        }
        // A new version is marked on the account where its own button has no room.
        QVERIFY(!findItem(root, "bar-account-dot"));
        publish("bar", R"({"messages":{"shown":true},"update":{"shown":true,"actionable":true,"label":"客户端有新版本"}})");
        QVERIFY(findItem(root, "bar-update") && !findItem(root, "bar-account-dot"));
        root->setSize(QSizeF(393, 759));
        QTRY_VERIFY(findItem(root, "bar-account-dot"));
        QVERIFY(!findItem(root, "bar-update"));
        QVERIFY(findItem(root, "bar-account")->property("tip").toString().contains("客户端有新版本"));
        root->setSize(QSizeF(1024, 740));
        QTRY_VERIFY(!findItem(root, "bar-account-dot"));
        control("pause");
        QVERIFY(!root->property("drawing").toBool());
        control("resume");
        QTRY_VERIFY(root->property("presenting").toBool());
        QCOMPARE(cached->focusIndex(), 1);
        const auto revisit = [&] {
            publish("view", R"({"name":"home","phase":"shown","isBack":true})");
            QTRY_VERIFY(!cached->isVisible());
            publish("view", R"({"name":"wall","libraryId":"series","phase":"before"})");
            publish("view", R"({"name":"wall","libraryId":"series","phase":"shown"})");
        };
        revisit();
        QTest::qWait(95);
        QVERIFY(!cached->isVisible());
        publish("wall.open", R"({"lib":"series","name":"动画","type":"tvshows","images":{"template":"sample:{id}"}})");
        publish("wall.status", R"({"lib":"series","state":"cards"})");
        QVERIFY(!cached->isVisible());
        publish("wall.works", R"({"lib":"series","rev":2,"cards":[["fresh","另一部"]]})");
        publish("wall.view", R"({"lib":"series","rev":2,"seq":3,"order":[0],"reason":"open","controls":{}})");
        QTRY_VERIFY(cached->isVisible() && cached->keyAt(0) == "fresh");
        // A server can reuse the same view without sending the order again.
        revisit();
        publish("wall.resume", R"({"lib":"elsewhere"})");
        QVERIFY(!cached->isVisible());
        publish("wall.resume", R"({"lib":"series"})");
        QTRY_VERIFY(cached->isVisible());
        publish("view", R"({"name":"item","itemType":"Movie","itemId":"fresh"})");
        QTRY_VERIFY(!cached->isVisible());
        publish("view", R"({"name":"wall","libraryId":"series","isBack":true,"phase":"before"})");
        QTRY_VERIFY(cached->isVisible());
        QCOMPARE(cached->keyAt(0), "fresh");
        publish("view", R"({"name":"schedule","libraryId":"series"})");
        publish("view", R"({"name":"item","itemType":"Episode","itemId":"episode"})");
        QVERIFY(root->property("presenting").toBool());
        publish("view", R"({"name":"search"})");
        QVERIFY(!root->property("presenting").toBool());
        publish("view", R"({"name":"home"})");
        QVERIFY(root->property("presenting").toBool());
        publish("session", R"({"signedIn":false})");
        QVERIFY(!root->property("presenting").toBool());
        // A queued packet from a replaced document must not reinstall its home.
        root->setProperty("envelope", R"({"seq":1,"control":"reset"})");
        publish("session", R"({"signedIn":true,"key":"one"})");
        publish("view", R"({"name":"home"})");
        QVERIFY(!root->property("presenting").toBool());
        attach("https://fixture.invalid");
        publish("view", R"({"name":"home"})");
        QVERIFY(!root->property("presenting").toBool());
        QVERIFY2(warnings.isEmpty(), qPrintable(warnings.join('\n')));
    }

    // Android's keyboards keep letters under a line until the word is finished. They narrow the wall at once there; what is
    // not a word yet does not empty it.
    void unfinishedWords()
    {
        Page page(library);
        QVERIFY2(page.item, qPrintable(page.error));
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend|水果");
        auto *search = page.find("wall-search");
        QVERIFY(search);
        auto *input = inputOf(search);
        QVERIFY(input);
        const auto type = [&](const QString &open, const QString &done = {}) { page.compose(input, open, done); };

        // Everywhere else a word that is not finished says nothing.
        page.ask("forget");
        search->setProperty("composes", false);
        input->forceActiveFocus();
        type("fr");
        QTest::qWait(450);
        QCOMPARE(page.ask("said").toString(), "");
        type("", "fr");
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend");
        QMetaObject::invokeMethod(search, "clear");
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend|水果");

        search->setProperty("composes", true);
        page.ask("forget");
        type("f"); type("fr");
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend");
        QCOMPARE(page.ask("said").toString(), "fr");
        QCOMPARE(input->property("text").toString(), "");
        // The keyboard finishes it: nothing new to ask.
        type("", "fr");
        QTest::qWait(450);
        QCOMPARE(page.ask("said").toString(), "fr");
        QCOMPARE(search->property("text").toString(), "fr");
        // It takes the word up again, as when the cursor is put into it.
        QInputMethodEvent again("fr", {});
        again.setCommitString("", -2, 2);
        QCoreApplication::sendEvent(input, &again);
        QCOMPARE(input->property("text").toString(), "");
        QTest::qWait(450);
        QCOMPARE(page.ask("said").toString(), "fr");
        type("frid");
        QTRY_COMPARE(page.ask("names").toString(), "Friday");
        // These find nothing: the ones before stay, the letters too, and so does what begins with them.
        page.ask("forget");
        type("fridx");
        QTRY_COMPARE(page.ask("said").toString(), "fridx|frid");
        type("fridxy");
        QTest::qWait(450);
        QCOMPARE(page.ask("said").toString(), "fridx|frid");
        QCOMPARE(page.ask("names").toString(), "Friday");
        QCOMPARE(input->property("preeditText").toString(), "fridxy");
        // Finished it counts whatever it finds.
        type("", "fridxy");
        QTRY_COMPARE(page.ask("names").toString(), "");
        // Left for one of the works on show, before it is finished, it does not take them away.
        QMetaObject::invokeMethod(search, "clear");
        type("frid");
        QTRY_COMPARE(page.ask("names").toString(), "Friday");
        page.ask("forget");
        type("fridx");
        QTRY_COMPARE(page.ask("said").toString(), "fridx|frid");
        QMetaObject::invokeMethod(page.item.get(), "toWall");
        QVERIFY(!input->hasActiveFocus());
        type("", "fridx");
        QTest::qWait(450);
        QCOMPARE(page.ask("said").toString(), "fridx|frid");
        QCOMPARE(page.ask("names").toString(), "Friday");
        QCOMPARE(search->property("text").toString(), "frid");
        input->forceActiveFocus();

        // A Chinese word: its letters find nothing, then it is there.
        QMetaObject::invokeMethod(search, "clear");
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend|水果");
        page.ask("forget");
        type("s"); type("shui"); type("shui guo");
        QTest::qWait(900);
        QCOMPARE(page.ask("names").toString(), "Friday|Friend|水果");
        QVERIFY(!page.ask("said").toString().contains("guo"));
        type("", "水果");
        QTRY_COMPARE(page.ask("names").toString(), "水果");
        QCOMPARE(search->property("text").toString(), "水果");
    }

    // A library with an index of its own answers with a new order.
    void unfinishedWordsIndexed()
    {
        Page page(R"(
            WallPage {
                id: page
                current: true
                view: ({name: "wall", libraryId: "x"})
                property var asked: []
                function said() { return asked.join("|") }
                QtObject { id: server; property var bar: ({}); property var session: ({}); function call(method, args, done) { if (method === "wall.text") page.asked = page.asked.concat([args.value + args.seq]); if (done) done(true, {}); return "" } }
                Component.onCompleted: { Theme.width = Qt.binding(() => page.width); Theme.prefs = {motion: "off"}; Ui.host = server }
            })");
        QVERIFY2(page.item, qPrintable(page.error));
        NativeKit::consume("wall.works", R"({"lib":"x","rev":1,"cards":[["one","一部"]]})");
        int seq = 0;
        const auto view = [&](const char *order, const char *text, int answers) {
            NativeKit::consume("wall.view", QString(R"({"lib":"x","rev":1,"seq":%1,"order":%2,"reason":"text","empty":"%3","textSeq":%4,"controls":{"text":"%5"}})")
                .arg(++seq).arg(order, *text && !qstrcmp(order, "[]") ? "没有" : "").arg(answers).arg(text).toUtf8());
        };
        view("[0]", "", 0);
        QTRY_VERIFY(page.item->property("shown").toBool());
        auto *search = page.find("wall-search"), *input = inputOf(search);
        search->setProperty("composes", true);
        input->forceActiveFocus();
        page.compose(input, "a");
        QTRY_COMPARE(page.ask("said").toString(), "a1");
        view("[0]", "a", 1);
        page.compose(input, "ab");
        QTRY_COMPARE(page.ask("said").toString(), "a1|ab2");
        view("[]", "ab", 2);
        QTRY_COMPARE(page.ask("said").toString(), "a1|ab2|a3");
        view("[0]", "a", 3);
        QTest::qWait(60);
        QCOMPARE(page.ask("said").toString(), "a1|ab2|a3");
        QCOMPARE(input->property("preeditText").toString(), "ab");
        QCOMPARE(input->property("text").toString(), "");
        page.compose(input, "", "ab");
        QTRY_COMPARE(page.ask("said").toString(), "a1|ab2|a3|ab4");
        view("[]", "ab", 4);
        QTest::qWait(60);
        QCOMPARE(page.ask("said").toString(), "a1|ab2|a3|ab4");
        QCOMPARE(search->property("text").toString(), "ab");
    }

    // A host that knows of unfinished words keeps the wall itself: nothing is asked for again, and no empty wall comes between.
    void unfinishedWordsKept()
    {
        Page page(R"(
            WallPage {
                id: page
                current: true
                view: ({name: "wall", libraryId: "kept"})
                property var asked: []
                function said() { return asked.join("|") }
                QtObject { id: server; property var bar: ({}); property var session: ({}); function call(method, args, done) { if (method === "wall.text") page.asked = page.asked.concat([args.value + args.seq + (args.open ? "?" : "")]); if (done) done(true, args.open && args.value === "ab" ? {barren: true, text: "a"} : {}); return "" } }
                Component.onCompleted: { Theme.width = Qt.binding(() => page.width); Theme.prefs = {motion: "off"}; Ui.host = server }
            })");
        QVERIFY2(page.item, qPrintable(page.error));
        NativeKit::consume("wall.works", R"({"lib":"kept","rev":1,"cards":[["one","一部"]]})");
        NativeKit::consume("wall.view", R"({"lib":"kept","rev":1,"seq":1,"order":[0],"reason":"open","empty":"","textSeq":0,"controls":{"text":""}})");
        QTRY_VERIFY(page.item->property("shown").toBool());
        auto *search = page.find("wall-search"), *input = inputOf(search);
        search->setProperty("composes", true);
        input->forceActiveFocus();
        page.compose(input, "a");
        QTRY_COMPARE(page.ask("said").toString(), "a1?");
        NativeKit::consume("wall.view", R"({"lib":"kept","rev":1,"seq":2,"order":[0],"reason":"text","empty":"","textSeq":1,"controls":{"text":"a"}})");
        page.compose(input, "ab");
        QTRY_COMPARE(page.ask("said").toString(), "a1?|ab2?");
        page.compose(input, "abc");                                   // begins with what found nothing
        QTest::qWait(60);
        QCOMPARE(page.ask("said").toString(), "a1?|ab2?");
        QCOMPARE(search->property("word").toString(), "a");
        QCOMPARE(input->property("preeditText").toString(), "abc");
        page.compose(input, "", "abc");
        QTRY_COMPARE(page.ask("said").toString(), "a1?|ab2?|abc3");
    }

    // Letters may be a word by the time it is known that they find nothing: then they are asked for as one.
    void finishedBeforeTheAnswer_data()
    {
        QTest::addColumn<QString>("way");
        QTest::addColumn<QString>("asked");
        QTest::addColumn<QString>("text");
        QTest::newRow("a space") << "stays" << "a1?|ab2?|ab3" << "ab";
        QTest::newRow("the key that searches") << "sent" << "a1?|ab2?|ab3" << "ab";
        QTest::newRow("a work was tapped") << "left" << "a1?|ab2?" << "a";
        QTest::newRow("not at all") << "open" << "a1?|ab2?" << "";
    }
    void finishedBeforeTheAnswer()
    {
        QFETCH(QString, way);
        Page page(R"(
            WallPage {
                id: page
                current: true
                view: ({name: "wall", libraryId: "race"})
                property var asked: []
                property var late: null
                function said() { return asked.join("|") }
                function answer() { late(true, {barren: true, text: "a"}) }
                QtObject { id: server; property var bar: ({}); property var session: ({}); function call(method, args, done) { if (method === "wall.text") { page.asked = page.asked.concat([args.value + args.seq + (args.open ? "?" : "")]); if (args.open && args.value === "ab") { page.late = done; return "" } } if (done) done(true, {}); return "" } }
                Component.onCompleted: { Theme.width = Qt.binding(() => page.width); Theme.prefs = {motion: "off"}; Ui.host = server }
            })");
        QVERIFY2(page.item, qPrintable(page.error));
        NativeKit::consume("wall.works", R"({"lib":"race","rev":1,"cards":[["one","一部"]]})");
        NativeKit::consume("wall.view", R"({"lib":"race","rev":1,"seq":1,"order":[0],"reason":"open","empty":"","textSeq":0,"controls":{"text":""}})");
        QTRY_VERIFY(page.item->property("shown").toBool());
        auto *search = page.find("wall-search"), *input = inputOf(search);
        search->setProperty("composes", true);
        input->forceActiveFocus();
        page.compose(input, "a");
        QTRY_COMPARE(page.ask("said").toString(), "a1?");
        page.compose(input, "ab");
        QTRY_COMPARE(page.ask("said").toString(), "a1?|ab2?");
        if (way != "open") page.compose(input, "", "ab");
        if (way == "sent") QMetaObject::invokeMethod(input, "accepted");
        if (way == "sent" || way == "left") input->setFocus(false);
        QTest::qWait(30);
        QCOMPARE(page.ask("said").toString(), "a1?|ab2?");
        page.ask("answer");
        QTest::qWait(60);
        QTEST(page.ask("said").toString(), "asked");
        QTEST(input->property("text").toString(), "text");
        if (way == "open") QCOMPARE(input->property("preeditText").toString(), "ab");
    }

    // The search inside the filters: the same, for options with names in both scripts.
    void unfinishedOption()
    {
        Page page(R"(
            WallPage {
                id: page
                current: true
                view: ({name: "wall", libraryId: "x"})
                QtObject { id: server; property var bar: ({}); property var session: ({}); function call(method, args, done) { if (method === "wall.editorOpen") Ui.hear("wall.editor", {lib: "x", open: true, key: "studio", title: "筛选", draft: {}, counts: {}, apply: "查看"}); if (done) done(true, {}); return "" } }
                Component.onCompleted: { Theme.width = Qt.binding(() => page.width); Theme.prefs = {motion: "off"}; Ui.host = server }
            })");
        QVERIFY2(page.item, qPrintable(page.error));
        QByteArray options = R"(["1","Bones"],["2","Bandai"],["3","京都"])";
        for (int i = 0; i < 12; ++i) options += QString(R"(,["z%1","Z%1"])").arg(i).toUtf8();
        NativeKit::consume("wall.works", R"({"lib":"x","rev":1,"cards":[["one","一部"]],"facets":[["studio","制作公司",2,"",1,8,0,[)" + options + "]]]}");
        NativeKit::consume("wall.view", R"({"lib":"x","rev":1,"seq":1,"order":[0],"reason":"open","controls":{}})");
        QTRY_VERIFY(page.item->property("shown").toBool());
        QVERIFY(QMetaObject::invokeMethod(page.item.get(), "edit", Q_ARG(QVariant, "studio"), Q_ARG(QVariant, QVariant::fromValue(page.find("wall-filters")))));
        QTRY_VERIFY(page.find("editor-search"));
        auto *field = page.find("editor-search");
        auto *input = inputOf(field), *editor = page.find("wall-editor")->property("item").value<QQuickItem *>();
        const auto found = [&] { return editor->property("listed").toString(); };
        const QString everything = found();
        QCOMPARE(everything.count("studio/"), 15);
        field->setProperty("composes", true);
        input->forceActiveFocus();
        page.compose(input, "b");
        QTRY_COMPARE(found(), "studio/0,studio/1");
        page.compose(input, "bo");
        QTRY_COMPARE(found(), "studio/0");
        page.compose(input, "box");
        QTest::qWait(60);
        QCOMPARE(found(), "studio/0");
        page.compose(input, "", "box");
        QTRY_COMPARE(found(), "");
        QMetaObject::invokeMethod(field, "clear");
        QTRY_COMPARE(found(), everything);
        page.compose(input, "jing du");
        QTest::qWait(60);
        QCOMPARE(found(), everything);
        page.compose(input, "", "京");
        QTRY_COMPARE(found(), "studio/2");
    }

    // A finger covers more than is drawn: beside a small button it still counts, and never for two of them.
    void reach_data()
    {
        QTest::addColumn<QSize>("size");
        QTest::newRow("phone") << QSize(360, 760);
        QTest::newRow("sideways") << QSize(800, 360);
        QTest::newRow("tablet") << QSize(1024, 740);
    }

    void reach()
    {
        QFETCH(QSize, size);
        Page page(library, size);
        QVERIFY2(page.item, qPrintable(page.error));
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend|水果");
        page.item->setProperty("choices", QVariantMap{{"filter", "photo"}, {"state", "unplayed"}});
        page.item->setProperty("term", "fri");
        QMetaObject::invokeMethod(page.item.get(), "refresh", Q_ARG(QVariant, "facet"));
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend");
        QTRY_VERIFY(page.find("chip-facet-filter-photo") || page.find("wall-chips"));
        QTest::qWait(60);
        page.polish();

        QList<std::pair<QString, QRectF>> all;
        auto *top = page.find("wall-back");
        while (top && !top->property("presetsY").isValid()) top = top->parentItem();
        QVERIFY(top);
        targets(top, page.item.get(), all);
        QVERIFY(all.size() > 8);
        for (int i = 0; i < all.size(); ++i)
            for (int j = 0; j < i; ++j)
                QVERIFY2(all[i].second.intersected(all[j].second).isEmpty(), qPrintable(all[i].first + " and " + all[j].first));

        // The line of what is chosen scrolls, and what is outside of it gets no touch: it is high enough for this one.
        const auto chosen = std::find_if(all.cbegin(), all.cend(), [](const auto &one) { return one.first.startsWith("chip-"); });
        QVERIFY(chosen != all.cend());
        QSignalSpy dropped(page.find(chosen->first), SIGNAL(clicked()));
        page.tap({chosen->second.center().x(), chosen->second.bottom() - 2});
        QCOMPARE(dropped.size(), 1);

        // A tablet has the filters beside the wall instead.
        if (auto *filters = page.find("wall-filters")) {
            const QRectF drawn = filters->mapRectToItem(page.item.get(), filters->boundingRect());
            QSignalSpy pressed(filters, SIGNAL(clicked()));
            for (const qreal beside : {-drawn.height() / 2 - 3, drawn.height() / 2 + 6}) {
                const int before = pressed.size();
                page.tap(drawn.center() + QPointF(0, beside));
                QCOMPARE(pressed.size(), before + 1);
                QTRY_VERIFY(page.find("editor-close"));
                QVERIFY(page.ask("handleBack").toBool());
                QTRY_VERIFY(!page.find("editor-close"));
            }
            // While all of the top is out of sight the works begin at the upper edge.
            page.item->setProperty("tucked", top->property("full"));
            const int before = pressed.size();
            page.tap({drawn.center().x(), 3});
            QCOMPARE(pressed.size(), before);
            page.item->setProperty("tucked", 0);
        } else QVERIFY(size.width() > 960);
        auto *all_ = page.find("preset-all"), *video = page.find("preset-video");
        QVERIFY(all_ && video);
        QSignalSpy first(all_, SIGNAL(clicked())), second(video, SIGNAL(clicked()));
        const QRectF left = all_->mapRectToItem(page.item.get(), all_->boundingRect()), right = video->mapRectToItem(page.item.get(), video->boundingRect());
        page.tap(QPointF(left.right() + 2, left.center().y()));
        QCOMPARE(first.size(), 1);
        QCOMPARE(second.size(), 0);
        page.tap(QPointF(right.left() - 2, right.top() - 3));
        QCOMPARE(first.size(), 1);
        QCOMPARE(second.size(), 1);
    }

    // Two fingers bring a photo nearer, the one that stays moves it, and Back leaves it at once.
    void pinchPhoto()
    {
        Page page(library);
        QVERIFY2(page.item, qPrintable(page.error));
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend|水果");
        QVERIFY(QMetaObject::invokeMethod(page.item.get(), "visit", Q_ARG(QVariant, "Friday"), Q_ARG(QVariant, QVariant())));
        auto *deck = page.find("photo-deck");
        QVERIFY(deck);
        const auto fingers = [&](QPoint one, QPoint two) { QTest::touchEvent(&page.window, page.finger).move(0, one, &page.window).move(1, two, &page.window); page.control.polishItems(); };
        // Moves come with the next frame, of which there is none here.
        const auto move = [&](QPoint to) { QTest::touchEvent(&page.window, page.finger).move(0, to, &page.window); page.control.polishItems(); };
        QTest::touchEvent(&page.window, page.finger).press(0, QPoint(150, 380), &page.window);
        QTest::touchEvent(&page.window, page.finger).move(0, QPoint(150, 380), &page.window).press(1, QPoint(210, 380), &page.window);
        for (int by = 10; by <= 90; by += 10) fingers({150 - by, 380}, {210 + by, 380});
        const qreal near = deck->property("near").toReal();
        QVERIFY2(near > 2 && near <= 5, qPrintable(QString::number(near)));
        QTest::touchEvent(&page.window, page.finger).move(0, QPoint(60, 380), &page.window).release(1, QPoint(300, 380), &page.window);
        const qreal before = deck->property("offX").toReal();
        for (int by = 10; by <= 60; by += 10) move({60 - by, 380});
        QVERIFY(deck->property("offX").toReal() < before - 20);
        QTest::touchEvent(&page.window, page.finger).release(0, QPoint(0, 380), &page.window);
        QCOMPARE(deck->property("near").toReal(), near);
        QCOMPARE(deck->property("at").toInt(), 0);
        // An arrow key goes on, and the next photo is not enlarged.
        QVERIFY(QMetaObject::invokeMethod(page.item.get(), "hostAction", Q_ARG(QVariant, "right")));
        QCOMPARE(deck->property("at").toInt(), 1);
        QCOMPARE(deck->property("near").toReal(), 1.);
        // A stroke to the left with one finger.
        QTest::touchEvent(&page.window, page.finger).press(0, QPoint(300, 380), &page.window);
        for (int x = 280; x >= 60; x -= 20) move({x, 380});
        QTest::touchEvent(&page.window, page.finger).release(0, QPoint(60, 380), &page.window);
        QCOMPARE(deck->property("at").toInt(), 2);
        QVERIFY(page.ask("handleBack").toBool());
        QVERIFY(!findItem(page.item.get(), "directory-preview"));
        QCOMPARE(page.item->property("selected").toString(), "水果");
    }

    // A photo that takes its time does not look like the one that was in its place before.
    void slowPhoto()
    {
        QTcpServer silent;                                      // is there and never answers
        QVERIFY(silent.listen(QHostAddress::LocalHost));
        Page page(library);
        QVERIFY2(page.item, qPrintable(page.error));
        QTRY_COMPARE(page.ask("names").toString(), "Friday|Friend|水果");
        page.item->setProperty("titles", QVariantList{"1", "2", "3", "4"});
        page.item->setProperty("pictures", QVariantMap{{"4", QString("http://127.0.0.1:%1/").arg(silent.serverPort())},
            {"1", "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg=="}});
        QMetaObject::invokeMethod(page.item.get(), "refresh", Q_ARG(QVariant, "open"));
        QTRY_COMPARE(page.ask("names").toString(), "1|2|3|4");
        QVERIFY(QMetaObject::invokeMethod(page.item.get(), "visit", Q_ARG(QVariant, "1"), Q_ARG(QVariant, QVariant())));
        auto *pane = page.find("directory-picture");
        QVERIFY(pane);
        QTRY_VERIFY(pane->property("ready").toBool());
        for (int by = 0; by < 2; ++by) QVERIFY(QMetaObject::invokeMethod(page.item.get(), "hostAction", Q_ARG(QVariant, "right")));
        QCOMPARE(pane->property("place").toInt(), 3);
        QTRY_VERIFY(!pane->property("ready").toBool());
    }

    // Qt goes on calling hovered what the last finger was lifted from: a button would stay lit as if it had been chosen, and a
    // notice that comes under that place would wait for a mouse to leave it.
    void nothingIsHoveredAfterATouch()
    {
        Page page(R"(
            Item {
                id: page
                property bool under: over.hovered
                HoverHandler { id: over }
                Flickable {
                    anchors.fill: parent; contentWidth: 1200; contentHeight: height
                    Row { Repeater { model: 10; Press { required property int index; objectName: "one-" + index; width: 120; height: 60; text: index } } }
                }
            })");
        QVERIFY2(page.item, qPrintable(page.error));
        const auto lit = [&] {
            QStringList all;
            for (int i = 0; i < 10; ++i) if (auto *one = page.find(QString("one-%1").arg(i)); one && one->property("hot").toBool()) all << one->objectName();
            if (page.item->property("under").toBool()) all << "under";
            return all.join(' ');
        };
        page.tap({180, 30});
        QTRY_COMPARE(lit(), "");
        QTest::touchEvent(&page.window, page.finger).press(0, QPoint(300, 30), &page.window);
        for (int x = 290; x >= 80; x -= 15) { QTest::touchEvent(&page.window, page.finger).move(0, QPoint(x, 30), &page.window); QTest::qWait(12); page.control.polishItems(); }      // where a frame begins it looks for what is hovered
        QTest::touchEvent(&page.window, page.finger).release(0, QPoint(80, 30), &page.window);
        QTest::qWait(120);
        page.control.polishItems();
        QCOMPARE(lit(), "");
        // A mouse is told of again as soon as it moves.
        QTest::mouseMove(&page.window, QPoint(200, 30));
        QTRY_VERIFY(!lit().isEmpty());
    }

    void touchPosters()
    {
        QQuickRenderControl control;
        QQuickWindow window(&control);
        window.resize(480, 640);
        PosterField field(window.contentItem());
        field.setSize(QSizeF(480, 640));
        field.setManualClock(true);
        field.setCards(QJsonArray{QJsonArray{"first", "One"}, QJsonArray{"second", "Two"}}, PosterField::Quiet);
        auto *kit = NativeKit::instance();
        kit->watchWheel(&window);
        QSignalSpy opened(&field, &PosterField::opened);
        QSignalSpy peeked(&field, &PosterField::peeked);
        QSignalSpy menu(&field, &PosterField::menuAsked);
        auto *finger = QTest::createTouchDevice(QInputDevice::DeviceType::TouchScreen);
        const auto center = [&](int i) { return field.posterRect(i).center().toPoint(); };
        const auto tap = [&](int i) {
            QTest::touchEvent(&window, finger).press(0, center(i), &window);
            QTest::touchEvent(&window, finger).release(0, center(i), &window);
        };
        QCOMPARE(field.focusIndex(), 0);
        tap(1);
        QVERIFY(kit->touchInput());
        QCOMPARE(field.focusIndex(), 1);
        QCOMPARE(peeked.size(), 1);
        QCOMPARE(opened.size(), 0);
        tap(1);
        QCOMPARE(opened.size(), 1);
        QCOMPARE(opened.last().first().toInt(), 1);
        QCOMPARE(menu.size(), 0);

        // The same window can switch straight from a finger to a real mouse.
        QTest::mouseClick(&window, Qt::LeftButton, Qt::NoModifier, center(0));
        QVERIFY(!kit->touchInput());
        QCOMPARE(opened.size(), 2);
        QCOMPARE(opened.last().first().toInt(), 0);

        // A swipe can start and end within the same card.
        const QPoint drag = center(0) + QPoint(64, 0);
        QTest::touchEvent(&window, finger).press(0, center(0), &window);
        QTest::touchEvent(&window, finger).move(0, drag, &window);
        QTest::touchEvent(&window, finger).release(0, drag, &window);
        QCOMPARE(opened.size(), 2);
        QCOMPARE(menu.size(), 0);

        QTest::touchEvent(&window, finger).press(0, center(1), &window);
        QTRY_COMPARE(menu.size(), 1);
        QTest::touchEvent(&window, finger).release(0, center(1), &window);
        QCOMPARE(opened.size(), 2);
        QCOMPARE(field.focusIndex(), 1);
    }
};

QTEST_MAIN(TestMobilePages)
#include "TestMobilePages.moc"
