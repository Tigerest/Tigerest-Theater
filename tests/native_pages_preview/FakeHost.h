#pragma once
#include <functional>
#include <QElapsedTimer>
#include <QHash>
#include <QJSValue>
#include <QMap>
#include <QObject>
#include <QStringList>
#include <QTimer>
#include <QVariantMap>

class QJSEngine;
class Meter;

// Stands where NativePagesHost (src/ui/NativePages.h) stands in the client, fed from a folder of
// samples instead of a web page.
class FakeHost : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool enabled MEMBER m_enabled NOTIFY enabledChanged)
    Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
    Q_PROPERTY(int epoch READ epoch NOTIFY connectedChanged)
    Q_PROPERTY(QVariantMap session READ session NOTIFY sessionChanged)
    Q_PROPERTY(QVariantMap view READ view NOTIFY viewChanged)
    Q_PROPERTY(QVariantMap playback READ playback NOTIFY playbackChanged)
    Q_PROPERTY(QVariantMap prefs READ prefs NOTIFY prefsChanged)
    Q_PROPERTY(QVariantMap bar READ bar NOTIFY barChanged)
    Q_PROPERTY(QVariantMap overlay READ overlay NOTIFY overlayChanged)
    Q_PROPERTY(bool covering READ covering NOTIFY coveringChanged)
    Q_PROPERTY(QString page READ page NOTIFY coveringChanged)
    Q_PROPERTY(bool expected READ expected CONSTANT)
    Q_PROPERTY(QStringList hostActions MEMBER hostActions CONSTANT)
    Q_PROPERTY(bool blocked MEMBER m_blocked NOTIFY blockedChanged)
    Q_PROPERTY(bool active MEMBER m_active NOTIFY activeChanged)
public:
    explicit FakeHost(QObject *parent = nullptr);
    ~FakeHost() override;
    bool load(const QString &folder);                        // start.json and answers.js / answers.json
    void start();                                            // sends start.json
    void setLatency(int ms) { m_latency = ms; }
    Meter *meter = nullptr;                                  // the work of answers.js is not the pages'
    const QStringList hostActions{"up", "down", "left", "right", "enter", "menu", "home", "search"};
    QJSEngine *pages = nullptr;                              // the engine the callbacks belong to
    QString folder() const { return m_folder; }

    bool connected() const { return m_connected; }
    int epoch() const { return 1; }
    QVariantMap session() const { return m_state.value("session"); }
    QVariantMap view() const { return m_state.value("view"); }
    QVariantMap playback() const { return m_state.value("playback"); }
    QVariantMap prefs() const { return m_state.value("prefs"); }
    QVariantMap bar() const { return m_state.value("bar"); }
    QVariantMap overlay() const { return m_state.value("overlay"); }
    bool covering() const { return m_covering; }
    QString page() const { return m_page; }
    bool expected() const { return false; }

    Q_INVOKABLE QString call(const QString &method, const QVariantMap &args = {}, const QJSValue &done = {});
    Q_INVOKABLE void cancel(const QString &id) { m_waiting.remove(id); }
    Q_INVOKABLE void setCovering(bool on, const QString &page = {});
    Q_INVOKABLE void fail(const QString &reason);

    // For answers.js
    Q_INVOKABLE void send(const QString &topic, const QJSValue &data, int delay = 0);
    Q_INVOKABLE QJSValue load(const QString &file, bool json);
    Q_INVOKABLE int later(const QJSValue &what, int ms);
    Q_INVOKABLE void never(int id) { m_timers.remove(id); }
    Q_INVOKABLE void print(const QString &text) { qInfo("answers.js: %s", qPrintable(text)); }

    void publish(const QString &topic, const QVariant &data);
signals:
    void enabledChanged(); void connectedChanged(); void sessionChanged(); void viewChanged(); void playbackChanged();
    void prefsChanged(); void barChanged(); void overlayChanged(); void coveringChanged(); void blockedChanged(); void activeChanged();
    void told(const QString &topic, const QString &json);
    void reset();
private:
    // The channel of the client keeps the order of what it carries. So does this, however long the thread was busy.
    void soon(int ms, std::function<void()> what);
    void deliver();
    QElapsedTimer m_clock;
    QTimer m_next;
    QMap<std::pair<qint64, int>, std::function<void()>> m_soon;       // by when it is due
    int m_sent = 0;
    QString m_folder, m_page;
    QList<QVariantList> m_start;
    QVariantMap m_answers;
    std::unique_ptr<QJSEngine> m_js;
    QJSValue m_answer;
    QHash<QString, QVariantMap> m_state;
    QHash<QString, QJSValue> m_waiting;
    QHash<int, QJSValue> m_timers;
    QHash<QString, int> m_keys;                              // of messages that wait, the last one
    int m_latency = 30, m_counter = 0;
    bool m_enabled = true, m_connected = false, m_covering = false, m_blocked = false, m_active = true;
};
