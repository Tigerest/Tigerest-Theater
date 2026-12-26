#include "MobilePages.h"
#include "NativeKit.h"
#include "PosterField.h"
#include <QQuickRenderControl>
#include <QGuiApplication>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickView>
#include <QStandardPaths>
#include <QtTest>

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
