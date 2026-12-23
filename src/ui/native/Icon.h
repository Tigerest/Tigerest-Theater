#pragma once
#include <QColor>
#include <QPainterPath>
#include <QQuickItem>

// A line drawing in one colour: by name out of the client's own set, or any path data in a box of
// 24 (`box`). The drawing is kept as a mask, so a change of colour costs nothing, and many icons are
// drawn together.
class Icon : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString name MEMBER m_name WRITE setName NOTIFY changed)
    Q_PROPERTY(QString path MEMBER m_path WRITE setPath NOTIFY changed)      // as in a <path d="">; before the name
    Q_PROPERTY(qreal box MEMBER m_box WRITE setBox NOTIFY changed)            // of `path`
    Q_PROPERTY(qreal stroke MEMBER m_stroke WRITE setStroke NOTIFY changed)   // 0: the drawing's own
    Q_PROPERTY(bool filled MEMBER m_filled WRITE setFilled NOTIFY changed)    // `path` is filled, not drawn along
    Q_PROPERTY(QColor color MEMBER m_color WRITE setColor NOTIFY changed)
public:
    explicit Icon(QQuickItem *parent = nullptr);
    void setName(const QString &v) { redraw(m_name, v); }
    void setPath(const QString &v) { redraw(m_path, v); }
    void setBox(qreal v) { redraw(m_box, v); }
    void setStroke(qreal v) { redraw(m_stroke, v); }
    void setFilled(bool v) { redraw(m_filled, v); }
    void setColor(const QColor &v) { if (v == m_color) return; m_color = v; emit changed(); update(); }

    static QPainterPath pathOf(QStringView data, bool *good = nullptr);       // SVG path data
    static QStringList names();
    static QImage mask(const QString &name, const QString &path, qreal box, qreal stroke, bool filled, QSize pixels);
signals:
    void changed();
protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    void geometryChange(const QRectF &now, const QRectF &before) override { QQuickItem::geometryChange(now, before); update(); }
private:
    template <typename T> void redraw(T &field, const T &value) { if (field == value) return; field = value; emit changed(); update(); }
    QString m_name, m_path;
    qreal m_box = 24, m_stroke = 0;
    bool m_filled = false;
    QColor m_color{Qt::white};
};
