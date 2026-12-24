#include "FlowRepeater.h"
#include <QElapsedTimer>
#include <QQmlContext>
#include <QQmlEngine>
#include <algorithm>
#include <optional>

namespace {
constexpr float FlowTime = 0.52f, RiseTime = 0.42f, GoneTime = 0.18f;

// While the items are put in their new places, or one goes through them. The size changes, one has gone, another gets
// the keyboard: whoever hears of it may put the view elsewhere. Making and dropping items for that waits: they still
// have their places in the list before, and it would be in the middle of the round.
struct Held {
    explicit Held(int &count) : count(count) { ++count; }
    ~Held() { --count; }
    int &count;
};
}

FlowRepeater::FlowRepeater(QQuickItem *parent) : QQuickItem(parent), m_clock(this, [this](float dt) { return advance(dt); })
{
    setFlag(ItemHasContents);                                             // it draws nothing: see advance()
}

FlowRepeater::~FlowRepeater() = default;                                  // the boxes are children

// ---- the model ------------------------------------------------------------------------------

void FlowRepeater::setModel(const QVariant &model)
{
    QVariant plain = model;
    if (plain.userType() == qMetaTypeId<QJSValue>()) plain = plain.value<QJSValue>().toVariant();
    auto *source = plain.value<QAbstractItemModel *>();
    if (source && source == m_source) return;
    if (m_source) disconnect(m_source, nullptr, this, nullptr);
    m_source = source;
    m_model = plain;
    if (source) {
        const auto again = [this] { m_fresh = true; polish(); };
        connect(source, &QAbstractItemModel::modelReset, this, again);
        connect(source, &QAbstractItemModel::rowsInserted, this, again);
        connect(source, &QAbstractItemModel::rowsRemoved, this, again);
        connect(source, &QAbstractItemModel::rowsMoved, this, again);
        connect(source, &QAbstractItemModel::layoutChanged, this, again);
        connect(source, &QAbstractItemModel::dataChanged, this, [this](const QModelIndex &from, const QModelIndex &to) {
            const Held held(m_held);
            for (Cell &cell : m_cells) if (cell.index >= from.row() && cell.index <= to.row()) give(cell);
        });
    }
    m_fresh = true;
    emit modelChanged();
    polish();
}

void FlowRepeater::show(const QVariant &model, Change change)
{
    m_change = change;
    setModel(model);
    if (m_source) { m_fresh = true; polish(); }
}

void FlowRepeater::enter() { m_change = Enter; m_fresh = true; polish(); }

QVariant FlowRepeater::dataAt(int index) const
{
    if (index < 0 || index >= count()) return {};
    if (!m_source) return m_list.value(index);
    QVariantMap all;
    const QHash<int, QByteArray> roles = m_source->roleNames();
    const QModelIndex at = m_source->index(index, 0);
    for (auto role = roles.cbegin(); role != roles.cend(); ++role) all.insert(QString::fromLatin1(role.value()), at.data(role.key()));
    return all;
}

void FlowRepeater::read()
{
    m_keys.clear();
    m_list.clear();
    int many = 0, role = -1;
    if (m_source) { many = m_source->rowCount(); role = m_source->roleNames().key(m_keyRole.toUtf8(), -1); }
    else { m_list = m_model.toList(); if (m_list.isEmpty() && m_model.canConvert<int>() && m_model.userType() != QMetaType::QVariantList && m_model.userType() != QMetaType::QStringList) for (int at = 0; at < m_model.toInt(); ++at) m_list << at; many = int(m_list.size()); }
    QHash<QString, int> twice;
    m_keys.reserve(many);
    for (int at = 0; at < many; ++at) {
        QString key = m_source ? (role < 0 ? QString::number(at) : m_source->index(at, 0).data(role).toString()) : m_keyRole.isEmpty() ? m_list[at].toString() : m_list[at].toMap().value(m_keyRole, m_list[at].toString()).toString();
        if (const int seen = twice[key]++) key += u'#' + QString::number(seen);
        m_keys << key;
    }
}

void FlowRepeater::setDelegate(QQmlComponent *delegate)
{
    if (delegate == m_delegate) return;
    m_delegate = delegate;
    for (Cell &cell : m_cells) cell.box->deleteLater();
    for (const Spare &one : m_pool) one.box->deleteLater();
    m_cells.clear(); m_pool.clear(); m_sizes.clear();
    m_filled = false;
    emit layoutChanged();
    m_again = true;
    polish();
}

void FlowRepeater::componentComplete()
{
    QQuickItem::componentComplete();
    m_again = true;
    polish();
}

void FlowRepeater::geometryChange(const QRectF &now, const QRectF &before)
{
    QQuickItem::geometryChange(now, before);
    if (now.width() != before.width() && m_layout != Row) { m_again = true; polish(); }
}

void FlowRepeater::setView(QRectF view)
{
    if (view == m_view) return;
    const QRectF before = m_view;
    m_view = view;
    emit viewChanged();
    // Another model comes with this frame, and the page was put to another place for it: what is in
    // sight sets out from where it is on the screen, not from where it was in the list.
    if (m_fresh && m_filled) { m_carry += view.topLeft() - before.topLeft(); m_again = true; return; }
    if (!m_filled || before.isEmpty() || view.size() != before.size()) { m_again = true; polish(); return; }
    fill(2.0);
}

void FlowRepeater::setBusy(bool busy)
{
    if (busy == m_busy) return;
    m_busy = busy;
    emit changeChanged();
    if (!busy) m_clock.wake();
}

void FlowRepeater::updatePolish()
{
    if (!isComponentComplete() || (!m_fresh && !m_again)) return;
    const bool fresh = std::exchange(m_fresh, false);
    m_again = false;
    if (fresh) read();
    arrange(fresh ? m_change : Quiet, fresh);
    if (fresh && m_change != Reorder) { m_change = Reorder; emit changeChanged(); }
}

// ---- where everything belongs ---------------------------------------------------------------

QRectF FlowRepeater::place(int index) const
{
    if (m_layout == Wrap) return m_wrapped.value(index);
    if (m_layout == Row) return {index * (m_width + m_gapX), 0, m_width, m_cellH};
    return {(index % m_fitting) * (m_width + m_gapX), (index / m_fitting) * (m_cellH + m_gapY), m_width, m_cellH};
}

QRectF FlowRepeater::rectOf(int index) const { return index >= 0 && index < count() ? place(index) : QRectF(); }

bool FlowRepeater::sees(const QRectF &rect, qreal more) const
{
    if (m_view.isEmpty()) return true;
    return rect.intersects(m_view.adjusted(-m_view.width() * more, -m_view.height() * more, m_view.width() * more, m_view.height() * more));
}

int FlowRepeater::next(int index, int dx, int dy) const
{
    if (index < 0) return count() ? 0 : -1;
    if (m_layout == Grid) {
        if (dx) { const int column = index % m_fitting + dx; return column < 0 || column >= m_fitting || index + dx >= count() ? -1 : index + dx; }
        const int to = index + dy * m_fitting;
        if (to < 0) return -1;
        return to < count() ? to : index / m_fitting < (count() - 1) / m_fitting ? count() - 1 : -1;
    }
    const int to = index + (dx ? dx : m_layout == Wrap ? dy : 0);
    return to == index || to < 0 || to >= count() ? -1 : to;
}

void FlowRepeater::measure()
{
    m_wrapped.clear();
    qreal x = 0, y = 0, row = 0, widest = 0;
    for (const QString &key : std::as_const(m_keys)) {
        const QSizeF size = m_sizes.value(key);
        if (x > 0 && width() > 0 && x + size.width() > width() + 0.5) { x = 0; y += row + m_gapY; row = 0; }
        m_wrapped << QRectF(QPointF(x, y), size);
        x += size.width() + m_gapX;
        row = std::max(row, size.height());
        widest = std::max(widest, x - m_gapX);
    }
    setImplicitSize(widest, y + row);
}

FlowRepeater::Cell *FlowRepeater::cellOf(int index)
{
    for (Cell &cell : m_cells) if (cell.index == index && cell.goneAt < 0) return &cell;
    return nullptr;
}

QQuickItem *FlowRepeater::itemAt(int index) const
{
    for (const Cell &cell : m_cells) if (cell.index == index && cell.goneAt < 0) return cell.item;
    return nullptr;
}

void FlowRepeater::setAway(const QString &key, bool away)
{
    Cell *cell = cellOf(indexOf(key));
    if (!cell) return;
    if (cell->item && cell->item->metaObject()->indexOfProperty("away") >= 0) cell->item->setProperty("away", away);
    else { cell->away = away; put(*cell); }
}

QPointF FlowRepeater::shown(const Cell &cell) const
{
    const float left = cell.flowAt >= FlowTime ? 0 : 1 - outQuint(cell.flowAt / FlowTime);
    return cell.at + cell.flow * left + QPointF(0, cell.rise);
}

void FlowRepeater::arrange(Change change, bool keyed)
{
    std::optional<Held> held(std::in_place, m_held);
    if (m_layout == Grid) {
        m_fitting = m_columns > 0 ? m_columns : std::max(1, int((width() + m_gapX) / std::max(1.0, m_cellW + m_gapX)));
        m_width = m_cellW > 0 ? m_cellW : std::max(0.0, (width() - (m_fitting - 1) * m_gapX) / m_fitting);
        const int rows = (count() + m_fitting - 1) / m_fitting;
        setImplicitSize(m_fitting * (m_width + m_gapX) - m_gapX, rows ? rows * (m_cellH + m_gapY) - m_gapY : 0);
    } else if (m_layout == Row) {
        m_fitting = std::max(1, count());
        m_width = m_cellW;
        setImplicitSize(count() ? count() * (m_width + m_gapX) - m_gapX : 0, m_cellH);
    }
    const int motion = motionNow();
    if (m_busy) change = Quiet;
    if (!m_filled && change == Reorder) change = Quiet;                   // the first model is no reorder
    QHash<QString, int> now;
    now.reserve(count());
    for (int at = 0; at < count(); ++at) now.insert(m_keys[at], at);
    m_since = 0;
    m_doing = change;

    // The items say how large they are, and may do so in the middle of a reorder: it goes on from where they are.
    const bool goesOn = m_layout == Wrap && change == Quiet && !m_busy;
    std::vector<QPointF> was(m_cells.size());
    const QPointF carry = std::exchange(m_carry, {});
    for (size_t at = 0; at < m_cells.size(); ++at) was[at] = shown(m_cells[at]) + carry;
    for (size_t at = m_cells.size(); at-- > 0;) {
        Cell &cell = m_cells[at];
        if (cell.goneAt >= 0) continue;
        const bool fades = change != Quiet && motion != NativeKit::Off && sees(QRectF(was[at], cell.box->size()), 0);
        // One that goes far away fades where it is, like one that is not in it any more: on its way it would not be seen.
        int index = now.value(cell.key, -1);
        if (index >= 0 && fades && change == Reorder && m_layout != Wrap && !sees(place(index), 1.0)) index = -1;
        if (index >= 0) { if (index != cell.index || keyed) { cell.index = index; give(cell); } continue; }
        emit itemGone(cell.index, cell.item);
        if (!fades) { drop(cell); m_cells.erase(m_cells.begin() + qsizetype(at)); was.erase(was.begin() + qsizetype(at)); continue; }
        cell.at = was[at]; cell.flow = {}; cell.rise = 0;
        cell.goneAt = 0; cell.goneFrom = cell.opacity; cell.index = -1;
        cell.item->setEnabled(false);
        cell.box->setZ(-1);                                              // under the others, and drawn together: they fade alike
    }
    // In Wrap every entry has an item, and the items say how large they are.
    if (m_layout == Wrap) {
        for (int at = 0; at < count(); ++at) if (!cellOf(at)) { if (!create(at, change != Quiet)) return; was.push_back(QPointF(NAN, NAN)); }
        m_again = false;                                                 // what an item said on being used for another entry is read here
        for (Cell &cell : m_cells) if (cell.goneAt < 0) m_sizes.insert(cell.key, {std::ceil(cell.item->implicitWidth()), std::ceil(cell.item->implicitHeight())});
        measure();
    }
    for (size_t at = m_cells.size(); at-- > 0;) {
        Cell &cell = m_cells[at];
        if (cell.goneAt >= 0) { put(cell); continue; }
        const QRectF to = place(cell.index);
        const bool fresh = std::isnan(was[at].x());
        cell.at = to.topLeft();
        if (cell.box->size() != to.size()) { cell.box->setSize(to.size()); if (m_layout != Wrap) cell.item->setSize(to.size()); }
        const float left = goesOn && cell.flowAt < FlowTime ? 1 - outQuint(cell.flowAt / FlowTime) : 0;
        if (left > 0.01f) cell.flow = (was[at] - to.topLeft()) / left;
        else { cell.flow = {}; cell.flowAt = 1e9f; }
        if (!fresh && change == Reorder && motion != NativeKit::Off && cell.comeAt >= cell.comeSpan) {
            const QPointF from = was[at] - to.topLeft();
            // From far outside or to there: a short way that looks the same.
            if (std::hypot(from.x(), from.y()) > 0.5 && (sees(QRectF(was[at], to.size()), 0.1) || sees(to, 0.1))) {
                const QPointF most(m_view.width() ? m_view.width() * 1.2 : 1e9, m_view.height() ? m_view.height() * 1.2 : 1e9);
                cell.flow = {std::clamp(from.x(), -most.x(), most.x()), std::clamp(from.y(), -most.y(), most.y())};
                cell.flowAt = 0;
            }
        }
        if (change == Enter && !fresh && motion != NativeKit::Off) {
            const int row = m_layout == Grid ? cell.index / m_fitting : 0, column = m_layout == Grid ? cell.index % m_fitting : cell.index;
            const qreal first = m_view.isEmpty() || m_layout != Grid ? 0 : std::floor(std::max(0.0, m_view.top()) / std::max(1.0, m_cellH + m_gapY));
            const qreal left = m_layout == Row && !m_view.isEmpty() ? std::floor(std::max(0.0, m_view.left()) / std::max(1.0, m_width + m_gapX)) : 0;
            cell.comeAt = -(0.04f + 0.022f * float(std::clamp(row - first + column - left, 0.0, 24.0)));
            cell.comeSpan = RiseTime;
        }
        put(cell);
    }
    m_filled = true;
    held.reset();
    fill(!m_told ? 12.0 : change == Quiet ? 6.0 : 2.0);
    m_told = m_moved = true;
    emit layoutDone();
    m_clock.wake();
}

// ---- the delegates --------------------------------------------------------------------------

void FlowRepeater::give(Cell &cell)
{
    if (!cell.item) return;
    cell.item->setProperty("index", cell.index);
    // Most of what stays after a filter says the same as before: its texts are left alone.
    if (QVariant data = dataAt(cell.index); !cell.given.isValid() || data != cell.given) { cell.item->setProperty("modelData", data); cell.given = std::move(data); }
}

void FlowRepeater::drop(Cell &cell)
{
    cell.box->setVisible(false);
    cell.box->setZ(cell.item->z());
    // It comes back for another entry; the flight of this one ends without it.
    if (cell.item->property("away").toBool()) cell.item->setProperty("away", false);
    if (cell.item->hasFocus()) cell.item->setFocus(false);
    m_pool.push_back({cell.box, cell.item, std::move(cell.given)});
}

// When it comes in a wave, in seconds after the wave began: by its way from the first one in sight.
float FlowRepeater::turn(int index) const
{
    if (motionNow() != NativeKit::Full) return 0;
    int far = m_layout == Grid ? index % m_fitting + index / m_fitting : index;
    if (!m_view.isEmpty() && m_layout == Grid) far -= int(std::max(0.0, m_view.top()) / std::max(1.0, m_cellH + m_gapY));
    if (!m_view.isEmpty() && m_layout == Row) far -= int(std::max(0.0, m_view.left()) / std::max(1.0, m_width + m_gapX));
    return 0.04f + 0.022f * float(std::clamp(far, 0, 24));
}

bool FlowRepeater::create(int index, bool wave)
{
    if (!m_delegate) return false;
    Cell cell;
    cell.index = index;
    cell.key = m_keys[index];
    if (!m_pool.empty()) {
        cell.box = m_pool.back().box; cell.item = m_pool.back().item; cell.given = std::move(m_pool.back().given);
        m_pool.pop_back();
        cell.item->setEnabled(true);
        give(cell);
        cell.box->setVisible(true);
    } else {
        QQmlContext *context = m_delegate->creationContext();
        if (!context) context = qmlContext(this);
        QObject *made = m_delegate->beginCreate(context);
        cell.item = qobject_cast<QQuickItem *>(made);
        if (!cell.item) { qWarning() << "FlowRepeater:" << m_delegate->errors(); if (made) m_delegate->completeCreate(); delete made; return false; }
        QQmlEngine::setObjectOwnership(cell.item, QQmlEngine::CppOwnership);
        cell.box = new QQuickItem(this);
        cell.given = dataAt(index);
        m_delegate->setInitialProperties(cell.item, {{QStringLiteral("modelData"), cell.given}, {QStringLiteral("index"), index}});
        cell.item->setParent(cell.box);
        cell.item->setParentItem(cell.box);
        if (m_layout != Wrap) cell.item->setSize({m_width, m_cellH});
        m_delegate->completeCreate();
        QQuickItem *box = cell.box, *item = cell.item;
        connect(item, &QQuickItem::zChanged, box, [box, item] { box->setZ(item->z()); });
        if (m_layout == Wrap) {
            const auto resized = [this] { m_again = true; polish(); };
            connect(item, &QQuickItem::implicitWidthChanged, this, resized);
            connect(item, &QQuickItem::implicitHeightChanged, this, resized);
        }
        ++m_made;
    }
    const QRectF to = place(index);
    cell.at = to.topLeft();
    if (m_layout != Wrap) { cell.box->setSize(to.size()); cell.item->setSize(to.size()); }
    if (const int motion = motionNow(); wave && motion != NativeKit::Off) {
        cell.comeAt = std::min(0.f, m_since - turn(index));
        cell.comeSpan = motion == NativeKit::Calm ? 0.2f : RiseTime;
    }
    m_cells.push_back(std::move(cell));
    Cell &last = m_cells.back();
    put(last);
    line(last);
    emit itemShown(index, last.item);
    return true;
}

// Items for what is in sight first, then for a screen around it; what is far away gives its item back. Not the one the
// keyboard is at: the keys go on from there, and whoever was given its item would have them.
bool FlowRepeater::fill(double budget)
{
    if (m_layout == Wrap || !m_filled || !m_delegate || count() == 0) return false;
    if (m_held) { m_clock.wake(); return true; }
    std::optional<Held> held(std::in_place, m_held);
    for (size_t at = m_cells.size(); at-- > 0;) {
        Cell &cell = m_cells[at];
        if (cell.goneAt >= 0 || sees(QRectF(cell.at, cell.box->size()), 1.0) || cell.flowAt < FlowTime || cell.item->hasFocus()) continue;
        emit itemGone(cell.index, cell.item);
        drop(cell);
        m_cells.erase(m_cells.begin() + qsizetype(at));
    }
    held.reset();
    QElapsedTimer clock;
    clock.start();
    const int round = ++m_rounds;
    std::vector<bool> have(size_t(count()), false);
    for (const Cell &cell : m_cells) if (cell.index >= 0) have[size_t(cell.index)] = true;
    int from = 0, to = count() - 1;
    const auto range = [&](qreal more) {
        if (m_view.isEmpty()) return;
        if (m_layout == Row) {
            const qreal step = m_width + m_gapX;
            from = std::max(0, int((m_view.left() - m_view.width() * more) / step)); to = std::min(count() - 1, int((m_view.right() + m_view.width() * more) / step));
        } else {
            const qreal step = m_cellH + m_gapY;
            from = std::max(0, int((m_view.top() - m_view.height() * more) / step) * m_fitting); to = std::min(count() - 1, (int((m_view.bottom() + m_view.height() * more) / step) + 1) * m_fitting - 1);
        }
    };
    bool more = false, comes = false;                                    // comes: the last one made is not to be seen yet
    int beside = 0;
    for (const qreal reach : {0.0, 0.5}) {
        range(reach);
        for (int at = from; at <= to; ++at) {
            if (have[size_t(at)]) continue;
            const bool wave = m_doing != Quiet && m_since < 0.5f && sees(place(at), 0);
            // What is in sight comes at once while the page is scrolled: a hole would show. In a wave
            // nobody sees it before its turn, so a few a frame are enough, and none long before it: whatever is
            // new costs the other thread as well.
            if (wave && turn(at) > m_since + 0.08f) { more = true; continue; }
            if (clock.nsecsElapsed() / 1e6 > (wave ? 1.5 : reach == 0 ? budget * 3 : budget / 2)) { more = true; break; }
            // One a frame beside it while the page moves: letters that were not drawn before cost the other thread even more.
            if (reach > 0 && budget < 5 && beside++) { more = true; break; }
            if (!create(at, wave)) return false;
            // Who heard of it has put the view elsewhere, and what belongs there was made in a round of its own: `have` knows nothing of it.
            if (round != m_rounds) { m_clock.wake(); return true; }
            have[size_t(at)] = true;
            comes |= wave;
        }
        if (m_view.isEmpty() || more) break;                             // beside it only when all that is in sight is there
    }
    if (more || comes) m_clock.wake();
    return more || comes;
}

void FlowRepeater::put(Cell &cell)
{
    if (cell.goneAt >= 0) cell.opacity = cell.goneFrom * std::max(0.f, 1 - outCubic(std::min(1.f, cell.goneAt / GoneTime)));
    else if (cell.comeAt < cell.comeSpan) {
        const float t = std::max(0.f, cell.comeAt) / cell.comeSpan, eased = outCubic(t);
        cell.opacity = eased;
        cell.rise = motionNow() == NativeKit::Full ? (1 - eased) * 34 : 0;
    } else { cell.opacity = 1; cell.rise = 0; }
    cell.box->setPosition(shown(cell));
    cell.box->setOpacity(cell.away ? 0 : cell.opacity);
}

bool FlowRepeater::advance(float dt)
{
    if (m_busy) return false;
    m_since += dt;
    bool more = false;
    std::optional<Held> held(std::in_place, m_held);
    for (size_t at = m_cells.size(); at-- > 0;) {
        Cell &cell = m_cells[at];
        const bool flows = cell.flowAt < FlowTime, comes = cell.comeAt < cell.comeSpan, goes = cell.goneAt >= 0;
        if (!flows && !comes && !goes) continue;
        if (flows) cell.flowAt += dt;
        if (comes) cell.comeAt += dt;
        if (goes && (cell.goneAt += dt) >= GoneTime) { cell.box->setOpacity(0); drop(cell); m_cells.erase(m_cells.begin() + qsizetype(at)); continue; }
        put(cell);
        more |= cell.flowAt < FlowTime || cell.comeAt < cell.comeSpan || cell.goneAt >= 0;
    }
    held.reset();
    if (fill(2.0) || more) return true;
    // Qt looks for what is under a resting pointer before a frame in which something was changed, so one frame too early
    // for what this one has put elsewhere: one more.
    if (std::exchange(m_moved, false)) update();
    order();
    return false;
}

// Tab goes from one item to the next as they were made, and they are used again for others. Each takes its place between
// those that are there: a row that is scrolled never comes to rest here, the clock stands still meanwhile.
void FlowRepeater::line(const Cell &cell)
{
    if (!cell.item->activeFocusOnTab()) return;
    const Cell *before = nullptr, *after = nullptr;
    for (const Cell &one : m_cells) {
        if (&one == &cell || one.goneAt >= 0 || !one.item->activeFocusOnTab()) continue;
        if (one.index < cell.index) { if (!before || one.index > before->index) before = &one; }
        else if (!after || one.index < after->index) after = &one;
    }
    if (before) cell.box->stackAfter(before->box);
    else if (after) cell.box->stackBefore(after->box);
}

// After entries have changed places, at rest, all are put in the order they are seen in.
void FlowRepeater::order()
{
    std::vector<const Cell *> all;
    for (const Cell &cell : m_cells) if (cell.goneAt < 0 && cell.item->activeFocusOnTab()) all.push_back(&cell);
    if (all.size() < 2) return;
    std::sort(all.begin(), all.end(), [](const Cell *a, const Cell *b) { return a->index < b->index; });
    QHash<const QQuickItem *, qsizetype> place;
    const QList<QQuickItem *> children = childItems();
    for (qsizetype at = 0; at < children.size(); ++at) place.insert(children[at], at);
    const auto wrong = [&](const Cell *a, const Cell *b) { return place.value(a->box) > place.value(b->box); };
    if (std::adjacent_find(all.begin(), all.end(), wrong) == all.end()) return;
    for (size_t at = 1; at < all.size(); ++at) all[at]->box->stackAfter(all[at - 1]->box);
}
