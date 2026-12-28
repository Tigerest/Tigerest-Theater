#pragma once
#include "PictureStore.h"
#include "Ticker.h"
#include <QColor>
#include <QQuickItem>
#include <QTimer>
#include <QVector2D>
#include <QVector4D>

class SheetTexture;

// A picture in a rounded box with everything that belongs to it (shadow, hairline, ring, shades,
// progress, light under the pointer), drawn in one go. Without a source it is a plain panel. Another
// source fades over from the one shown, so a change never flashes; one given while it was not visible (a delegate
// used again) comes up from the ground instead: it is another picture.
class Picture : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    // The picture
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)           // http(s), data:, qrc:, file:; {width} is filled in
    Q_PROPERTY(int ask MEMBER m_ask WRITE setAsk NOTIFY changed)                           // device pixels wide to ask for; 0: as large as it is shown
    Q_PROPERTY(int urgency MEMBER m_urgency NOTIFY changed)                                // 0: in sight, 1: beside it, 2: some time
    Q_PROPERTY(bool active MEMBER m_active WRITE setActive NOTIFY changed)                 // false: nothing is loaded yet
    Q_PROPERTY(int fade MEMBER m_fade NOTIFY changed)                                      // ms; -1: the store's
    Q_PROPERTY(bool mipmap MEMBER m_mipmap NOTIFY changed)                                 // shown much smaller than loaded, at least for a while
    Q_PROPERTY(bool away MEMBER m_hidden WRITE setAway NOTIFY changed)                     // not drawn: it is flying between two pages. Unlike opacity 0 it goes on loading
    Q_PROPERTY(int patience MEMBER m_patience WRITE setPatience NOTIFY changed)            // ms the picture of the source before may stay while this one's is on its way; 0: until it is here
    Q_PROPERTY(bool contain MEMBER m_contain WRITE setContain NOTIFY changed)              // the whole picture in the box, not the box full of picture
    Q_PROPERTY(QPointF focusPoint MEMBER m_focusPoint WRITE setFocusPoint NOTIFY changed)  // which part stays in sight when it is cut, 0..1
    Q_PROPERTY(qreal zoom MEMBER m_zoom WRITE setZoom NOTIFY changed)                      // of the picture inside its box
    Q_PROPERTY(QPointF shift MEMBER m_shift WRITE setShift NOTIFY changed)                 // of the picture inside its box, in shares of it
    Q_PROPERTY(qreal brightness MEMBER m_brightness WRITE setBrightness NOTIFY changed)
    Q_PROPERTY(qreal saturation MEMBER m_saturation WRITE setSaturation NOTIFY changed)
    // The box
    Q_PROPERTY(qreal radius MEMBER m_radius WRITE setRadius NOTIFY changed)
    Q_PROPERTY(QColor color MEMBER m_color WRITE setColor NOTIFY changed)                  // under the picture and until it is there
    Q_PROPERTY(QColor colorTo MEMBER m_colorTo WRITE setColorTo NOTIFY changed)            // valid: a gradient from color to this
    Q_PROPERTY(qreal colorAngle MEMBER m_colorAngle WRITE setColorAngle NOTIFY changed)    // CSS degrees: 90 to the right, 180 down
    Q_PROPERTY(QColor line MEMBER m_line WRITE setLine NOTIFY changed)                     // hairline just inside the edge
    Q_PROPERTY(qreal lineWidth MEMBER m_lineWidth WRITE setLineWidth NOTIFY changed)
    Q_PROPERTY(qreal topLight MEMBER m_topLight WRITE setTopLight NOTIFY changed)          // a lit upper edge, 0..1
    Q_PROPERTY(QColor shadow MEMBER m_shadow WRITE setShadow NOTIFY changed)               // transparent: none
    Q_PROPERTY(qreal shadowBlur MEMBER m_shadowBlur WRITE setShadowBlur NOTIFY changed)    // as in CSS
    Q_PROPERTY(QPointF shadowAt MEMBER m_shadowAt WRITE setShadowAt NOTIFY changed)
    Q_PROPERTY(qreal shadowSpread MEMBER m_shadowSpread WRITE setShadowSpread NOTIFY changed)
    Q_PROPERTY(QColor ring MEMBER m_ring WRITE setRing NOTIFY changed)                     // round the box, transparent: none
    Q_PROPERTY(qreal ringWidth MEMBER m_ringWidth WRITE setRingWidth NOTIFY changed)
    Q_PROPERTY(qreal ringGap MEMBER m_ringGap WRITE setRingGap NOTIFY changed)
    // Over the picture. Shades: strength at the edge, first stop, strength there, where it ends (shares of the box)
    Q_PROPERTY(QVector4D shadeLeft MEMBER m_shadeLeft WRITE setShadeLeft NOTIFY changed)
    Q_PROPERTY(QVector4D shadeLow MEMBER m_shadeLow WRITE setShadeLow NOTIFY changed)      // from the lower edge upwards
    Q_PROPERTY(QColor shadeLeftColor MEMBER m_shadeLeftColor WRITE setShadeLeftColor NOTIFY changed)
    Q_PROPERTY(QColor shadeLowColor MEMBER m_shadeLowColor WRITE setShadeLowColor NOTIFY changed)
    Q_PROPERTY(QVector4D feather MEMBER m_feather WRITE setFeather NOTIFY changed)         // goes out to nothing: left from, to; bottom from, to
    Q_PROPERTY(qreal gloss MEMBER m_gloss WRITE setGloss NOTIFY changed)                   // light under the pointer
    Q_PROPERTY(QPointF glossAt MEMBER m_glossAt WRITE setGlossAt NOTIFY changed)           // -1..1 each way
    Q_PROPERTY(qreal progress MEMBER m_progress WRITE setProgress NOTIFY changed)          // 0..1 along the lower edge; below 0: no bar
    Q_PROPERTY(qreal progressHeight MEMBER m_progressHeight WRITE setProgressHeight NOTIFY changed)
    Q_PROPERTY(QColor progressFrom MEMBER m_progressFrom WRITE setProgressFrom NOTIFY changed)
    Q_PROPERTY(QColor progressTo MEMBER m_progressTo WRITE setProgressTo NOTIFY changed)
    // What came of it
    Q_PROPERTY(bool ready READ ready NOTIFY statusChanged)                                 // a picture is shown (perhaps still fading in)
    Q_PROPERTY(bool failed READ failed NOTIFY statusChanged)                               // there is none, or no server
    Q_PROPERTY(bool settled READ settled NOTIFY statusChanged)                             // nothing is loading or fading
    Q_PROPERTY(bool complete READ complete NOTIFY statusChanged)                           // it is shown in full; a finer copy may still come
    Q_PROPERTY(qreal aspect READ aspect NOTIFY statusChanged)                              // of the picture, width to height; 0: not known
public:
    explicit Picture(QQuickItem *parent = nullptr);
    ~Picture() override;

    QString source() const { return m_source; }
    void setSource(const QString &source);
    bool ready() const { return m_have; }
    bool failed() const { return m_failed; }
    bool settled() const { return !m_loading && m_incoming.isNull() && m_mixed >= 1; }
    bool complete() const { return m_have && m_loadedW > 0 && m_incoming.isNull() && m_mixed >= 1; }
    qreal aspect() const { return m_aspect; }
    void setAsk(int v) { if (v == m_ask) return; m_ask = v; emit changed(); request(); }
    void setActive(bool v) { if (v == m_active) return; m_active = v; emit changed(); request(); }
    void setPatience(int v) { set(m_patience, v); }
    void setContain(bool v) { set(m_contain, v); }
    void setAway(bool v) { set(m_hidden, v); }
    void setFocusPoint(QPointF v) { set(m_focusPoint, v); }
    void setZoom(qreal v) { set(m_zoom, v); }
    void setShift(QPointF v) { set(m_shift, v); }
    void setBrightness(qreal v) { set(m_brightness, v); }
    void setSaturation(qreal v) { set(m_saturation, v); }
    void setRadius(qreal v) { set(m_radius, v); }
    void setColor(const QColor &v) { set(m_color, v); }
    void setColorTo(const QColor &v) { set(m_colorTo, v); }
    void setColorAngle(qreal v) { set(m_colorAngle, v); }
    void setLine(const QColor &v) { set(m_line, v); }
    void setLineWidth(qreal v) { set(m_lineWidth, v); }
    void setTopLight(qreal v) { set(m_topLight, v); }
    void setShadow(const QColor &v) { set(m_shadow, v); }
    void setShadowBlur(qreal v) { set(m_shadowBlur, v); }
    void setShadowAt(QPointF v) { set(m_shadowAt, v); }
    void setShadowSpread(qreal v) { set(m_shadowSpread, v); }
    void setRing(const QColor &v) { set(m_ring, v); }
    void setRingWidth(qreal v) { set(m_ringWidth, v); }
    void setRingGap(qreal v) { set(m_ringGap, v); }
    void setShadeLeft(QVector4D v) { set(m_shadeLeft, v); }
    void setShadeLow(QVector4D v) { set(m_shadeLow, v); }
    void setShadeLeftColor(const QColor &v) { set(m_shadeLeftColor, v); }
    void setShadeLowColor(const QColor &v) { set(m_shadeLowColor, v); }
    void setFeather(QVector4D v) { set(m_feather, v); }
    void setGloss(qreal v) { set(m_gloss, v); }
    void setGlossAt(QPointF v) { set(m_glossAt, v); }
    void setProgress(qreal v) { set(m_progress, v); }
    void setProgressHeight(qreal v) { set(m_progressHeight, v); }
    void setProgressFrom(const QColor &v) { set(m_progressFrom, v); }
    void setProgressTo(const QColor &v) { set(m_progressTo, v); }
    Q_INVOKABLE void retry();

signals:
    void sourceChanged();
    void statusChanged();
    void arrived();                                          // another picture starts to come up: the time to start its own movement
    void changed();                                          // any of the plain properties

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    void componentComplete() override;

private:
    struct Mail { QMutex mutex; Picture *item = nullptr; };
    template <typename T> void set(T &field, const T &value) { if (field == value) return; field = value; emit changed(); update(); }
    QSize wanted() const;
    void request();
    void drop();
    void take(QImage image, bool away, quint32 ticket, int width);
    bool advance(float dt);
    QVector4D uv(qreal aspect, qreal zoom) const;

    QString m_source;
    int m_ask = 0, m_urgency = 0, m_fade = -1, m_patience = 0, m_askedW = 0, m_loadedW = 0;
    bool m_active = true, m_mipmap = false, m_contain = false, m_hidden = false, m_loading = false, m_failed = false, m_away = false, m_have = false;
    QPointF m_focusPoint{0.5, 0.5}, m_shift, m_shadowAt{0, 8}, m_glossAt;
    qreal m_zoom = 1, m_brightness = 1, m_saturation = 1, m_radius = 0, m_colorAngle = 90, m_lineWidth = 1, m_topLight = 0, m_shadowBlur = 24, m_shadowSpread = 0;
    qreal m_ringWidth = 2, m_ringGap = 0, m_gloss = 0, m_progress = -1, m_progressHeight = 3;
    QColor m_color{Qt::transparent}, m_colorTo, m_line{Qt::transparent}, m_shadow{Qt::transparent}, m_ring{Qt::transparent};
    QColor m_shadeLeftColor{0x0c, 0x0f, 0x15}, m_shadeLowColor{0x07, 0x09, 0x0d}, m_progressFrom{0xe0, 0xa0, 0x31}, m_progressTo{0xff, 0xd5, 0x8c};
    QVector4D m_shadeLeft, m_shadeLow, m_feather;

    quint32 m_ticket = 0;
    std::shared_ptr<std::atomic<bool>> m_dropped;
    std::shared_ptr<Mail> m_mail;
    QImage m_incoming;                                       // made, not yet given to the render thread
    bool m_same = false, m_clear = false;                    // m_incoming is the same picture, only finer; nothing is to be shown
    bool m_waits = false;                                    // the texture is still on its way up
    bool m_anew = false;                                     // what was shown before belongs to something else
    float m_mixed = 1;
    qreal m_aspect = 0, m_aspectNow = 0, m_aspectBefore = 0, m_zoomLeft = 1, m_zoomBefore = 1;     // of the one loaded, drawn, leaving
    FrameClock m_clock;
    QTimer m_settle;                                         // sizes that change: asked for once it stands still
};
