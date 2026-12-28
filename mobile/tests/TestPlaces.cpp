#include "MobilePages.h"
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickItem>
#include <QQuickView>
#include <QStandardPaths>
#include <QtTest>
#include <memory>

namespace {
QQuickItem *findItem(QQuickItem *root, const QString &name)
{
    if (!root || !root->isVisible()) return nullptr;
    if (root->objectName() == name) return root;
    for (auto *child : root->childItems())
        if (auto *found = findItem(child, name)) return found;
    return nullptr;
}
}

// Where a thing of the stage lies for the web page, which lights it up in the tour: the web view may fill
// the window (Android) or begin below the status bar and beside the cut-out (iPhone and iPad).
class TestPlaces : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase()
    {
        QStandardPaths::setTestModeEnabled(true);
        MobilePages::install(nullptr);
    }

    void toWeb_data()
    {
        QTest::addColumn<QString>("insets");
        QTest::addColumn<QString>("origin");
        QTest::addColumn<QPointF>("web");
        QTest::addColumn<double>("text");
        QTest::newRow("plain") << "0,0,0,0" << "0,0" << QPointF(0, 0) << 1.0;
        QTest::newRow("android") << "0,47,0,34" << "0,0" << QPointF(0, 0) << 1.0;
        QTest::newRow("android, large writing") << "0,47,0,34" << "0,0" << QPointF(0, 0) << 1.25;
        QTest::newRow("iphone") << "0,47,0,34" << "0,47" << QPointF(0, 47) << 1.0;
        QTest::newRow("iphone on its side") << "59,20,59,21" << "59,20" << QPointF(59, 20) << 1.0;
        QTest::newRow("iphone, large writing") << "10,47,10,34" << "10,47" << QPointF(10, 47) << 1.25;
    }

    void toWeb()
    {
        QFETCH(QString, insets);
        QFETCH(QString, origin);
        QFETCH(QPointF, web);
        QFETCH(double, text);
        QQuickView view;
        view.setResizeMode(QQuickView::SizeRootObjectToView);
        view.resize(480, 860);
        view.setSource(QUrl("qrc:/mobile/MobileStage.qml"));
        QCOMPARE(view.status(), QQuickView::Ready);
        auto *root = view.rootObject();
        root->setProperty("webAbove", true);
        root->setProperty("textScale", text);
        root->setProperty("insets", insets);
        root->setProperty("webOrigin", origin);
        QSignalSpy out(root, SIGNAL(outbound(QString)));
        QVERIFY(out.isValid());
        auto event = [&](int i) { return QJsonDocument::fromJson(out.at(i).first().toString().toUtf8()).array(); };
        auto frame = [&](const QJsonArray &array) {
            QVERIFY(QMetaObject::invokeMethod(root, "receive", Q_ARG(QString, QString::fromUtf8(QJsonDocument(array).toJson(QJsonDocument::Compact))),
                Q_ARG(QString, "https://fixture.invalid/web/index.html")));
        };
        frame({"attach", "document", QJsonObject{{"protocol", 1}, {"kind", "emby"}, {"origin", "https://fixture.invalid"},
            {"methods", QJsonArray{"home.start", "home.folder", "home.library", "wall.browse", "play", "back", "wall.ready", "work.start", "menu", "ui", "open", "anchors"}}}});
        QCOMPARE(out.size(), 1);
        const int epoch = event(0).at(2).toObject().value("epoch").toInt();
        auto publish = [&](const QString &name, const QString &body) { frame({"publish", epoch, name, body}); };
        publish("session", R"({"signedIn":true,"key":"one","serverName":"测试"})");
        publish("prefs", R"({"motion":"off"})");
        publish("view", R"({"name":"home"})");
        QTRY_VERIFY(root->property("presenting").toBool());
        publish("home.status", R"({"state":"ready"})");
        publish("home.folders", R"({"items":[{"id":"f1","visible":true,"name":"动作"}]})");
        publish("overlay", R"({"open":true,"input":true,"why":"tour"})");

        auto *folders = findItem(root, "folders");
        QVERIFY(folders);
        // Said again until it rests; the last word counts.
        const auto told = [&] {
            for (int i = out.size() - 1; i >= 0; --i) {
                const auto cmd = event(i);
                if (cmd.first() == "requested" && cmd.at(3) == "anchors")
                    return QJsonDocument::fromJson(cmd.at(4).toString().toUtf8()).object().value("libraries").toObject();
            }
            return QJsonObject();
        };
        const auto off = [&] {
            const auto is = told();
            if (is.isEmpty()) return 1000.0;
            const QRectF at = folders->mapRectToScene(folders->boundingRect());
            return qMax(qAbs(is.value("x").toDouble() + web.x() - at.x()), qAbs(is.value("y").toDouble() + web.y() - at.y()))
                + qAbs(is.value("w").toDouble() - at.width());
        };
        QTRY_VERIFY2_WITH_TIMEOUT(off() < 1, qPrintable(QString("off by %1").arg(off())), 4000);

        // The other way: a card of the web page a work was opened from.
        QQmlComponent component(view.engine());
        component.setData(R"(
            import QtQuick
            import "qrc:/native/kit"
            QtObject {
                readonly property rect stage: Ui.fromWeb({x: 100, y: 200, w: 60, h: 90})
                readonly property var again: Ui.toWeb(stage)
            }
        )", {});
        std::unique_ptr<QObject> ways(component.create());
        QVERIFY2(ways, qPrintable(component.errorString()));
        const auto sides = insets.split(',');
        const QRectF stage = ways->property("stage").toRectF();
        const QPointF corner(100 + web.x() - sides[0].toDouble(), 200 + web.y() - sides[1].toDouble());
        QVERIFY2((stage.topLeft() * text - corner).manhattanLength() < .01, qPrintable(QString("%1 %2").arg(stage.x()).arg(stage.y())));
        QVERIFY(qAbs(stage.width() * text - 60) < .01 && qAbs(stage.height() * text - 90) < .01);
        const auto again = ways->property("again").value<QJSValue>().toVariant().toMap();
        QVERIFY(qAbs(again.value("x").toDouble() - 100) < .01 && qAbs(again.value("y").toDouble() - 200) < .01);
    }

    void endOfHome_data()
    {
        QTest::addColumn<QSize>("size");
        QTest::addColumn<bool>("tabs");
        QTest::newRow("phone") << QSize(411, 960) << true;
        QTest::newRow("unfolded") << QSize(800, 900) << false;
    }

    // The drawing at the end of the home page is to be seen whole: above the tabs where there are some, else down to the edge.
    void endOfHome()
    {
        QFETCH(QSize, size);
        QFETCH(bool, tabs);
        QQuickView view;
        view.setResizeMode(QQuickView::SizeRootObjectToView);
        view.resize(size);
        view.setSource(QUrl("qrc:/mobile/MobileStage.qml"));
        QCOMPARE(view.status(), QQuickView::Ready);
        auto *root = view.rootObject();
        root->setProperty("webAbove", true);
        root->setProperty("insets", "0,47,0,16");
        QSignalSpy out(root, SIGNAL(outbound(QString)));
        auto frame = [&](const QJsonArray &array) {
            QVERIFY(QMetaObject::invokeMethod(root, "receive", Q_ARG(QString, QString::fromUtf8(QJsonDocument(array).toJson(QJsonDocument::Compact))),
                Q_ARG(QString, "https://fixture.invalid/web/index.html")));
        };
        frame({"attach", "document", QJsonObject{{"protocol", 1}, {"kind", "emby"}, {"origin", "https://fixture.invalid"},
            {"methods", QJsonArray{"home.start", "home.folder", "home.library", "wall.browse", "play", "back", "wall.ready", "work.start", "menu", "ui", "open", "anchors"}}}});
        QCOMPARE(out.size(), 1);
        const int epoch = QJsonDocument::fromJson(out.at(0).first().toString().toUtf8()).array().at(2).toObject().value("epoch").toInt();
        auto publish = [&](const QString &name, const QString &body) { frame({"publish", epoch, name, body}); };
        publish("session", R"({"signedIn":true,"key":"one","serverName":"测试"})");
        publish("prefs", R"({"motion":"off"})");
        publish("view", R"({"name":"home"})");
        QTRY_VERIFY(root->property("presenting").toBool());
        publish("home.status", R"({"state":"ready"})");
        publish("home.folders", R"({"items":[{"id":"f1","visible":true,"name":"动作"}]})");
        QQuickItem *river = nullptr;
        QTRY_VERIFY((river = findItem(root, "river")));
        auto *foot = findItem(root, "foot-home");
        QCOMPARE(foot != nullptr, tabs);
        QQuickItem *page = river;
        while (page && !page->property("contentY").isValid()) page = page->parentItem();
        QVERIFY(page);
        const auto bottom = [&] {
            page->setProperty("contentY", page->property("contentHeight").toDouble() - page->height());
            return river->mapRectToScene(river->boundingRect()).bottom();
        };
        const auto edge = [&] { return foot ? foot->mapRectToScene(foot->boundingRect()).top() : qreal(size.height()); };
        QTRY_VERIFY2(qAbs(bottom() - edge()) < 1, qPrintable(QString("it ends at %1, not at %2").arg(bottom()).arg(edge())));
    }
};

QTEST_MAIN(TestPlaces)
#include "TestPlaces.moc"
