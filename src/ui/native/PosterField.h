#pragma once
#include "PosterLoader.h"
#include "Ticker.h"
#include "WallCard.h"
#include "WallMaterial.h"
#include <QHash>
#include <QJsonArray>
#include <QMutex>
#include <QPointer>
#include <QQuickItem>
#include <QThreadPool>
#include <QTimer>
#include <QtQml/qqmlregistration.h>
#include <deque>
#include <vector>

class PosterField;

// A value on its way from one place to another in a given time.
struct Tween
{
    float value = 0, from = 0, to = 0, at = 0, span = 0;
    void set(float v) { value = from = to = v; at = span = 0; }
    void aim(float goal, float seconds) { if (goal == to) return; from = value; to = goal; at = 0; span = seconds; }
    template <typename Curve> bool step(float dt, Curve curve)
    {
        if (value == to && at >= span) return false;
        at = std::min(at + dt, span);
        value = at >= span ? to : from + (to - from) * curve(at / span);
        return true;
    }
};

// The pictures and texts made on other threads wait here until the field takes them, also when it
// has gone away meanwhile.
struct Mailbox
{
    struct Letter { bool label = false, dropped = false, noServer = false; int slot = 0; quint32 ticket = 0; quint64 epoch = 0; QImage image; PaintedLabel painted; int width = 0; };
    void post(Letter &&letter);
    void close() { QMutexLocker lock(&mutex); field = nullptr; }
    QMutex mutex;
    QVector<Letter> letters;
    PosterField *field = nullptr;
    bool told = false;
};

class PosterField : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    // What the wall is like
    Q_PROPERTY(PosterLoader *loader READ loader WRITE setLoader NOTIFY loaderChanged)     // the client's own unless another is set
    Q_PROPERTY(qreal edge MEMBER m_edge WRITE setEdge NOTIFY layoutChanged)
    Q_PROPERTY(qreal gap MEMBER m_gap WRITE setGap NOTIFY layoutChanged)
    Q_PROPERTY(qreal leastWidth MEMBER m_least WRITE setLeastWidth NOTIFY layoutChanged)
    Q_PROPERTY(qreal captionHeight MEMBER m_caption WRITE setCaptionHeight NOTIFY layoutChanged)
    Q_PROPERTY(qreal rowGap MEMBER m_rowGap WRITE setRowGap NOTIFY layoutChanged)
    Q_PROPERTY(qreal topPad MEMBER m_topPad WRITE setTopPad NOTIFY layoutChanged)
    Q_PROPERTY(qreal bottomPad MEMBER m_bottomPad WRITE setBottomPad NOTIFY layoutChanged)
    Q_PROPERTY(QStringList families READ families WRITE setFamilies NOTIFY styleChanged)
    Q_PROPERTY(QColor accent READ accent WRITE setAccent NOTIFY styleChanged)
    Q_PROPERTY(QColor accentHi READ accentHi WRITE setAccentHi NOTIFY styleChanged)
    Q_PROPERTY(QColor accentDeep READ accentDeep WRITE setAccentDeep NOTIFY styleChanged)
    Q_PROPERTY(int effects MEMBER m_effects WRITE setEffects NOTIFY styleChanged)        // 0: no foil and no leaning, 1: all
    Q_PROPERTY(qreal zoom MEMBER m_zoom WRITE setZoom NOTIFY layoutChanged)              // the scale of the page round it: pictures and texts are made that much finer
    Q_PROPERTY(qreal veilAt READ veilAt WRITE setVeilAt NOTIFY styleChanged)             // y where the cards are gone under the top of the page; they grow dim over the 30 below it
    Q_PROPERTY(qreal veil READ veil WRITE setVeil NOTIFY styleChanged)                   // how much of that is seen, 0..1
    Q_PROPERTY(Motion motion MEMBER m_motion NOTIFY styleChanged)                        // Calm: no tilt, no leaning, no waves; Off: short fades only
    // What moves
    Q_PROPERTY(qreal scrollY READ scrollY WRITE setScrollY NOTIFY scrollYChanged)
    Q_PROPERTY(bool busy MEMBER m_busy WRITE setBusy NOTIFY busyChanged)                 // another page is over it: nothing lifts
    Q_PROPERTY(int focusIndex READ focusIndex WRITE setFocusIndex NOTIFY focusIndexChanged)
    Q_PROPERTY(bool focusLift MEMBER m_focusLift WRITE setFocusLift NOTIFY focusLiftChanged)   // the focus came by keys: its card lifts
    // What came of it
    Q_PROPERTY(int count READ count NOTIFY layoutChanged)
    Q_PROPERTY(int columns READ columns NOTIFY layoutChanged)
    Q_PROPERTY(qreal cardWidth READ cardWidth NOTIFY layoutChanged)
    Q_PROPERTY(qreal posterHeight READ posterHeight NOTIFY layoutChanged)
    Q_PROPERTY(qreal contentHeight READ contentHeight NOTIFY layoutChanged)
    Q_PROPERTY(QVariantList heads READ heads NOTIFY layoutChanged)                       // {label, count, y}: drawn by QML
    Q_PROPERTY(int hoverIndex READ hoverIndex NOTIFY hoverIndexChanged)
    Q_PROPERTY(bool filled READ filled NOTIFY filledChanged)                             // every card in sight has its picture and its texts
public:
    enum Change { Quiet, Enter, Reorder };        // same place, newer data | the page comes in | another filter or order
    Q_ENUM(Change)
    enum Motion { Full, Calm, Off };
    Q_ENUM(Motion)

    explicit PosterField(QQuickItem *parent = nullptr);
    ~PosterField() override;

    Q_INVOKABLE void setCards(const QJsonArray &cards, Change change, qreal scrollY = 0, int focus = 0);
    void setCards(std::vector<WallCard> cards, Change change, qreal scrollY, int focus);
    Q_INVOKABLE QRectF cardRect(int index) const;      // in the item, where it stands at rest
    Q_INVOKABLE QRectF posterRect(int index) const;
    Q_INVOKABLE void setAway(const QString &key, bool away);    // its poster is flying between two pages
    Q_INVOKABLE bool has(const QString &key) const { const int at = m_tenant.value(key, -1); return at >= 0 && m_slots[size_t(at)].posterIn[0]; }     // its poster is in the textures
    Q_INVOKABLE int indexAt(qreal x, qreal y) const;
    Q_INVOKABLE int indexOf(const QString &key) const;
    Q_INVOKABLE QString keyAt(int index) const { return index >= 0 && index < count() ? m_cards[size_t(index)].key : QString(); }
    Q_INVOKABLE bool move(int dx, int dy);             // the arrow keys; false: nowhere to go that way
    Q_INVOKABLE qreal scrollFor(int index, qreal above, qreal below) const;   // where the wall has to stand to show it whole
    Q_INVOKABLE void retry(const QString &server = {});         // the server is back: asks again for what it did not answer
    Q_INVOKABLE void release();                        // the page is gone for a while: gives the pictures' memory back

    PosterLoader *loader() const { return m_loader; }
    void setLoader(PosterLoader *loader);
    int count() const { return int(m_cards.size()); }
    int columns() const { return m_columns; }
    qreal cardWidth() const { return m_cardW; }
    qreal posterHeight() const { return m_posterH; }
    qreal contentHeight() const { return m_contentH; }
    QVariantList heads() const { return m_heads; }
    bool laidOut() const { return !m_rows.empty() || !count(); }     // false while the page is only being made
    qreal scrollY() const { return m_scrollY; }
    qreal topPad() const { return m_topPad; }
    qreal bottomPad() const { return m_bottomPad; }
    void setScrollY(qreal y);
    int focusIndex() const { return m_focus; }
    void setFocusIndex(int index);
    int hoverIndex() const { return m_hover; }
    bool filled() const { return m_filled; }
    void setBusy(bool busy);
    void setFocusLift(bool lift);
    void setEffects(int level) { if (level == m_effects) return; m_effects = level; emit styleChanged(); wake(); }
    QStringList families() const { return m_style.families; }
    void setFamilies(const QStringList &families) { m_style.families = families; restyle(); }
    QColor accent() const { return m_look.accent; }
    QColor accentHi() const { return m_look.accentHi; }
    QColor accentDeep() const { return m_look.accentDeep; }
    void setAccent(const QColor &c) { if (c == m_look.accent) return; m_look.accent = m_style.accent = c; restyle(); }
    void setAccentHi(const QColor &c) { if (c == m_look.accentHi) return; m_look.accentHi = c; emit styleChanged(); update(); }
    void setAccentDeep(const QColor &c) { if (c == m_look.accentDeep) return; m_look.accentDeep = c; emit styleChanged(); update(); }
    qreal veilAt() const { return m_look.veilFrom; }
    void setVeilAt(qreal v) { if (float(v) == m_look.veilFrom) return; m_look.veilFrom = float(v); m_look.veilTo = float(v) + 30; emit styleChanged(); update(); }
    qreal veil() const { return m_look.veil; }
    void setVeil(qreal v) { if (float(v) == m_look.veil) return; m_look.veil = float(v); emit styleChanged(); update(); }
    void setZoom(qreal v) { if (v == m_zoom || v <= 0) return; m_zoom = v; m_dpr = m_windowDpr * v; layout(); }
    void setEdge(qreal v) { relay(m_edge, v); }
    void setGap(qreal v) { relay(m_gap, v); }
    void setLeastWidth(qreal v) { relay(m_least, v); }
    void setCaptionHeight(qreal v) { relay(m_caption, v); }
    void setRowGap(qreal v) { relay(m_rowGap, v); }
    void setTopPad(qreal v) { relay(m_topPad, v); }
    void setBottomPad(qreal v) { relay(m_bottomPad, v); }

    // One frame of everything that moves. True: there is more to come. The ticker calls it; tests may.
    bool advance(float dt);
    void setManualClock(bool manual) { m_manual = manual; }
    int waiting() const { return m_asked + int(m_ready.size()) + int(m_toAsk.size()); }      // pictures and texts not on the card yet
    struct Numbers { int layers = 0, cards = 0, quads = 0; QSize poster, label; qint64 bytes = 0; double fillUs = 0; };
    Numbers numbers() const { return m_numbers; }

signals:
    void loaderChanged();
    void layoutChanged();
    void styleChanged();
    void scrollYChanged();
    void busyChanged();
    void focusLiftChanged();
    void focusIndexChanged();
    void hoverIndexChanged();
    void filledChanged();
    void peeked(int index);                            // rested on or reached: the strip below shows it
    void opened(int index);
    void menuAsked(int index, QPointF at);
    void unsupported();                                // this graphics driver has no texture arrays (or too few layers): show the web page instead
    void texturesRenewed();                            // a sprite that shows one of the posters has to take hold of the new ones

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void itemChange(ItemChange change, const ItemChangeData &data) override;
    void componentComplete() override;
    void hoverEnterEvent(QHoverEvent *event) override { hoverMoveEvent(event); }
    void hoverMoveEvent(QHoverEvent *event) override;
    void hoverLeaveEvent(QHoverEvent *event) override;
    void wheelEvent(QWheelEvent *event) override;
    void mousePressEvent(QMouseEvent *event) override;
    void mouseMoveEvent(QMouseEvent *event) override;
    void mouseDoubleClickEvent(QMouseEvent *event) override;
    void mouseReleaseEvent(QMouseEvent *event) override;
    void mouseUngrabEvent() override;

private:
    friend struct Mailbox;
    friend class PosterSprite;

    // A layer of the textures and the card that has it, with everything of the card that moves.
    static constexpr float FlowTime = 0.52f, RiseTime = 0.42f, DealTime = 0.54f, LiftTime = 0.19f, FadeTime = 0.26f;
    struct Slot {
        QString key;                                   // empty: free
        WallCard card;
        int index = -1;                                // in the wall; -1: not in it (any more)
        QPointF at;                                    // in the content
        quint64 used = 0;                              // the last frame it was in sight
        int from = -1;                                 // its layer in the textures shown, when it has moved for the ones coming; -1: the same
        quint32 ticket = 0, labelTicket = 0;           // another one with every new tenant (or new texts): a late picture finds the door shut
        std::shared_ptr<std::atomic<bool>> dropped;
        bool posterAsked = false, queued = false;
        bool posterIn[2] = {}, labelIn[2] = {};        // in the textures shown, in the ones coming
        bool former = false;                           // the poster shown is the one the card had before: its own is on its way
        qint64 failedAt = 0;
        bool noPicture = false, noServer = false, away = false, leaving = false;
        int askedW = 0; quint64 askedEpoch = 0;        // what the texts were last asked for; 0: they have to be made anew
        int labelW[2] = {};                            // device pixels the texts in the textures were made for
        PaintedLabel label[2];                         // the measures only; the image is gone to the texture
        Tween lift, ring, press, ready, texts, gone;
        float px = 0, py = 0, wantX = 0, wantY = 0;
        QPointF flow;                                  // a reorder: how far from its place it started
        float flowAt = FlowTime, comeAt = 0, comeSpan = 0;     // seconds; comeAt < 0 while it waits its turn
        enum Come { Rises, Dealt, Fades } come = Rises; // from below; standing up, the page's entrance; where it is
    };
    struct Row { qreal y = 0, height = 0; int first = 0, many = 0; };

    void relay(qreal &field, qreal value) { if (field == value) return; field = value; layout(); }
    void restyle();
    void layout();
    void sizeTextures();
    void shrink(int layers);
    void giveBack();
    int layerOf(int slot) const { const int from = m_slots[size_t(slot)].from; return from < 0 ? slot : from; }
    void occupy();
    void want(int slot);
    bool lacksPoster(const Slot &slot) const;
    void askSome();
    void ask(int slot);
    void askLabel(int slot);
    void vacate(Slot &slot);
    void readLetters();
    void handOver(float dt);
    void flip();
    void rehover();
    void setHover(int index);
    void wake();
    int rowAt(qreal y) const;
    int textHeight() const { return int(m_caption + m_rowGap) - 4; }        // two lines of title reach into the gap below the row
    qreal snap(qreal v) const { return std::round(v * m_dpr) / m_dpr; }
    qreal shownY() const { return snap(m_scrollY); }
    QPointF placeOf(int index) const;
    bool inSight(const Slot &slot, qreal margin = 0) const;
    void draw(WallNode *node);

    // what is shown
    std::vector<WallCard> m_cards;
    QHash<QString, int> m_where;
    std::vector<Row> m_rows;
    QVector<int> m_rowOf;
    QVariantList m_heads;
    // layout
    qreal m_edge = 24, m_gap = 16, m_least = 144, m_caption = 76, m_rowGap = 14, m_topPad = 30, m_bottomPad = 20;
    qreal m_cardW = 0, m_posterH = 0, m_contentH = 0, m_windowDpr = 1, m_zoom = 1, m_dpr = 1;     // m_dpr: device pixels to one of the item's own
    int m_columns = 1;
    // textures
    std::vector<Slot> m_slots;
    QHash<QString, int> m_tenant;
    QSize m_posterLayer[2], m_labelLayer[2];           // of the textures shown, of the ones coming
    int m_layers[2] = {};
    quint64 m_serial = 0, m_epoch = 0, m_shownEpoch = 0;             // different while the next textures are being filled
    quint32 m_tickets = 0;
    int m_failures = 0;                                // textures that could not be made, in a row
    bool m_givingBack = false;
    float m_epochAge = 0;
    QVector<Mailbox::Letter> m_ready;                  // made, not yet given to the render thread
    QVector<LayerTexture::Upload> m_out[2][2];         // [shown, coming][poster, label]
    std::weak_ptr<WallTextures> m_textures;            // the nodes hold them; only the render thread may let go of the last one
    bool m_hadNode = false;
    int m_asked = 0;
    std::shared_ptr<Mailbox> m_mail;
    QThreadPool m_painters;
    QPointer<PosterLoader> m_loader;
    // state
    LabelStyle m_style;
    WallLook m_look;
    qreal m_scrollY = 0, m_lastY = 0;
    float m_speed = 0, m_lean = 0;
    int m_effects = 1, m_focus = -1, m_hover = -1, m_pressed = -1;
    bool m_selectOnly = false;
    Motion m_motion = Full;
    bool m_busy = false, m_focusLift = false, m_manual = false, m_filled = false, m_unsupported = false;
    QPointF m_pointer, m_pointerAt;            // in here, in the window
    bool m_pointerIn = false, m_still = false;
    quint64 m_frame = 0;
    QTimer m_rest, m_hold;
    QPointF m_pressAt;
    std::unique_ptr<FrameClock> m_clock;
    QElapsedTimer m_age;
    std::vector<int> m_order;
    std::deque<int> m_toAsk;                           // layers whose picture and texts are to be asked for, a few a frame
    int m_firstRow = -1, m_lastRow = -1;
    Numbers m_numbers;
};

// One poster of a field drawn elsewhere in the window, from the same texture: the picture that flies
// to the page of a work starts with nothing to load. The card stays pinned while the sprite holds it.
class PosterSprite : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(PosterField *field MEMBER m_field WRITE setField NOTIFY changed)
    Q_PROPERTY(QString key MEMBER m_key WRITE setKey NOTIFY changed)
    Q_PROPERTY(qreal radius MEMBER m_radius WRITE setRadius NOTIFY changed)
    Q_PROPERTY(qreal lift MEMBER m_lift WRITE setLift NOTIFY changed)
    Q_PROPERTY(qreal foil MEMBER m_foil WRITE setFoil NOTIFY changed)
    Q_PROPERTY(qreal turn MEMBER m_turn WRITE setTurn NOTIFY changed)       // degrees about the upright axis
public:
    explicit PosterSprite(QQuickItem *parent = nullptr) : QQuickItem(parent) { setFlag(ItemHasContents); }
    void setField(PosterField *field)
    {
        if (m_field) disconnect(m_field, nullptr, this, nullptr);
        m_field = field;
        if (field) connect(field, &PosterField::texturesRenewed, this, [this] { update(); });
        touch();
    }
    void setKey(const QString &key) { m_key = key; touch(); }
    void setRadius(qreal v) { m_radius = v; touch(); }
    void setLift(qreal v) { m_lift = v; touch(); }
    void setFoil(qreal v) { m_foil = v; touch(); }
    void setTurn(qreal v) { m_turn = v; touch(); }
signals:
    void changed();
protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;
    void geometryChange(const QRectF &now, const QRectF &before) override { QQuickItem::geometryChange(now, before); update(); }
private:
    void touch() { emit changed(); update(); }
    QPointer<PosterField> m_field;
    QString m_key;
    qreal m_radius = 8, m_lift = 0, m_foil = 0, m_turn = 0;
};
