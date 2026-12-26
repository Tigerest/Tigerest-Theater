#include "MobilePages.h"
#include "ui/NativePages.h"
#include "NativeKit.h"

#include <QJsonDocument>
#include <QJsonObject>
#include <QQmlContext>
#include <QQmlEngine>
#include <QStandardPaths>

void MobilePages::install(QQmlEngine *)
{
    // The Android embedding API owns its engine. Register the factory before
    // loading the view and install the kit lazily on that engine's GUI thread.
    static const int registered = [] {
        Q_INIT_RESOURCE(mobile_stage);
        Q_INIT_RESOURCE(mobile_art);
        Q_INIT_RESOURCE(mobile_shaders);
        return qmlRegisterSingletonType<MobilePages>("Tigerest.Mobile", 1, 0, "Mobile",
            [](QQmlEngine *engine, QJSEngine *) -> QObject * { return new MobilePages(engine); });
    }();
    Q_UNUSED(registered)
}

MobilePages::MobilePages(QQmlEngine *engine) : m_pages(new NativePages(this))
{
    NativeKit::Options pictures;
    const auto cache = QStandardPaths::writableLocation(QStandardPaths::CacheLocation);
    if (!cache.isEmpty()) pictures.folder = cache + "/qml-pictures";
    pictures.memory = 40 * 1024 * 1024;
    pictures.limit = 128 * 1024 * 1024;
    NativeKit::install(engine, std::move(pictures));
    for (const auto &topic : NativeKit::topics())
        m_pages->setRawConsumer(topic, &NativeKit::consume);
    connect(m_pages->host(), &NativePagesHost::reset, this, &NativeKit::forget);
    // A renderer may fail after attach (e.g. no texture arrays). The web
    // models choose who draws once per document. Only an attached document
    // has to reload, and the failed host refuses the next handshake.
    connect(m_pages->host(), &NativePagesHost::enabledChanged, this, [this] {
        if (!m_pages->host()->enabled() && m_pages->host()->connected())
            send({"failed", m_pages->epoch()});
    });
    m_pages->setPageAddress([this] { return m_address; });
    QQmlEngine::setContextForObject(host(), engine->rootContext());
    connect(m_pages, &NativePages::requested, this, [this](int epoch, const QString &id, const QString &method, const QString &json) {
        send({"requested", epoch, id, method, json});
    });
    connect(m_pages, &NativePages::cancelled, this, [this](int epoch, const QString &id) {
        send({"cancelled", epoch, id});
    });
    connect(m_pages, &NativePages::covering, this, [this](int epoch, bool on, const QString &page) {
        send({"covering", epoch, on, page});
    });
}

QObject *MobilePages::host() const { return m_pages->host(); }

void MobilePages::detach()
{
    m_buffer.clear();
    m_address.clear();
    m_pages->detach();
}

void MobilePages::send(const QJsonArray &values)
{
    emit outbound(QString::fromUtf8(QJsonDocument(values).toJson(QJsonDocument::Compact)));
}

void MobilePages::receive(const QString &frame, const QString &documentUrl)
{
    // mobilePages.js splits large topics before crossing the platform bridge.
    // Frames are ordered and indivisible. '#' starts, '+' appends, '=' finishes.
    // A whole JSON array also discards any interrupted transmission.
    constexpr auto maxWire = NativePages::MaxWall * 2 + 1024;
    const QUrl url(documentUrl);
    if (frame.isEmpty() || frame.size() > 60 * 1024 || !url.isValid() ||
        (url.scheme() != "https" && url.scheme() != "http") || url.host().isEmpty()) {
        m_buffer.clear();
        return;
    }
    if (url.scheme() != m_address.scheme() || url.authority() != m_address.authority())
        m_buffer.clear();
    m_address = url;
    QString message;
    switch (frame.front().unicode()) {
    case '#':
        m_buffer = frame.mid(1);
        return;
    case '+':
    case '=':
        if (m_buffer.isEmpty() || m_buffer.size() + frame.size() > maxWire) {
            m_buffer.clear();
            return;
        }
        m_buffer.append(QStringView(frame).mid(1));
        if (frame.front() == u'+') return;
        m_buffer.swap(message);
        break;
    default:
        m_buffer.clear();
        message = frame;
    }
    const auto args = QJsonDocument::fromJson(message.toUtf8()).array();
    if (args.size() < 3) return;
    const auto op = args.at(0).toString();
    if (op == "attach" && args.at(1).isString() && args.at(2).isObject()) {
        const auto answer = m_pages->attach(args.at(2).toObject().toVariantMap());
        send({"attached", args.at(1), QJsonObject::fromVariantMap(answer)});
        return;
    }
    const int epoch = args.at(1).toInt(-1);
    if (epoch != m_pages->epoch() || !args.at(2).isString()) return;
    if (op == "publish" && args.size() == 4 && args.at(3).isString())
        m_pages->publish(epoch, args.at(2).toString(), args.at(3).toString());
    else if (op == "answer" && args.size() == 5 && args.at(3).isBool() && args.at(4).isString())
        m_pages->answer(epoch, args.at(2).toString(), args.at(3).toBool(), args.at(4).toString());
}
