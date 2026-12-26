#pragma once

#include <QObject>
#include <functional>

class PageRelay final : public QObject
{
    Q_OBJECT
public:
    std::function<void(const QString &)> deliver;
    std::function<void(bool)> present;
    std::function<void()> updateDrawing;
    std::function<void()> back;

public slots:
    void outbound(const QString &json) { deliver(json); }
    void shown(bool on) { present(on); }
    void drawingChanged() { updateDrawing(); }
    void unhandledBack() { back(); }
};
