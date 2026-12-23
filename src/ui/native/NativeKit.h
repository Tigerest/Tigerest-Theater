#pragma once
#include "PictureStore.h"
#include <QObject>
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

    // For items that move on their own: the point of `item` a scene point falls on, with every scale above it.
    Q_INVOKABLE static QRectF rectIn(QQuickItem *item, QQuickItem *of);
    // The family for a title: `serif`, or where that one lacks a letter of it (the Chinese ones have no
    // Polish, Czech or Turkish) a family with all of them, so that no word is set in two.
    Q_INVOKABLE static QString serifFor(const QString &text);
    // Which turn of the wheel or stroke on the touchpad is running: another number once it has rested for 120 ms. It goes
    // by the time the events were made at. While a page is being made they wait, and seem to come after a rest. What
    // follows after the fingers have left belongs to the same one.
    Q_INVOKABLE void watchWheel(QQuickWindow *window);
    Q_INVOKABLE int wheelGesture() const { return m_wheelGesture; }
signals:
    void motionChanged();
private:
    // Named, so that there is no constructor without arguments: QML would take that and have a Kit of its own.
    explicit NativeKit(QObject *parent) : QObject(parent) {}
    bool eventFilter(QObject *watched, QEvent *event) override;
    Motion m_motion = Full;
    int m_wheelGesture = 0;
    quint64 m_wheelAt = 0;
};
