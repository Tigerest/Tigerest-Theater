#pragma once
#include "PictureStore.h"
#include <QObject>
#include <QPointer>
#include <QPointF>
#include <QQuickItem>
#include <QtQml/qqmlregistration.h>
#include <QQuickWindow>

class QQmlEngine;
class QJSEngine;

// The native pages as the rest of the client sees them: install() once before qrc:/native/NativeStage.qml
// is loaded, consume() for the topics that go past QML. In QML (Kit) what all parts have in common.
class NativeKit : public QObject
{
    Q_OBJECT
    QML_NAMED_ELEMENT(Kit)
    QML_SINGLETON
    Q_PROPERTY(Motion motion READ motion WRITE setMotion NOTIFY motionChanged)
    Q_PROPERTY(PictureStore *pictures READ pictures CONSTANT)
    Q_PROPERTY(QString sans READ sans CONSTANT)      // the families of this computer, with the others behind them
    Q_PROPERTY(QString serif READ serif CONSTANT)
    Q_PROPERTY(QStringList families READ families CONSTANT)   // sans and those behind it, for PosterField
    Q_PROPERTY(bool mac READ mac CONSTANT)           // wheel and touchpad go through kit/Swipe.qml
    // May a Flickable that the mouse can pull be switched on? There only from the press of a button until the wheel turns
    // again, since it would take the wheel as well; elsewhere always.
    Q_PROPERTY(bool pulls READ pulls NOTIFY pullsChanged)
public:
    enum Motion { Full, Calm, Off };
    Q_ENUM(Motion)
    using Options = PictureStore::Options;

    static void install(QQmlEngine *engine, Options options);
    static void consume(const QString &topic, const QByteArray &json);      // GUI thread: wall.works, wall.view
    static void forget();                                                    // another server or account
    static QStringList topics() { return {QStringLiteral("wall.works"), QStringLiteral("wall.view")}; }

    static NativeKit *create(QQmlEngine *, QJSEngine *);
    static NativeKit *instance();
    Motion motion() const { return m_motion; }
    void setMotion(Motion motion) { if (motion == m_motion) return; m_motion = motion; emit motionChanged(); }
    PictureStore *pictures() const { return PictureStore::instance(); }
    QString sans() const;
    QString serif() const;
    QStringList families() const;
#ifdef Q_OS_MACOS
    static constexpr bool mac() { return true; }
#else
    static constexpr bool mac() { return false; }
#endif

    bool pulls() const { return m_pulls; }

    // For items that move on their own: the point of `item` a scene point falls on, with every scale above it.
    Q_INVOKABLE static QRectF rectIn(QQuickItem *item, QQuickItem *of);
    // The family for a title: `serif`, or where that one lacks a letter of it (the Chinese ones have no
    // Polish, Czech or Turkish) a family with all of them, so that no word is set in two.
    Q_INVOKABLE static QString serifFor(const QString &text);
    // Which turn of the wheel or stroke on the touchpad is running: another number once it has rested for 120 ms. It goes
    // by the time the events were made at. While a page is being made they wait, and seem to come after a rest. What
    // follows after the fingers have left belongs to the same one; fingers that come back while it runs begin another.
    Q_INVOKABLE void watchWheel(QQuickWindow *window);
    Q_INVOKABLE int wheelGesture() const { return m_wheelGesture; }
    // For kit/Swipe.qml, about the event that is on its way. A stroke goes one way and belongs to one thing: the first that
    // wants it under the pointer where it began, whatever comes there afterwards. True: it is for `who`.
    Q_INVOKABLE bool takesStroke(QQuickItem *who, bool sideways, bool wants);
    Q_INVOKABLE bool finelyTurned() const { return m_wheelFine; }      // it tells points and not notches
signals:
    void motionChanged();
    void pullsChanged();
    void touched();             // a button, a key or the wheel, before any item hears of it
private:
    // Named, so that there is no constructor without arguments: QML would take that and have a Kit of its own.
    explicit NativeKit(QObject *parent) : QObject(parent) {}
    bool eventFilter(QObject *watched, QEvent *event) override;
    Motion m_motion = Full;
    bool m_pulls = !mac();
    int m_wheelGesture = 0;
    quint64 m_wheelAt = 0;
    bool m_wheelFine = false, m_wheelRunsOut = false;
    // The stroke: how far it went until its way was known, and whose it is.
    QPointF m_strokeBy;
    bool m_strokeKnown = false, m_strokeTaken = false;
    QPointer<QQuickItem> m_strokeOwner;
};
