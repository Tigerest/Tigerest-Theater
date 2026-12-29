#include "PosterField.h"
#include "NativeKit.h"
#include "Ticker.h"
#include <QEasingCurve>
#include <QGuiApplication>
#include <QHoverEvent>
#include <QJsonArray>
#include <QMouseEvent>
#include <QQuickWindow>
#include <QScreen>
#include <QStyleHints>
#include <array>
#include <cmath>

namespace {

// Everything a flat card can do in space, as a map from its own plane to the screen's:
// x' = (a x + b y + c) / (g x + h y + i). Three by three, by rows.
struct Flat
{
    float m[9] = {1, 0, 0, 0, 1, 0, 0, 0, 1};
    static Flat shift(float x, float y) { return {{1, 0, x, 0, 1, y, 0, 0, 1}}; }
    static Flat scale(float s) { return {{s, 0, 0, 0, s, 0, 0, 0, 1}}; }
    // CSS: perspective(away) rotate3d(ax, ay, 0, degrees). What turns towards the viewer grows.
    static Flat turn(float ax, float ay, float degrees, float away)
    {
        const float length = std::hypot(ax, ay);
        if (length < 1e-6f || std::abs(degrees) < 1e-4f) return {};
        ax /= length; ay /= length;
        const float angle = degrees * float(M_PI) / 180, c = std::cos(angle), s = std::sin(angle), k = 1 - c;
        return {{c + k * ax * ax, k * ax * ay, 0, k * ax * ay, c + k * ay * ay, 0, s * ay / away, -s * ax / away, 1}};
    }
    Flat operator*(const Flat &o) const
    {
        Flat r;
        for (int y = 0; y < 3; ++y) for (int x = 0; x < 3; ++x)
            r.m[y * 3 + x] = m[y * 3] * o.m[x] + m[y * 3 + 1] * o.m[3 + x] + m[y * 3 + 2] * o.m[6 + x];
        return r;
    }
    Flat about(float x, float y) const { return shift(x, y) * *this * shift(-x, -y); }
};

float outBack(float t) { t -= 1; return 1 + t * t * (2.2f * t + 1.2f); }
float mix(float a, float b, float t) { return a + (b - a) * t; }

// cubic-bezier(.2,.8,.2,1), the page's own curve, looked up.
float soft(float t)
{
    static const auto table = [] {
        std::array<float, 129> all{};
        QEasingCurve curve(QEasingCurve::BezierSpline);
        curve.addCubicBezierSegment({.2, .8}, {.2, 1}, {1, 1});
        for (int at = 0; at <= 128; ++at) all[size_t(at)] = float(curve.valueForProgress(at / 128.0));
        return all;
    }();
    const float at = std::clamp(t, 0.f, 1.f) * 128;
    const int low = std::min(int(at), 127);
    return mix(table[size_t(low)], table[size_t(low) + 1], at - low);
}

WallVertex *quad(WallVertex *to, const Flat &m, const QRectF &rect, QPointF middle, float kind, float layer, const QRectF &uv, float halfW, float halfH, const float (&a)[4], const float (&b)[4])
{
    for (int corner = 0; corner < 4; ++corner, ++to) {
        const float x = float(corner & 1 ? rect.right() : rect.left()), y = float(corner & 2 ? rect.bottom() : rect.top());
        to->x = m.m[0] * x + m.m[1] * y + m.m[2];
        to->y = m.m[3] * x + m.m[4] * y + m.m[5];
        to->z = 0;
        to->w = m.m[6] * x + m.m[7] * y + m.m[8];
        to->u = float(corner & 1 ? uv.right() : uv.left());
        to->v = float(corner & 2 ? uv.bottom() : uv.top());
        to->layer = layer; to->kind = kind;
        to->px = x - float(middle.x()); to->py = y - float(middle.y());
        to->bw = halfW; to->bh = halfH;
        memcpy(to->a, a, sizeof a);
        memcpy(to->b, b, sizeof b);
    }
    return to;
}

}

void Mailbox::post(Letter &&letter)
{
    QMutexLocker lock(&mutex);
    if (!field) return;
    letters.append(std::move(letter));
    // Told once for all that comes before it looks: a wall of posters must not mean a wall of events.
    if (!told) { told = true; QMetaObject::invokeMethod(field, [f = field] { f->wake(); }, Qt::QueuedConnection); }
}

PosterField::PosterField(QQuickItem *parent) : QQuickItem(parent), m_mail(std::make_shared<Mailbox>())
{
    setFlag(ItemHasContents);
    setAcceptHoverEvents(true);
    setAcceptedMouseButtons(Qt::LeftButton | Qt::RightButton);
    m_mail->field = this;
    readyForLabels();
    m_painters.setMaxThreadCount(std::clamp(QThread::idealThreadCount() / 4, 1, 3));
    m_painters.setThreadPriority(QThread::LowPriority);
    m_look = {QColor(0xff, 0xb6, 0x38), QColor(0xff, 0xd5, 0x8c), QColor(0xe0, 0xa0, 0x31), QColor(0x17, 0x1a, 0x21)};
    m_style.families = NativeKit::instance()->families();
    m_age.start();
    // A long touch asks for the same menu as the right button. Stop before
    // release so a held poster cannot open its work as well as its menu.
    m_hold.setSingleShot(true);
    connect(&m_hold, &QTimer::timeout, this, [this] {
        const int index = std::exchange(m_pressed, -1);
        wake();
        if (index < 0 || m_busy || !isVisible() || index != indexAt(m_pressAt.x(), m_pressAt.y())) return;
        setFocusIndex(index);
        emit menuAsked(index, m_pressAt);
    });
    m_rest.setSingleShot(true);
    m_rest.setInterval(280);
    connect(&m_rest, &QTimer::timeout, this, [this] { if (m_hover >= 0) { setFocusIndex(m_hover); emit peeked(m_hover); } });
    m_clock = std::make_unique<FrameClock>(this, [this](float dt) { return advance(dt); });
    setLoader(PosterLoader::shared());
}

PosterField::~PosterField()
{
    m_mail->close();
    for (Slot &slot : m_slots) if (slot.dropped) *slot.dropped = true;
    m_painters.clear();
    m_painters.waitForDone();
}

// ---- layout ---------------------------------------------------------------------------------

void PosterField::setLoader(PosterLoader *loader)
{
    if (loader == m_loader) return;
    if (m_loader) disconnect(m_loader, nullptr, this, nullptr);
    m_loader = loader;
    if (loader) connect(loader, &PosterLoader::serverBack, this, &PosterField::retry);
    emit loaderChanged();
}

void PosterField::componentComplete() { QQuickItem::componentComplete(); layout(); }

void PosterField::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    if (now.width() != before.width()) layout();
    else if (now.height() != before.height()) { sizeTextures(); m_firstRow = -1; occupy(); wake(); }
}

void PosterField::itemChange(ItemChange change, const ItemChangeData &data)
{
    if (change == ItemSceneChange && data.window) { m_windowDpr = data.window->effectiveDevicePixelRatio(); m_dpr = m_windowDpr * m_zoom; layout(); }
    else if (change == ItemDevicePixelRatioHasChanged && data.realValue != m_windowDpr) { m_windowDpr = data.realValue; m_dpr = m_windowDpr * m_zoom; layout(); }
    else if (change == ItemVisibleHasChanged) { if (data.boolValue) { if (!m_epoch) layout(); wake(); } else { m_pointerIn = false; m_speed = 0; setHover(-1); } }
    QQuickItem::itemChange(change, data);
}

void PosterField::layout()
{
    if (!isComponentComplete() || width() <= 0) return;
    const qreal inner = width() - m_edge * 2;
    m_columns = std::max(2, int(std::floor((inner + m_gap) / (m_least + m_gap))));
    m_cardW = std::floor((inner - m_gap * (m_columns - 1)) / m_columns);
    m_posterH = std::round(m_cardW * 1.5 * m_dpr) / m_dpr;          // the caption begins on a whole device pixel
    const qreal rowHeight = m_posterH + m_caption + m_rowGap;
    m_rows.clear(); m_heads.clear();
    m_rowOf.resize(count());
    qreal y = m_topPad;
    QString group;
    for (int at = 0; at < count(); ++at) {
        const QString &label = m_cards[size_t(at)].group;
        const bool turned = label != group;
        if (turned) {
            group = label;
            if (!label.isEmpty()) {
                int many = 0;
                while (at + many < count() && m_cards[size_t(at + many)].group == label) ++many;
                m_heads.append(QVariantMap{{QStringLiteral("label"), label}, {QStringLiteral("count"), many}, {QStringLiteral("y"), y}});
                y += 46;
            }
        }
        if (m_rows.empty() || turned || m_rows.back().many == m_columns) { m_rows.push_back({snap(y), rowHeight, at, 0}); y += rowHeight; }
        ++m_rows.back().many;
        m_rowOf[at] = int(m_rows.size()) - 1;
    }
    m_contentH = y + m_bottomPad;
    const int wide = int(std::floor(m_cardW * m_dpr));
    if (wide != m_style.width || m_dpr != m_style.dpr || textHeight() != m_style.captionHeight) {
        m_style.width = wide; m_style.dpr = m_dpr; m_style.captionHeight = textHeight();
        for (Slot &slot : m_slots) slot.askedW = 0;
    }
    sizeTextures();
    m_firstRow = -1;
    occupy();
    emit layoutChanged();
    wake();
}

// How large a layer has to be and how many. The width goes up in steps, so that a window drawn wider
// by hand does not mean new textures at every pixel.
void PosterField::sizeTextures()
{
    if (m_cardW <= 0 || height() <= 0) return;
    const int wide = (int(std::ceil(m_cardW * m_dpr)) + 15) / 16 * 16;
    const QSize poster(wide, qRound(wide * 1.5)), label(wide, int(std::ceil(LabelStyle::layerHeight(textHeight()) * m_dpr)));
    const int rows = int(std::ceil(height() / (m_posterH + m_caption + m_rowGap))) + 3;       // one cut at each edge, one beyond each
    int layers = (rows * m_columns + m_columns + 7) / 8 * 8;                                  // and a row for the ones that are leaving
    const bool gl = window() && window()->rendererInterface()->graphicsApi() == QSGRendererInterface::OpenGL;
    layers = std::min(layers, gl ? 256 : 1024);                                               // OpenGL promises 256 layers, no more
    // Layers are given back when half of them would do: many small cards and then few large ones would be a gigabyte.
    if (layers * 2 > int(m_slots.size())) layers = std::max(layers, int(m_slots.size()));
    const int newest = m_epoch == m_shownEpoch ? 0 : 1;
    if (m_epoch && poster == m_posterLayer[newest] && label == m_labelLayer[newest] && layers == m_layers[newest]) return;
    if (layers < int(m_slots.size())) shrink(layers);
    m_slots.resize(size_t(layers));
    m_style.layer = label;
    m_epoch = ++m_serial;
    // The first textures are shown at once. Later ones are filled beside those in use and take over when what is in sight is there.
    const int to = m_shownEpoch ? 1 : 0;
    if (!m_shownEpoch) m_shownEpoch = m_epoch;
    m_posterLayer[to] = poster; m_labelLayer[to] = label; m_layers[to] = layers;
    m_out[to][0].clear(); m_out[to][1].clear();
    m_epochAge = 0;
    for (Slot &slot : m_slots) {
        slot.posterIn[to] = slot.labelIn[to] = false;
        slot.posterAsked = false;
    }
    for (int at = 0; at < int(m_slots.size()); ++at) if (!m_slots[size_t(at)].key.isEmpty()) want(at);
}

// What is in sight above the last layer that stays moves down into those of cards nobody sees. In the textures shown it keeps its
// place until the new ones take over.
void PosterField::shrink(int layers)
{
    const auto needed = [this](const Slot &slot) {
        if (slot.key.isEmpty()) return false;
        if (slot.leaving || slot.away) return true;
        if (slot.index < 0 || m_rows.empty()) return false;
        const qreal y = placeOf(slot.index).y() - shownY();
        return y < height() && y + m_posterH + m_caption > 0;
    };
    int to = 0;
    for (int at = layers; at < int(m_slots.size()); ++at) {
        Slot &old = m_slots[size_t(at)];
        if (old.key.isEmpty()) continue;
        if (needed(old)) while (to < layers && needed(m_slots[size_t(to)])) ++to;
        if (to >= layers || !needed(old)) { vacate(old); continue; }
        Slot &slot = m_slots[size_t(to)];
        vacate(slot);
        if (old.dropped) *old.dropped = true;
        const quint32 ticket = slot.ticket, labelTicket = slot.labelTicket;
        const bool queued = slot.queued;
        slot = std::exchange(old, Slot());
        slot.ticket = ticket; slot.labelTicket = labelTicket; slot.queued = queued;
        slot.dropped.reset();
        if (slot.from < 0) slot.from = at;
        m_tenant.insert(slot.key, to);
    }
    m_ready.removeIf([layers](const Mailbox::Letter &one) { return one.slot >= layers; });
}

int PosterField::rowAt(qreal y) const
{
    auto it = std::upper_bound(m_rows.begin(), m_rows.end(), y, [](qreal v, const Row &row) { return v < row.y; });
    return int(it - m_rows.begin()) - 1;               // -1: above the first
}

QPointF PosterField::placeOf(int index) const
{
    const Row &row = m_rows[size_t(m_rowOf[index])];
    return {snap(m_edge + (index - row.first) * (m_cardW + m_gap)), row.y};
}

bool PosterField::inSight(const Slot &slot, qreal margin) const
{
    const qreal y = slot.at.y() - shownY();
    return y < height() + margin && y + m_posterH + m_caption > -margin;
}

// ---- which card has which layer -------------------------------------------------------------

void PosterField::vacate(Slot &slot)
{
    if (slot.dropped) *slot.dropped = true;
    if (!slot.key.isEmpty()) m_tenant.remove(slot.key);
    const bool queued = slot.queued;
    slot = Slot();
    slot.ticket = ++m_tickets; slot.labelTicket = ++m_tickets; slot.queued = queued;
}

void PosterField::occupy()
{
    if (m_rows.empty() || m_slots.empty() || height() <= 0) return;
    const qreal beside = m_rows[0].height;
    const int firstRow = std::max(0, rowAt(m_scrollY - beside)), lastRow = std::max(0, rowAt(m_scrollY + height() + beside));
    if (firstRow == m_firstRow && lastRow == m_lastRow) return;
    m_firstRow = firstRow; m_lastRow = lastRow;
    const int from = m_rows[size_t(firstRow)].first, to = m_rows[size_t(lastRow)].first + m_rows[size_t(lastRow)].many;
    const int middle = std::max(0, rowAt(m_scrollY + height() / 2));
    // The cards in the middle of the window first: they get the layers, and their pictures are asked for first.
    std::vector<int> wanted;
    for (int away = 0; middle - away >= firstRow || middle + away <= lastRow; ++away)
        for (int row : {middle - away, middle + away}) {
            if (row < firstRow || row > lastRow || (away == 0 && row != middle)) continue;
            for (int at = 0; at < m_rows[size_t(row)].many; ++at) wanted.push_back(m_rows[size_t(row)].first + at);
            if (away == 0) break;
        }
    for (int index : wanted) {
        const WallCard &card = m_cards[size_t(index)];
        int at = m_tenant.value(card.key, -1);
        if (at < 0) {
            // The layer that has been out of sight the longest. One that is on its way out keeps its own.
            quint64 oldest = ~quint64(0);
            for (int one = 0; one < int(m_slots.size()); ++one) {
                const Slot &slot = m_slots[size_t(one)];
                if (slot.key.isEmpty()) { at = one; break; }
                if (slot.leaving || slot.away || (slot.index >= from && slot.index < to) || slot.used >= oldest) continue;
                oldest = slot.used; at = one;
            }
            if (at < 0) continue;                       // more cards than layers: this one stays a dark frame for now
            vacate(m_slots[size_t(at)]);
            m_slots[size_t(at)].key = card.key;
            m_slots[size_t(at)].card = card;
            m_tenant.insert(card.key, at);
        }
        Slot &slot = m_slots[size_t(at)];
        slot.index = index; slot.at = placeOf(index); slot.leaving = false; slot.gone.set(0);
        if (slot.noPicture && m_age.elapsed() - slot.failedAt > 5000) slot.noPicture = slot.posterAsked = false;      // scrolled to again: another try
        want(at);
    }
    for (int at = 0; at < int(m_slots.size()); ++at) if (!m_slots[size_t(at)].key.isEmpty() && m_slots[size_t(at)].index >= 0 && m_slots[size_t(at)].askedW == 0) want(at);
    // Those beyond stay where they are as long as nobody needs their layer; they only have to know their place.
    for (Slot &slot : m_slots) if (slot.index >= 0 && slot.index < count() && !slot.leaving) slot.at = placeOf(slot.index);
}

bool PosterField::lacksPoster(const Slot &slot) const
{
    return !slot.posterAsked && !slot.card.poster.isEmpty() && (m_epoch == m_shownEpoch ? !slot.posterIn[0] || slot.former : !slot.posterIn[1]);
}

void PosterField::want(int at)
{
    Slot &slot = m_slots[size_t(at)];
    if (slot.queued || !(lacksPoster(slot) || slot.askedW != m_style.width || slot.askedEpoch != m_epoch)) return;
    slot.queued = true;
    m_toAsk.push_back(at);
}

// Starting a thread's work costs too, and a new row of fifteen cards is thirty of them: a few a frame.
// Cards that have gone by meanwhile are passed over; they ask again when they come back.
void PosterField::askSome()
{
    for (int many = 8; many > 0 && !m_toAsk.empty();) {
        const int at = m_toAsk.front();
        m_toAsk.pop_front();
        if (at >= int(m_slots.size())) continue;
        Slot &slot = m_slots[size_t(at)];
        slot.queued = false;
        if (slot.key.isEmpty() || !(slot.leaving || slot.away || (slot.index >= 0 && inSight(slot, m_rows.empty() ? 0 : m_rows[0].height)))) continue;
        ask(at);
        --many;
    }
}

void PosterField::ask(int at)
{
    Slot &slot = m_slots[size_t(at)];
    const int newest = m_epoch == m_shownEpoch ? 0 : 1;
    if (lacksPoster(slot) && m_loader) {
        slot.posterAsked = true;
        if (!slot.dropped || *slot.dropped) slot.dropped = std::make_shared<std::atomic<bool>>(false);
        ++m_asked;
        m_loader->load({slot.card.poster, m_posterLayer[newest], inSight(slot) ? 0 : 1, slot.dropped,
                        [mail = m_mail, at, ticket = slot.ticket, epoch = m_epoch, dropped = slot.dropped](QImage image, bool away) {
            Mailbox::Letter letter;
            letter.slot = at; letter.ticket = ticket; letter.epoch = epoch; letter.image = std::move(image); letter.dropped = *dropped; letter.noServer = away;
            mail->post(std::move(letter));
        }});
    }
    askLabel(at);
}

void PosterField::askLabel(int at)
{
    Slot &slot = m_slots[size_t(at)];
    if (m_style.layer.isEmpty() || (slot.askedW == m_style.width && slot.askedEpoch == m_epoch)) return;
    slot.askedW = m_style.width; slot.askedEpoch = m_epoch;
    ++m_asked;
    m_painters.start([mail = m_mail, at, ticket = slot.labelTicket = ++m_tickets, epoch = m_epoch, card = slot.card, style = m_style] {
        Mailbox::Letter letter;
        letter.label = true; letter.slot = at; letter.ticket = ticket; letter.epoch = epoch; letter.width = style.width;
        letter.painted = paintLabel(card, style);
        letter.image = std::move(letter.painted.image);
        mail->post(std::move(letter));
    });
}

void PosterField::restyle()
{
    for (Slot &slot : m_slots) slot.askedW = 0;
    for (int at = 0; at < int(m_slots.size()); ++at) if (!m_slots[size_t(at)].key.isEmpty()) askLabel(at);
    emit styleChanged();
    wake();
}

void PosterField::readLetters()
{
    QVector<Mailbox::Letter> letters;
    { QMutexLocker lock(&m_mail->mutex); letters.swap(m_mail->letters); m_mail->told = false; }
    for (Mailbox::Letter &letter : letters) {
        --m_asked;
        if (letter.dropped || letter.slot >= int(m_slots.size())) continue;
        Slot &slot = m_slots[size_t(letter.slot)];
        if (letter.ticket != (letter.label ? slot.labelTicket : slot.ticket) || (letter.epoch != m_epoch && letter.epoch != m_shownEpoch)) continue;
        if (letter.image.isNull()) {
            slot.noPicture = true; slot.noServer = letter.noServer; slot.failedAt = m_age.elapsed();
            if (slot.former && !letter.noServer) { slot.former = slot.posterIn[0] = false; slot.ready.set(0); }      // there is none: the one before is not this card's
            continue;
        }
        m_ready.append(std::move(letter));
    }
}

// Gives the render thread a few pictures a frame: a whole wall at once is fifty megabytes, and a long frame.
void PosterField::handOver(float dt)
{
    if (m_ready.isEmpty() || !isVisible()) return;      // what is hidden is not drawn, and what is not drawn uploads nothing
    const auto budget = qsizetype(std::max(1.0f, 400 * dt) * 1024 * 1024);      // 400 MB a second, whatever the screen's rate
    std::stable_partition(m_ready.begin(), m_ready.end(), [this](const Mailbox::Letter &one) { const Slot &slot = m_slots[size_t(one.slot)]; return slot.index >= 0 && inSight(slot); });
    qsizetype bytes = 0, taken = 0;
    for (; taken < m_ready.size() && bytes < budget; ++taken) {
        Mailbox::Letter &one = m_ready[taken];
        Slot &slot = m_slots[size_t(one.slot)];
        const int to = one.epoch == m_shownEpoch ? 0 : 1;
        if (one.ticket != (one.label ? slot.labelTicket : slot.ticket) || (to && one.epoch != m_epoch)) continue;
        if (one.image.size() != (one.label ? m_labelLayer[to] : m_posterLayer[to])) continue;
        bytes += one.image.sizeInBytes();
        m_out[to][one.label].append({one.slot, std::move(one.image)});
        if (one.label) { slot.labelIn[to] = true; slot.labelW[to] = one.width; slot.label[to] = std::move(one.painted); }
        else { slot.posterIn[to] = true; if (to == 0) slot.former = false; }
        if (to == 0) { if (one.label) slot.texts.aim(1, 0.16f); else slot.ready.aim(1, FadeTime); }
    }
    m_ready.remove(0, taken);
}

// The textures for the new size take over once everything in sight is in them, or when it has taken too long.
void PosterField::flip()
{
    if (m_epochAge < 1.5f)
        for (const Slot &slot : m_slots)
            if (slot.index >= 0 && inSight(slot) && !(slot.labelIn[1] && (slot.posterIn[1] || slot.noPicture || slot.card.poster.isEmpty()))) return;
    m_shownEpoch = m_epoch;
    m_posterLayer[0] = m_posterLayer[1]; m_labelLayer[0] = m_labelLayer[1]; m_layers[0] = m_layers[1];
    m_out[0][0].swap(m_out[1][0]); m_out[0][1].swap(m_out[1][1]);
    m_out[1][0].clear(); m_out[1][1].clear();
    for (Slot &slot : m_slots) {
        slot.posterIn[0] = slot.posterIn[1]; slot.labelIn[0] = slot.labelIn[1]; slot.labelW[0] = slot.labelW[1]; slot.label[0] = slot.label[1];
        slot.posterIn[1] = slot.labelIn[1] = slot.former = false;
        slot.from = -1;
        if (slot.posterIn[0]) slot.ready.aim(1, FadeTime); else slot.ready.set(0);
        if (slot.labelIn[0]) slot.texts.aim(1, 0.16f); else slot.texts.set(0);
    }
}

// ---- what the page asks for -----------------------------------------------------------------

void PosterField::setCards(const QJsonArray &cards, Change change, qreal scrollY, int focus)
{
    std::vector<WallCard> all;
    all.reserve(size_t(cards.size()));
    for (const QJsonValue &one : cards) { all.push_back(WallCard::fromJson(one.toObject())); all.back().group = one[u"group"].toString(); }
    setCards(std::move(all), change, scrollY, focus);
}

void PosterField::setCards(std::vector<WallCard> cards, Change change, qreal scrollY, int focus)
{
    // Where everything in sight stands now, on its way or not, in the window's terms.
    QHash<QString, QPointF> was;
    if (change == Reorder)
        for (const Slot &slot : m_slots)
            if (slot.index >= 0 && !slot.leaving && inSight(slot)) was.insert(slot.key, slot.at + slot.flow * (1 - outQuint(std::min(1.f, slot.flowAt / FlowTime))) - QPointF(0, shownY()));

    // A press or a pointer on a card stays on it. (After another order the pointer is over another one.)
    const QString pressed = keyAt(m_pressed), hovered = change == Quiet ? keyAt(m_hover) : QString();
    m_cards = std::move(cards);
    m_rows.clear(); m_rowOf.clear();                   // no place is known until the new ones are laid out
    m_where.clear();
    m_where.reserve(count());
    for (int at = 0; at < count(); ++at) {
        WallCard &card = m_cards[size_t(at)];
        while (m_where.contains(card.key)) card.key += u'\'';         // the page never lists one twice; the pool could not hold it
        m_where.insert(card.key, at);
    }
    const bool scrolled = scrollY != m_scrollY;
    if (scrolled) m_scrollY = m_lastY = scrollY;
    m_hover = m_pressed = -1;
    for (Slot &slot : m_slots) {
        if (slot.key.isEmpty()) continue;
        slot.index = m_where.value(slot.key, -1);
        if (slot.index < 0) continue;
        const WallCard &card = m_cards[size_t(slot.index)];
        if (!card.sameTexts(slot.card)) slot.askedW = 0;
        // Another picture for the same work: the old one stays until the new one is there.
        if (card.poster != slot.card.poster) {
            if (slot.dropped) *slot.dropped = true;
            slot.ticket = ++m_tickets; slot.posterAsked = slot.noPicture = slot.posterIn[1] = false;
            if (card.poster.isEmpty()) { slot.posterIn[0] = false; slot.ready.set(0); }
            slot.former = slot.posterIn[0];
        }
        slot.card = card;
    }
    layout();
    const int before = m_focus;
    m_focus = count() ? std::clamp(focus, 0, count() - 1) : -1;
    if (scrolled) emit scrollYChanged();
    if (m_focus != before) emit focusIndexChanged();
    m_pressed = m_where.value(pressed, -1); m_hover = m_where.value(hovered, -1);
    emit hoverIndexChanged();
    if (m_hover >= 0) rehover();

    if (change != Quiet) {
        const int top = std::max(0, rowAt(m_scrollY));
        for (Slot &slot : m_slots) {
            if (slot.key.isEmpty()) continue;
            const auto old = was.constFind(slot.key);
            const bool seen = slot.index >= 0 && !m_rows.empty() && inSight(slot);
            slot.flowAt = FlowTime; slot.comeSpan = 0;
            if (seen && m_motion != Full && (old == was.constEnd() || m_motion == Off)) {
                slot.come = Slot::Fades; slot.comeAt = 0; slot.comeSpan = m_motion == Off ? 0.11f : 0.2f;
            } else if (seen && old != was.constEnd()) {
                slot.flow = *old - (slot.at - QPointF(0, shownY()));
                if (std::hypot(slot.flow.x(), slot.flow.y()) > 0.5) slot.flowAt = 0;
            } else if (seen) {
                const Row &row = m_rows[size_t(m_rowOf[slot.index])];
                const int line = m_rowOf[slot.index] - top, column = slot.index - row.first;
                slot.come = change == Enter ? Slot::Dealt : Slot::Rises;
                slot.comeSpan = change == Enter ? DealTime : RiseTime;
                slot.comeAt = change == Enter ? -(0.130f + 0.062f * line + 0.030f * column) : -(0.040f + 0.022f * (line + column));
            } else if (old != was.constEnd() && m_motion != Off) {
                slot.leaving = true; slot.index = -1; slot.at = *old + QPointF(0, shownY());
                slot.gone.set(0); slot.gone.aim(1, 0.18f);
            }
        }
    }
    wake();
}

QRectF PosterField::cardRect(int index) const
{
    if (index < 0 || index >= count() || m_rows.empty()) return {};
    return {placeOf(index) - QPointF(0, shownY()), QSizeF(m_cardW, m_posterH + m_caption)};
}

QRectF PosterField::posterRect(int index) const { QRectF card = cardRect(index); if (!card.isNull()) card.setHeight(m_posterH); return card; }
int PosterField::indexOf(const QString &key) const { return m_where.value(key, -1); }

void PosterField::setAway(const QString &key, bool away)
{
    const int at = m_tenant.value(key, -1);
    if (at < 0) return;
    m_slots[size_t(at)].away = away;
    wake();
}

int PosterField::indexAt(qreal x, qreal y) const
{
    if (m_rows.empty() || x < m_edge) return -1;
    const int at = rowAt(y + shownY());
    if (at < 0) return -1;
    const Row &row = m_rows[size_t(at)];
    const int column = int((x - m_edge) / (m_cardW + m_gap));
    if (column >= row.many || x - m_edge - column * (m_cardW + m_gap) > m_cardW || y + shownY() - row.y > m_posterH + m_caption) return -1;
    return row.first + column;
}

// Across a row, and to the same column of the next one, as the page has it.
bool PosterField::move(int dx, int dy)
{
    if (m_rows.empty()) return false;
    if (m_focus < 0) { setFocusIndex(0); return true; }
    const int row = m_rowOf[m_focus], column = m_focus - m_rows[size_t(row)].first;
    int next = m_focus;
    if (dx) { if ((dx < 0 && column == 0) || (dx > 0 && m_focus == count() - 1)) return false; next += dx; }
    else {
        const int to = row + dy;
        if (to < 0 || to >= int(m_rows.size())) return false;
        next = m_rows[size_t(to)].first + std::min(column, m_rows[size_t(to)].many - 1);
    }
    setFocusLift(true);
    setFocusIndex(next);
    emit peeked(next);
    return true;
}

qreal PosterField::scrollFor(int index, qreal above, qreal below) const
{
    if (index < 0 || index >= count() || m_rows.empty()) return m_scrollY;
    const Row &row = m_rows[size_t(m_rowOf[index])];
    const qreal top = row.y - above, bottom = row.y + row.height + below - height();
    const qreal y = top < m_scrollY ? top : bottom > m_scrollY ? bottom : m_scrollY;
    return std::clamp(y, 0.0, std::max(0.0, m_contentH - height()));
}

void PosterField::retry(const QString &server)
{
    for (int at = 0; at < int(m_slots.size()); ++at)
        if (Slot &slot = m_slots[size_t(at)]; slot.noPicture && slot.noServer && slot.card.poster.startsWith(server)) { slot.noPicture = slot.noServer = slot.posterAsked = false; want(at); }
    wake();
}

void PosterField::release()
{
    for (Slot &slot : m_slots) vacate(slot);
    m_slots.clear(); m_tenant.clear(); m_ready.clear(); m_toAsk.clear();
    for (auto &set : m_out) for (auto &kind : set) kind.clear();
    m_epoch = m_shownEpoch = 0;                        // the node goes with the next frame, its textures with it
    m_layers[0] = m_layers[1] = 0; m_firstRow = -1;
    if (m_filled) { m_filled = false; emit filledChanged(); }
    emit texturesRenewed();                            // a sprite lets go of them as well
    update();
}

// A texture could not be made: everything goes, and what is in sight comes anew with no more layers than it takes. Three times;
// after that it is not to be had.
void PosterField::giveBack()
{
    release();
    QTimer::singleShot(250, this, [this] { m_givingBack = false; if (!m_unsupported && !m_epoch && isVisible()) layout(); else update(); });
}

void PosterField::setScrollY(qreal y)
{
    if (y == m_scrollY) return;
    m_scrollY = y;
    occupy();
    emit scrollYChanged();
    wake();
}

void PosterField::setFocusIndex(int index)
{
    if (index == m_focus || index >= count()) return;
    m_focus = index;
    emit focusIndexChanged();
    wake();
}

void PosterField::setBusy(bool busy) { if (busy == m_busy) return; m_busy = busy; if (busy) { m_rest.stop(); m_hold.stop(); m_pressed = -1; } emit busyChanged(); wake(); }
// Raised by a key or by the page: a pointer that lies still over the wall does not take the focus back
// while the cards go by under it, only one that moves, or the wheel.
void PosterField::setFocusLift(bool lift) { if (lift) { m_still = true; setHover(-1); } if (lift == m_focusLift) return; m_focusLift = lift; emit focusLiftChanged(); wake(); }

// ---- the pointer ----------------------------------------------------------------------------

void PosterField::setHover(int index)
{
    if (index == m_hover) return;
    m_hover = index;
    if (index >= 0) { setFocusLift(false); if (!m_busy) m_rest.start(); } else m_rest.stop();
    emit hoverIndexChanged();
    wake();
}

void PosterField::rehover()
{
    if (!m_pointerIn || m_still) return;
    const qreal x = m_pointer.x(), y = m_pointer.y();
    int index = indexAt(x, y);
    // A raised poster reaches over the gap round it: there it is still the one under the pointer.
    if (index < 0 && m_hover >= 0) {
        const QRectF up = posterRect(m_hover);
        const qreal wide = up.width() * 0.06, high = up.height() * 0.06;
        if (up.adjusted(-wide, -high - 8, wide, high - 8).contains(m_pointer)) index = m_hover;
    }
    setHover(index);
    if (index < 0) return;
    if (const int at = m_tenant.value(keyAt(index), -1); at >= 0) {
        const QRectF box = posterRect(index);
        m_slots[size_t(at)].wantX = float(std::clamp((x - box.x()) / box.width() * 2 - 1, -1.0, 1.0));
        m_slots[size_t(at)].wantY = float(std::clamp((y - box.y()) / box.height() * 2 - 1, -1.0, 1.0));
    }
    wake();
}

void PosterField::hoverMoveEvent(QHoverEvent *event)
{
    if (NativeKit::instance()->touchInput()) return;
    const QPointF at = event->scenePosition();         // Qt says it again whenever something moved below
    if ((at - m_pointerAt).manhattanLength() > 1) m_still = false;
    m_pointerAt = at; m_pointer = event->position(); m_pointerIn = true;
    rehover();
}
void PosterField::wheelEvent(QWheelEvent *event) { m_still = false; event->ignore(); }
void PosterField::hoverLeaveEvent(QHoverEvent *) { m_pointerIn = false; setHover(-1); }

void PosterField::mousePressEvent(QMouseEvent *event)
{
    const int index = indexAt(event->position().x(), event->position().y());
    if (index < 0 || m_busy) { event->ignore(); return; }
    m_pressed = index;
    // Snapshot the frame *before* preview timers or the strip can move it.
    // The second tap has no timeout. A connected mouse still opens directly.
    const bool touch = event->button() == Qt::LeftButton && NativeKit::instance()->touchInput();
    m_selectOnly = touch && index != m_focus;
    if (touch) {
        m_pointerIn = false;
        setHover(-1);
        m_pressAt = event->position();
        m_hold.start(550);
    }
    if (event->button() == Qt::RightButton) { m_pressed = -1; setFocusIndex(index); emit menuAsked(index, event->position()); }
    wake();
}

void PosterField::mouseMoveEvent(QMouseEvent *event)
{
    // A short wall may have no room to scroll. Even there a swipe across
    // a single poster must cancel the tap and the pending context menu.
    if (m_hold.isActive() && (event->position() - m_pressAt).manhattanLength() >= QGuiApplication::styleHints()->startDragDistance()) {
        m_hold.stop();
        m_pressed = -1;
        wake();
    }
    QQuickItem::mouseMoveEvent(event);
}

void PosterField::mouseDoubleClickEvent(QMouseEvent *event)
{
    // Qt Quick sends this after the second press. Ignoring it loses the
    // release on a fast second tap, so keep the existing grab until then.
    if (m_pressed >= 0 && NativeKit::instance()->touchInput()) event->accept();
    else QQuickItem::mouseDoubleClickEvent(event);
}

void PosterField::mouseReleaseEvent(QMouseEvent *event)
{
    m_hold.stop();
    const int index = std::exchange(m_pressed, -1);
    wake();
    if (index < 0 || index != indexAt(event->position().x(), event->position().y())) return;
    setFocusIndex(index);
    if (m_selectOnly) emit peeked(index);
    else emit opened(index);
}

void PosterField::mouseUngrabEvent() { m_hold.stop(); m_pressed = -1; wake(); }     // the Flickable took it: a drag, not a press

// ---- a frame --------------------------------------------------------------------------------

void PosterField::wake()
{
    if (m_manual) { update(); return; }
    m_clock->wake();
}

bool PosterField::advance(float dt)
{
    ++m_frame;
    readLetters();
    handOver(dt);
    askSome();
    bool more = (isVisible() && !m_ready.isEmpty()) || !m_toAsk.empty();
    if (m_epoch != m_shownEpoch) { m_epochAge += dt; flip(); more = true; }

    const float moved = float(m_scrollY - m_lastY);
    m_lastY = m_scrollY;
    if (dt > 0) m_speed += (moved / dt - m_speed) * (1 - std::exp(-dt * 16));
    if (std::abs(m_speed) < 1) m_speed = 0; else more = true;
    m_lean = m_effects > 0 && m_motion == Full ? std::clamp(m_speed / 5200, -1.f, 1.f) * -24 : 0;
    if (moved != 0) rehover();

    const float follow = 1 - std::exp(-dt * 22);
    bool foil = false, filled = count() > 0;
    for (Slot &slot : m_slots) {
        if (slot.key.isEmpty()) continue;
        const bool here = slot.index >= 0, up = here && !m_busy && m_motion != Off && (slot.index == m_hover || (m_focusLift && slot.index == m_focus));
        slot.lift.aim(up ? 1 : 0, LiftTime);
        slot.ring.aim(here && slot.index == m_focus ? 1 : 0, 0.2f);
        slot.press.aim(here && slot.index == m_pressed ? 1 : 0, slot.index == m_pressed ? 0.09f : 0.26f);
        if (!up || slot.index != m_hover || m_motion != Full) slot.wantX = slot.wantY = 0;
        slot.px += (slot.wantX - slot.px) * follow; slot.py += (slot.wantY - slot.py) * follow;
        if (std::abs(slot.wantX - slot.px) + std::abs(slot.wantY - slot.py) > 0.002f) more = true; else { slot.px = slot.wantX; slot.py = slot.wantY; }
        more |= slot.lift.step(dt, outCubic);
        more |= slot.ring.step(dt, outCubic);
        more |= slot.press.step(dt, slot.press.to > 0 ? outCubic : outBack);
        more |= slot.ready.step(dt, outCubic);
        more |= slot.texts.step(dt, outCubic);
        if (slot.flowAt < FlowTime) { slot.flowAt += dt; more = true; }
        if (slot.comeAt < slot.comeSpan) { slot.comeAt += dt; more = true; }
        if (slot.leaving) { more = true; if (!slot.gone.step(dt, outCubic)) { slot.leaving = false; slot.index = m_where.value(slot.key, -1); if (slot.index >= 0 && !m_rows.empty()) slot.at = placeOf(slot.index); } }
        if (here && inSight(slot)) { slot.used = m_frame; filled &= slot.labelIn[0] && (slot.posterIn[0] || slot.noPicture || slot.card.poster.isEmpty()); }
        foil |= slot.lift.value > 0.01f;
    }
    m_look.holo = m_effects > 0 && m_motion == Full ? 1 : 0;
    if (foil && m_look.holo > 0) m_look.time = std::fmod(m_look.time + dt, 400.f);        // the foil drifts only while someone looks at it
    if (filled != m_filled) { m_filled = filled; emit filledChanged(); }
    update();
    return more;
}

void PosterField::draw(WallNode *node)
{
    QElapsedTimer took; took.start();
    m_order.clear();
    if (!m_rows.empty())
        for (int at = 0; at < int(m_slots.size()); ++at) {
            const Slot &slot = m_slots[size_t(at)];
            if (!slot.key.isEmpty() && (slot.leaving || slot.index >= 0) && (inSight(slot, 70) || slot.flowAt < FlowTime)) m_order.push_back(at);
        }
    // Leaving cards lie below, raised ones above all others.
    const auto depth = [this](int at) { const Slot &slot = m_slots[size_t(at)]; return slot.leaving ? -1.f : slot.lift.value > 0.01f ? 1 + slot.lift.value : 0.f; };
    std::sort(m_order.begin(), m_order.end(), [&](int l, int r) { const float a = depth(l), b = depth(r); return a != b ? a < b : m_slots[size_t(l)].index < m_slots[size_t(r)].index; });

    WallVertex *const start = node->room(int(m_order.size()) * 5), *to = start;
    const float w = float(m_cardW), h = float(m_posterH), halfW = w / 2, halfH = h / 2, all = float(m_posterH + m_caption);
    const QPointF middle(halfW, halfH);
    const float none[4] = {};
    for (int at : m_order) {
        const Slot &slot = m_slots[size_t(at)];
        const float layer = float(layerOf(at)), lift = slot.lift.value, ring = slot.ring.value;
        QPointF place = slot.at - QPointF(0, shownY());
        if (slot.flowAt < FlowTime) place += slot.flow * (1 - outQuint(slot.flowAt / FlowTime));
        float opacity = 1, rise = 0;
        Flat card;
        if (slot.comeAt < slot.comeSpan) {
            const float t = std::max(0.f, slot.comeAt / slot.comeSpan);
            if (slot.come != Slot::Dealt) { opacity = outCubic(t); rise = slot.come == Slot::Rises ? (1 - opacity) * 34 : 0; }
            else {      // the page's CARD_IN: lying back, up on its lower edge, a little past upright, still
                const bool first = t < 0.72f;
                const float part = first ? soft(t / 0.72f) : outCubic((t - 0.72f) / 0.28f);
                opacity = first ? part : 1;
                rise = first ? mix(56, -5, part) : mix(-5, 0, part);
                card = (Flat::turn(1, 0, first ? mix(24, -1.5f, part) : mix(-1.5f, 0, part), 900) * Flat::scale(first ? mix(0.9f, 1.01f, part) : mix(1.01f, 1, part))).about(halfW, all);
            }
            if (opacity <= 0.001f) continue;
        }
        if (slot.leaving) { opacity *= 1 - slot.gone.value; card = Flat::scale(1 - 0.06f * slot.gone.value).about(halfW, halfH); }
        if (m_lean != 0) {
            const float off = float((place.y() + all / 2) / std::max(1.0, height())) - 0.5f;
            card = Flat::turn(1, 0, std::clamp(m_lean * (0.55f + std::abs(off)), -26.f, 26.f), 1024).about(halfW, halfH) * card;
        }
        card = Flat::shift(float(place.x()), float(place.y()) + rise) * card;

        const bool texts = slot.labelIn[0];
        const float scaleX = texts ? float(slot.labelW[0]) / m_labelLayer[0].width() : 1, scaleY = slot.label[0].dpr / std::max(1, m_labelLayer[0].height());
        // One texel to one pixel when the texts were made for this width; else they stretch until the new ones are there.
        const float textW = slot.labelW[0] == m_style.width ? float(slot.labelW[0] / m_dpr) : w;
        const auto part = [&](float from, float high) { return QRectF(0, from * scaleY, scaleX, high * scaleY); };

        if (!slot.away) {
            const Flat face = card * Flat::shift(0, -8 * lift) * (Flat::scale(1 + 0.12f * lift - 0.035f * slot.press.value) * Flat::turn(slot.py, -slot.px, std::hypot(slot.px, slot.py) * 10 * lift, 820)).about(halfW, halfH);
            // The page's three shadows, halved: CSS counts a blur as two sigma.  0 4 14 .30 | 0 10 28 .60 + glow 26 .17 | -16px 26-12py 46 .76 + glow 38 .30
            const float sigma = mix(mix(7, 14, ring), 23, lift), dark = mix(mix(0.30f, 0.60f, ring), 0.76f, lift), glowSigma = mix(13, 19, lift);
            const float shiftX = -16 * slot.px * lift, shiftY = mix(mix(4, 10, ring), 26 - 12 * slot.py, lift), reach = std::max(sigma * 2.6f, ring > 0 ? glowSigma * 2.2f : 0);
            const QRectF under = QRectF(0, 0, w, h).adjusted(-reach + std::min(0.f, shiftX), -reach + std::min(0.f, shiftY), reach + std::max(0.f, shiftX), reach + std::max(0.f, shiftY));
            const float sa[4] = {sigma, dark, glowSigma, opacity}, sb[4] = {shiftX, shiftY, ring * mix(0.17f, 0.30f, lift), 0};
            to = quad(to, face, under, middle, 0, 0, QRectF(0, 0, 1, 1), halfW, halfH, sa, sb);

            const float out = 3;                        // room for the ring and its soft edge
            const float pa[4] = {slot.px, lift > 0 && slot.px == 0 && slot.py == 0 && m_focusLift ? -1.3f : slot.py, lift, slot.posterIn[0] ? slot.ready.value : 0};
            const float pb[4] = {slot.card.progress, texts ? slot.label[0].shade * slot.texts.value : 0, ring, opacity};
            to = quad(to, face, QRectF(-out, -out, w + out * 2, h + out * 2), middle, 1, layer, QRectF(-out / w, -out / h, 1 + out * 2 / w, 1 + out * 2 / h), halfW, halfH, pa, pb);
            if (texts) {
                const float ta[4] = {0, 0, 0, opacity * slot.texts.value};
                if (slot.label[0].badges) to = quad(to, face, QRectF(0, 0, textW, LabelStyle::Badges), middle, 2, layer, part(0, LabelStyle::Badges), halfW, halfH, ta, none);
                if (slot.label[0].shade > 0) to = quad(to, face, QRectF(0, h - LabelStyle::Ribbon, textW, LabelStyle::Ribbon), middle, 2, layer, part(LabelStyle::Badges + LabelStyle::Gap, LabelStyle::Ribbon), halfW, halfH, ta, none);
            }
        }
        if (texts) {
            const float ca[4] = {std::max(ring, lift), (LabelStyle::above() + slot.label[0].titleEnds) * scaleY, 0, opacity * slot.texts.value};
            to = quad(to, card, QRectF(0, h, textW, textHeight()), middle, 2, layer, part(LabelStyle::above(), textHeight()), halfW, halfH, ca, none);
        }
    }
    const int quads = int(to - start) / 4;
    node->used(quads);
    m_numbers = {m_layers[0], int(m_order.size()), quads, m_posterLayer[0], m_labelLayer[0],
                 qint64(m_layers[0]) * 4 * (qint64(m_posterLayer[0].width()) * m_posterLayer[0].height() + qint64(m_labelLayer[0].width()) * m_labelLayer[0].height()), took.nsecsElapsed() / 1000.0};
}

// On the render thread, with the GUI thread waiting: both sides may be touched here and nowhere else.
QSGNode *PosterField::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<WallNode *>(old);
    if (!m_epoch || m_rows.empty()) {
        if (!m_epoch) { delete node; m_hadNode = false; return nullptr; }
        if (node) node->used(0);
        return node;
    }
    if (!node) {
        node = new WallNode;
        if (m_hadNode) {
            // The graphics device or the window is another one: what was in the old textures is gone.
            for (Slot &slot : m_slots) { slot.posterIn[0] = slot.posterIn[1] = slot.labelIn[0] = slot.labelIn[1] = false; slot.ready.set(0); slot.texts.set(0); slot.posterAsked = false; slot.askedW = 0; }
            if (m_epoch != m_shownEpoch) { m_out[0][0].clear(); m_out[0][1].clear(); for (Slot &slot : m_slots) slot.from = -1; }      // the next ones take over
            for (int set : {0, 1}) for (int kind : {0, 1}) for (const LayerTexture::Upload &one : std::as_const(m_out[set][kind])) (kind ? m_slots[size_t(one.layer)].labelIn : m_slots[size_t(one.layer)].posterIn)[set] = true;
            QMetaObject::invokeMethod(this, [this] { for (int at = 0; at < int(m_slots.size()); ++at) if (!m_slots[size_t(at)].key.isEmpty()) want(at); wake(); }, Qt::QueuedConnection);
        }
        m_hadNode = true;
    }
    WallMaterial *material = node->material();
    const auto any = [material](bool (LayerTexture::*what)() const) {
        for (const WallTextures *one : {material->textures.get(), material->coming.get()}) if (one && ((one->posters.*what)() || (one->labels.*what)())) return true;
        return false;
    };
    const bool failed = any(&LayerTexture::failed);
    if (failed && !m_givingBack) { ++m_failures; m_givingBack = true; QMetaObject::invokeMethod(this, &PosterField::giveBack, Qt::QueuedConnection); }
    else if (!failed && material->textures && !material->coming && material->textures->posters.rhiTexture() && material->textures->labels.rhiTexture()) m_failures = 0;
    if (!m_unsupported && (any(&LayerTexture::unfit) || m_failures > 2)) { m_unsupported = true; QMetaObject::invokeMethod(this, &PosterField::unsupported, Qt::QueuedConnection); }
    if (m_unsupported || failed) {
        node->used(0);                                 // black cards without a word would be worse than none
        return node;
    }
    if (!material->textures || material->textures->epoch != m_shownEpoch) {
        if (material->coming && material->coming->epoch == m_shownEpoch) material->textures = std::move(material->coming);
        else material->textures = std::make_shared<WallTextures>(m_posterLayer[0], m_labelLayer[0], m_layers[0], m_shownEpoch);
        material->coming.reset();
        m_textures = material->textures;
        QMetaObject::invokeMethod(this, &PosterField::texturesRenewed, Qt::QueuedConnection);
    }
    if (m_epoch == m_shownEpoch) material->coming.reset();
    else if (!material->coming || material->coming->epoch != m_epoch) material->coming = std::make_shared<WallTextures>(m_posterLayer[1], m_labelLayer[1], m_layers[1], m_epoch);
    for (int set : {0, 1})
        if (WallTextures *textures = set ? material->coming.get() : material->textures.get()) {
            textures->posters.push(std::exchange(m_out[set][0], {}));
            textures->labels.push(std::exchange(m_out[set][1], {}));
        }
    if (!(material->look == m_look)) { material->look = m_look; material->dirty = true; }
    node->markDirty(QSGNode::DirtyMaterial);
    draw(node);
    return node;
}

// ---- one poster elsewhere -------------------------------------------------------------------

QSGNode *PosterSprite::updatePaintNode(QSGNode *old, UpdatePaintNodeData *)
{
    auto *node = static_cast<WallNode *>(old);
    const int at = m_field ? m_field->m_tenant.value(m_key, -1) : -1;
    std::shared_ptr<WallTextures> textures = m_field ? m_field->m_textures.lock() : nullptr;
    if (at < 0 || !textures || width() <= 0) { delete node; return nullptr; }
    if (!node) node = new WallNode;
    const PosterField::Slot &slot = m_field->m_slots[size_t(at)];
    WallMaterial *material = node->material();
    material->textures = std::move(textures);
    material->look = m_field->m_look;
    material->look.radius = float(m_radius); material->look.holo = float(m_foil); material->look.veil = 0;
    material->dirty = true;
    const float w = float(width()), h = float(height()), out = 3, lift = float(m_lift);
    const Flat turned = Flat::turn(0, 1, float(m_turn), 1024).about(w / 2, h / 2);
    const float sa[4] = {mix(7, 23, lift), mix(0.3f, 0.76f, lift), 1, 1}, sb[4] = {0, mix(4, 26, lift), 0, 0};
    const float pa[4] = {0, -0.3f, lift, slot.posterIn[0] ? 1.f : 0.f}, pb[4] = {0, 0, 0, 1};
    WallVertex *to = node->room(2);
    const float reach = sa[0] * 2.6f;
    to = quad(to, turned, QRectF(-reach, -reach, w + reach * 2, h + reach * 2 + sb[1]), {w / 2, h / 2}, 0, 0, QRectF(0, 0, 1, 1), w / 2, h / 2, sa, sb);
    quad(to, turned, QRectF(-out, -out, w + out * 2, h + out * 2), {w / 2, h / 2}, 1, float(m_field->layerOf(at)), QRectF(-out / w, -out / h, 1 + out * 2 / w, 1 + out * 2 / h), w / 2, h / 2, pa, pb);
    node->used(2);
    node->markDirty(QSGNode::DirtyMaterial);
    return node;
}
