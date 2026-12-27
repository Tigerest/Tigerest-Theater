#include "NativeKit.h"
#include <QQmlComponent>
#include <QQmlEngine>
#include <QQuickRenderControl>
#include <QStandardPaths>
#include <QtTest>
#include <memory>

static QQuickItem *findItem(QQuickItem *root, const QString &name)
{
    if (root->objectName() == name) return root;
    for (auto *child : root->childItems())
        if (auto *found = findItem(child, name)) return found;
    return nullptr;
}

class TestSchedule : public QObject
{
    Q_OBJECT

private slots:
    void touchWeek_data()
    {
        QTest::addColumn<int>("zoom");
        QTest::newRow("phone") << 1;
        QTest::newRow("scaled") << 2;
    }

    void touchWeek()
    {
        QFETCH(int, zoom);
        QStandardPaths::setTestModeEnabled(true);
        QQmlEngine engine;
        NativeKit::install(&engine, {});
        QQuickRenderControl control;
        QQuickWindow window(&control);
        window.resize(412 * zoom, 640 * zoom);
        NativeKit::instance()->watchWheel(&window);

        QQmlComponent component(&engine);
        component.setData(R"(
            import QtQuick
            import "qrc:/native/wall"
            import "qrc:/native/kit"
            SchedulePage {
                id: week
                width: 412; height: 640
                current: true; fixed: true
                readonly property string told: Ui.tipFor ? Ui.tipFor.objectName : ""
                transformOrigin: Item.TopLeft
                Component.onCompleted: {
                    Theme.width = width;
                    if (scale > 1) Theme.prefs = {motion: "off"};
                    const entries = [], days = [];
                    for (let day = 0; day < 7; ++day) {
                        const items = [];
                        for (let i = 0; i < 8; ++i) {
                            items.push(entries.length);
                            entries.push({ id: String(day * 10 + i), season: 1, title: "Show", time: "20:00" });
                        }
                        days.push({name: "Day " + day, count: "8", date: "1/" + (day + 1), today: day === 5, items: items});
                    }
                    Ui.hear("wall.schedule", {lib: "test", seq: 1, days, entries, note: "Three have no day"});
                }
            }
        )", {});
        QVERIFY2(component.isReady(), qPrintable(component.errorString()));
        std::unique_ptr<QQuickItem> week(qobject_cast<QQuickItem *>(component.beginCreate(engine.rootContext())));
        QVERIFY(week);
        week->setScale(zoom);
        week->setParentItem(window.contentItem());
        component.completeCreate();
        QTRY_VERIFY(week->property("settled").toBool());
        // There is no render loop. Polish after each move to deliver the
        // touch frames separately, before release.
        control.polishItems();

        auto *finger = QTest::createTouchDevice(QInputDevice::DeviceType::TouchScreen);
        auto press = [&](int x, int y) { QTest::touchEvent(&window, finger).press(0, QPoint(x, y) * zoom, &window); };
        auto move = [&](int x, int y) { QTest::touchEvent(&window, finger).move(0, QPoint(x, y) * zoom, &window); control.polishItems(); };
        auto release = [&](int x, int y) { QTest::touchEvent(&window, finger).release(0, QPoint(x, y) * zoom, &window); };
        auto first = [&] { return week->property("first").toInt(); };
        auto *sat = findItem(week.get(), "entry-50");
        auto *area = findItem(week.get(), "schedule-area");
        QVERIFY(area);
        QVERIFY(sat);
        auto left = [&] { return sat->mapToItem(week.get(), QPointF()).x(); };
        const qreal edge = week->property("edge").toReal();
        const qreal step = week->property("step").toReal();
        QCOMPARE(week->property("fits").toInt(), 2);
        QCOMPARE(first(), 5);
        QVERIFY(qAbs(left() - edge) < 1);
        // The other days are populated a few frames after today.
        auto friday = [&] { control.polishItems(); return findItem(week.get(), "entry-40"); };
        QTRY_VERIFY(friday());
        auto *fri = friday();
        QVERIFY(!fri->isVisible());

        // What a button says to a finger stays when the finger is lifted: then the window tells of a pointer that left it.
        auto *about = findItem(week.get(), "schedule-note");
        QVERIFY(about && about->isVisible());
        const QPoint note = about->mapToItem(week.get(), QPointF(16, 16)).toPoint();
        press(note.x(), note.y());
        control.polishItems();
        QCOMPARE(about->property("hovered").toBool(), true);
        release(note.x(), note.y());
        QEvent gone(QEvent::Leave);
        QCoreApplication::sendEvent(&window, &gone);
        QCOMPARE(about->property("hovered").toBool(), false);
        QTest::qWait(50);
        QCOMPARE(week->property("told").toString(), "schedule-note");
        press(note.x(), note.y());
        release(note.x(), note.y());
        QCOMPARE(week->property("told").toString(), "");
        // On a tablet with a mouse the words go when that is taken.
        press(note.x(), note.y());
        release(note.x(), note.y());
        QCOMPARE(week->property("told").toString(), "schedule-note");
        QTest::mouseMove(&window, QPoint(200, 500) * zoom);
        QTRY_COMPARE(week->property("told").toString(), "");

        // A swipe starting on a card should move the sheet before release.
        press(70, 190);
        move(100, 191);
        move(187, 192);
        QVERIFY(qAbs(left() - edge - 117) <= 1);
        QVERIFY(fri->isVisible());
        release(187, 192);
        QCOMPARE(first(), 4);
        QTRY_VERIFY(!week->property("moving").toBool());
        QVERIFY(qAbs(left() - edge - step) < 1);
        QVERIFY(week->property("here").toString().isEmpty());
        QCOMPARE(area->property("contentY").toReal(), 0.);

        // A short drag on the weekday labels comes back to the same column
        // after a pause. A quick flick of the same distance advances one.
        press(290, 112);
        move(260, 112);
        move(220, 112);
        QTest::qWait(140);
        release(220, 112);
        QCOMPARE(first(), 4);
        QTRY_VERIFY(!week->property("moving").toBool());
        QVERIFY(qAbs(left() - edge - step) < 1);
        press(290, 112);
        move(260, 112);
        move(220, 112);
        release(220, 112);
        QCOMPARE(first(), 5);
        QTRY_VERIFY(!week->property("moving").toBool());
        QVERIFY(qAbs(left() - edge) < 1);

        // Sunday's right edge cannot move farther left, even while dragging.
        press(290, 190);
        move(254, 190);
        move(76, 190);
        QVERIFY(qAbs(left() - edge) < 1);
        release(76, 190);
        QCOMPARE(first(), 5);
        QVERIFY(week->property("here").toString().isEmpty());

        // A longer flick can clear two columns. The existing arrows still
        // advance by a whole column, including during another animation.
        press(50, 190);
        move(90, 190);
        move(360, 190);
        release(360, 190);
        QCOMPARE(first(), 3);
        auto *after = findItem(week.get(), "schedule-after");
        QVERIFY(after);
        QVERIFY(QMetaObject::invokeMethod(after, "click"));
        QCOMPARE(first(), 4);
        QVERIFY(QMetaObject::invokeMethod(after, "click"));
        QCOMPARE(first(), 5);
        QTRY_VERIFY(!week->property("moving").toBool());
        QVERIFY(qAbs(left() - edge) < 1);
        QVERIFY(!after->isEnabled());

        week->setWidth(1280);
        QCOMPARE(week->property("fits").toInt(), 7);
        QCOMPARE(first(), 0);
        QCOMPARE(week->property("offset").toReal(), 0.);
        week->setWidth(412);
        QCOMPARE(first(), 5);
        QCOMPARE(week->property("offset").toReal(), 5.);
        QVERIFY(!fri->isVisible());

        // On macOS the desktop ScrollArea routes touchpad strokes separately.
        if (!NativeKit::mac()) {
            // Vertical scrolling and horizontal movement must not steal each other.
            press(90, 460);
            move(93, 420);
            move(98, 340);
            move(100, 280);
            release(100, 280);
            QCOMPARE(first(), 5);
            QVERIFY(area->property("contentY").toReal() > 0);
            QVERIFY(week->property("here").toString().isEmpty());
        }
    }
};

QTEST_MAIN(TestSchedule)
#include "TestSchedule.moc"
