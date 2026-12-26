#pragma once
#include <QObject>
#include <QUrl>
#include <QJsonArray>

class QQmlEngine;
class NativePages;

// One instance per embedded QML engine. The platform owns the web view, safe
// area, video layer and physical Back button. Only it can invoke control().
class MobilePages : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QObject *host READ host CONSTANT)

public:
    static void install(QQmlEngine *engine);
    QObject *host() const;
    Q_INVOKABLE void receive(const QString &frame, const QString &documentUrl);
    Q_INVOKABLE void detach();

signals:
    void outbound(const QString &json);

private:
    explicit MobilePages(QQmlEngine *engine);
    void send(const QJsonArray &values);

    NativePages *m_pages;
    QUrl m_address;
    QString m_buffer;
};
