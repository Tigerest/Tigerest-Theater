#pragma once
#include "PictureStore.h"
#include "Ticker.h"
#include <QColor>
#include <QQuickItem>

class SheetTexture;

// The ground of all pages in one go: the glow in the user's colours, painted once into a small
// texture, and over it the picture of the moment, tiny and soft, fading from one to the next.
// `wall` turns it into the ground of the poster wall, which is plain and darker at the left.
class GroundArt : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString source MEMBER m_source WRITE setSource NOTIFY changed)         // empty: the glow alone
    Q_PROPERTY(QColor accent MEMBER m_accent WRITE setAccent NOTIFY changed)
    Q_PROPERTY(QColor accentHi MEMBER m_hi WRITE setHi NOTIFY changed)
    Q_PROPERTY(QColor accentDeep MEMBER m_deep WRITE setDeep NOTIFY changed)
    Q_PROPERTY(QColor accentCool MEMBER m_cool WRITE setCool NOTIFY changed)
    Q_PROPERTY(qreal wall MEMBER m_wall WRITE setWall NOTIFY changed)
    Q_PROPERTY(int fade MEMBER m_fade NOTIFY changed)
public:
    explicit GroundArt(QQuickItem *parent = nullptr);
    ~GroundArt() override;
    void setSource(const QString &source);
    void setAccent(const QColor &c) { if (c == m_accent) return; m_accent = c; repaint(); }
    void setHi(const QColor &c) { if (c == m_hi) return; m_hi = c; repaint(); }
    void setDeep(const QColor &c) { if (c == m_deep) return; m_deep = c; repaint(); }
    void setCool(const QColor &c) { if (c == m_cool) return; m_cool = c; repaint(); }
    void setWall(qreal v) { if (v == m_wall) return; m_wall = v; emit changed(); update(); }
    static QImage glow(QSizeF page, const QColor &accent, const QColor &cool, const QColor &deep, const QColor &hi);
signals:
    void changed();
protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void componentComplete() override;
private:
    struct Mail { QMutex mutex; GroundArt *item = nullptr; };
    void repaint() { m_glowOld = true; emit changed(); update(); }
    void request();
    void take(QImage image, bool away, quint32 ticket);
    QVector4D uv(QSize picture) const;

    QString m_source;
    QColor m_accent{0xff, 0xb6, 0x38}, m_hi{0xff, 0xd5, 0x8c}, m_deep{0xe0, 0xa0, 0x31}, m_cool{127, 132, 195};
    qreal m_wall = 0;
    int m_fade = 850;
    bool m_glowOld = true, m_away = false, m_change = false;
    QImage m_incoming;                                       // null with m_change: the picture goes, none comes
    quint32 m_ticket = 0;
    std::shared_ptr<std::atomic<bool>> m_dropped;
    std::shared_ptr<Mail> m_mail;
    float m_mixed = 1;
    FrameClock m_clock;
};
