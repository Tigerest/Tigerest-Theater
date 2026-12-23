#include "FakeHost.h"
#include "Meter.h"
#include "NativeKit.h"
#include <algorithm>
#include <QDir>
#include <QFile>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

FakeHost::FakeHost(QObject *parent) : QObject(parent)
{
    m_state["prefs"] = {{"motion", "full"}, {"accent", QVariantMap{{"accent", "#FFB638"}, {"hi", "#FFD58C"}, {"deep", "#E0A031"}, {"ink", "#14161C"}}}};
    m_state["session"] = {{"key", "sample"}, {"serverName", QStringLiteral("客厅的 NAS")}, {"kind", "emby"}, {"signedIn", true}};
    m_state["bar"] = {{"messages", QVariantMap{{"shown", true}, {"unread", 3}}}, {"update", QVariantMap{{"shown", true}, {"actionable", false}, {"label", QStringLiteral("客户端更新")}}}, {"watch", QVariantMap{{"shown", true}, {"label", QStringLiteral("一起看")}}}, {"canSearch", true}, {"scheduleLibraryId", "anime"},
        {"folders", QVariantList{QVariantMap{{"id", "anime"}, {"name", QStringLiteral("番剧")}, {"collectionType", "tvshows"}}, QVariantMap{{"id", "films"}, {"name", QStringLiteral("电影")}, {"collectionType", "movies"}}}}};
    m_state["overlay"] = {{"open", false}, {"input", false}};
    m_clock.start();
    m_next.setSingleShot(true);
    m_next.setTimerType(Qt::PreciseTimer);
    connect(&m_next, &QTimer::timeout, this, &FakeHost::deliver);
}

FakeHost::~FakeHost() = default;

void FakeHost::soon(int ms, std::function<void()> what)
{
    m_soon.insert({m_clock.elapsed() + std::max(0, ms), ++m_sent}, std::move(what));
    m_next.start(int(std::max<qint64>(0, m_soon.firstKey().first - m_clock.elapsed())));
}

void FakeHost::deliver()
{
    if (m_soon.isEmpty()) return;
    if (const qint64 left = m_soon.firstKey().first - m_clock.elapsed(); left > 0) return m_next.start(int(left));
    const auto what = m_soon.take(m_soon.firstKey());
    if (!m_soon.isEmpty()) m_next.start(int(std::max<qint64>(0, m_soon.firstKey().first - m_clock.elapsed())));
    what();
}

static QByteArray textOf(const QString &path) { QFile file(path); return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray(); }

bool FakeHost::load(const QString &folder)
{
    m_folder = QDir(folder).absolutePath();
    QJsonParseError error;
    if (const QByteArray text = textOf(m_folder + "/start.json"); !text.isEmpty()) {
        // [topic, data, ms after the one before] or {topic, data, delay}
        for (const QVariant &one : QJsonDocument::fromJson(text, &error).array().toVariantList()) {
            const QVariantMap map = one.toMap();
            m_start << (map.contains("topic") ? QVariantList{map.value("topic"), map.value("data"), map.value("delay")} : one.toList());
        }
        if (error.error) { qWarning("start.json: %s at %d", qPrintable(error.errorString()), error.offset); return false; }
    }
    if (const QByteArray text = textOf(m_folder + "/answers.json"); !text.isEmpty()) {
        m_answers = QJsonDocument::fromJson(text, &error).object().toVariantMap();
        if (error.error) { qWarning("answers.json: %s at %d", qPrintable(error.errorString()), error.offset); return false; }
    }
    if (!QFile::exists(m_folder + "/answers.js")) return true;
    m_js = std::make_unique<QJSEngine>();
    m_js->installExtensions(QJSEngine::ConsoleExtension);
    QJSEngine::setObjectOwnership(this, QJSEngine::CppOwnership);
    m_js->globalObject().setProperty("host", m_js->newQObject(this));
    m_js->evaluate(QStringLiteral(R"(
        var window = globalThis, self = globalThis;
        function send(topic, data, delay) { host.send(topic, data, delay || 0) }
        function load(file) { return host.load(file, false) }
        function readJson(file) { return host.load(file, true) }
        function setTimeout(what, ms) { return host.later(what, ms || 0) }
        function clearTimeout(id) { host.never(id || 0) }
    )"));
    load("answers.js", false);
    m_answer = m_js->globalObject().property("answer");
    return true;
}

QJSValue FakeHost::load(const QString &file, bool json)
{
    const QString path = QDir(m_folder).absoluteFilePath(file);
    const QByteArray text = textOf(path);
    if (text.isEmpty()) qWarning("not found: %s", qPrintable(path));
    if (json) return m_js->toScriptValue(QJsonDocument::fromJson(text).toVariant());
    const QJSValue result = m_js->evaluate(QString::fromUtf8(text), path);
    if (result.isError()) qWarning("%s:%d: %s", qPrintable(file), result.property("lineNumber").toInt(), qPrintable(result.toString()));
    return result;
}

int FakeHost::later(const QJSValue &what, int ms)
{
    const int id = ++m_counter;
    m_timers.insert(id, what);
    soon(ms, [this, id] {
        QJSValue then = m_timers.take(id);
        if (!then.isCallable()) return;
        const Own own(meter);
        if (const QJSValue result = then.call(); result.isError()) qWarning("answers.js: %s", qPrintable(result.toString()));
    });
    return id;
}

void FakeHost::send(const QString &topic, const QJSValue &data, int delay)
{
    // As text and back: the page's own objects do not reach the native pages either.
    const QVariant plain = data.toVariant();
    soon(delay, [this, topic, plain] { publish(topic, plain); });
}

void FakeHost::start()
{
    m_connected = true;
    emit connectedChanged();
    int delay = 0;
    // Samples of one page need not say what every page has.
    const auto said = [&](QLatin1StringView start) { return std::ranges::any_of(m_start, [&](const QVariantList &one) { return one.value(0).toString().startsWith(start); }); };
    if (!said(QLatin1StringView("view"))) if (said(QLatin1StringView("home."))) publish("view", QVariantMap{{"name", "home"}, {"phase", "shown"}, {"seq", 1}});
    for (const QVariantList &parts : std::as_const(m_start)) {
        delay += parts.value(2).toInt();
        if (delay) soon(delay, [this, parts] { publish(parts.value(0).toString(), parts.value(1)); });
        else publish(parts.value(0).toString(), parts.value(1));
    }
    if (m_js) if (QJSValue begin = m_js->globalObject().property("start"); begin.isCallable()) if (const QJSValue result = begin.call(); result.isError()) qWarning("answers.js: start(): %s", qPrintable(result.toString()));
}

void FakeHost::publish(const QString &topic, const QVariant &data)
{
    static const QHash<QString, void (FakeHost::*)()> states{{"session", &FakeHost::sessionChanged}, {"view", &FakeHost::viewChanged}, {"playback", &FakeHost::playbackChanged}, {"prefs", &FakeHost::prefsChanged}, {"bar", &FakeHost::barChanged}, {"overlay", &FakeHost::overlayChanged}};
    if (const auto state = states.constFind(topic); state != states.cend()) {
        m_state[topic] = data.toMap();
        emit (this->*state.value())();
    } else if (NativeKit::topics().contains(topic)) {
        QByteArray json;
        { const Own own(meter); json = QJsonDocument::fromVariant(data).toJson(QJsonDocument::Compact); }      // it is text when it reaches the client
        NativeKit::consume(topic, json);
    } else if (topic == "reset") {
        NativeKit::forget();
        emit reset();
    } else {
        QString json;
        { const Own own(meter); json = QString::fromUtf8(QJsonDocument(QJsonArray{QJsonValue::fromVariant(data)}).toJson(QJsonDocument::Compact)); }
        emit told(topic, json.sliced(1, json.size() - 2));                    // any value, not only an object
    }
}

QString FakeHost::call(const QString &method, const QVariantMap &args, const QJSValue &done)
{
    const Own own(meter);
    const QString id = QString::number(++m_counter);
    qInfo().noquote() << "call" << method << QString::fromUtf8(QJsonDocument::fromVariant(args).toJson(QJsonDocument::Compact)).left(300);
    m_waiting.insert(id, done);
    QVariant result;
    bool ok = false;
    if (m_answer.isCallable()) {
        const QJSValue got = m_answer.call({method, m_js->toScriptValue(args)});
        if (got.isError()) qWarning("answers.js: answer('%s'): %s", qPrintable(method), qPrintable(got.toString()));
        else if (!got.isUndefined()) { result = got.toVariant(); ok = true; }
    }
    if (!ok) {
        QString key = method;
        for (const char *name : {"id", "key", "value", "open", "to"}) if (args.contains(name)) { if (const QString with = method + u' ' + args.value(name).toString(); m_answers.contains(with)) { key = with; break; } }
        if (m_answers.contains(key)) { result = m_answers.value(key); ok = true; }
    }
    if (!ok) result = QVariantMap{{"code", "unavailable"}, {"message", "no answer in the samples"}};
    else if (const QVariantMap map = result.toMap(); map.contains("error")) { ok = false; result = map.value("error"); }
    // What the page would have sent because of it: [{topic, data, after?, key?}]. One with a key takes the
    // place of another with that key that still waits.
    QVariantMap map = result.toMap();
    const QVariantList messages = map.take("messages").toList();
    if (!messages.isEmpty()) result = map;
    for (const QVariant &one : messages) {
        const QVariantList pair = one.toList();
        const QVariantMap message = pair.isEmpty() ? one.toMap() : QVariantMap{{"topic", pair.value(0)}, {"data", pair.value(1)}};
        const QString key = message.value("key").toString();
        const int turn = ++m_counter;
        if (!key.isEmpty()) m_keys[key] = turn;
        const QString topic = message.value("topic").toString();
        const QByteArray json = NativeKit::topics().contains(topic) ? QJsonDocument::fromVariant(message.value("data")).toJson(QJsonDocument::Compact) : QByteArray();
        soon(m_latency + message.value("after").toInt(), [this, topic, json, data = json.isEmpty() ? message.value("data") : QVariant(), key, turn] {
            if (!key.isEmpty() && m_keys.value(key) != turn) return;
            if (!json.isEmpty()) return NativeKit::consume(topic, json);
            publish(topic, data);
        });
    }
    soon(m_latency, [this, id, ok, result] {
        if (!m_waiting.contains(id)) return;
        QJSValue then = m_waiting.take(id);
        if (!then.isCallable()) return;
        QJSEngine *engine = pages;
        if (const QJSValue error = then.call({ok, engine ? engine->toScriptValue(result) : QJSValue()}); error.isError()) qWarning("%s: %s", qPrintable(error.property("fileName").toString() + u':' + error.property("lineNumber").toString()), qPrintable(error.toString()));
    });
    return id;
}

void FakeHost::setCovering(bool on, const QString &page)
{
    if (on == m_covering && page == m_page) return;
    m_covering = on; m_page = page;
    qInfo("covering %d %s", on, qPrintable(page));
    emit coveringChanged();
}

void FakeHost::fail(const QString &reason)
{
    qWarning("fail: %s", qPrintable(reason));
    m_enabled = false;
    emit enabledChanged();
}
