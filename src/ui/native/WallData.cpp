#include "WallData.h"
#include <QCoreApplication>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

namespace {
QString s(const QJsonArray &from, int at) { return from.at(at).toString(); }
}

// ---- reading --------------------------------------------------------------------------------

std::shared_ptr<const WallWorks> WallHub::readWorks(const QByteArray &json)
{
    QJsonObject all = QJsonDocument::fromJson(json).object();
    const QJsonArray cards = all.take(QLatin1String("cards")).toArray(), addresses = all.take(QLatin1String("addresses")).toArray();
    auto works = std::make_shared<WallWorks>();
    works->lib = all[QLatin1String("lib")].toString();
    works->rev = all[QLatin1String("rev")].toInt();
    works->cards.reserve(size_t(cards.size()));
    works->more.reserve(size_t(cards.size()));
    for (qsizetype at = 0; at < cards.size(); ++at) {
        const QJsonArray from = cards[at].toArray();
        WallCard card;
        card.key = s(from, 0); card.title = s(from, 1); card.ribbon = s(from, 2); card.kind = s(from, 3); card.meta = s(from, 4); card.tags = s(from, 5);
        const int flags = from.at(6).toInt();
        card.done = flags & 1; card.fresh = flags & 2;
        card.unwatched = from.at(7).toInt();
        card.progress = float(from.at(8).toDouble() / 100);
        card.score = s(from, 9);
        const int kind = from.at(10).toInt();
        card.tmdb = kind == 1; card.top = kind == 2;
        const QString tag = s(from, 11), whole = addresses.at(at).toString();
        card.poster = !whole.isEmpty() ? whole : tag.isEmpty() || tag.contains(u'/') ? tag : card.key + u'/' + tag;
        works->cards.push_back(std::move(card));
        works->more.push_back({s(from, 12), s(from, 13), s(from, 16), s(from, 17), s(from, 18), s(from, 19), from.at(14).toInt() != 0 || from.at(14).toBool(), from.at(15).toInt()});
    }
    works->rest = all.toVariantMap();
    return works;
}

std::shared_ptr<const WallView> WallHub::readView(const QByteArray &json)
{
    QJsonObject all = QJsonDocument::fromJson(json).object();
    const QJsonArray order = all.take(QLatin1String("order")).toArray(), groups = all.take(QLatin1String("groups")).toArray();
    const QJsonObject over = all.take(QLatin1String("over")).toObject();
    auto view = std::make_shared<WallView>();
    view->lib = all[QLatin1String("lib")].toString();
    view->rev = all[QLatin1String("rev")].toInt();
    view->seq = all[QLatin1String("seq")].toInt();
    view->order.reserve(size_t(order.size()));
    for (const QJsonValue &one : order) view->order.push_back(one.toInt());
    for (auto one = over.begin(); one != over.end(); ++one) view->over.insert(one.key().toInt(), one.value().toObject().toVariantMap());
    for (const QJsonValue &one : groups) view->groups.emplace_back(one.toArray().at(0).toInt(), one.toArray().at(1).toString());
    view->rest = all.toVariantMap();
    return view;
}

WallHub::WallHub(QObject *parent) : QObject(parent) { m_pool.setMaxThreadCount(1); m_pool.setExpiryTimeout(20000); }

WallHub *WallHub::instance()
{
    static QPointer<WallHub> hub;
    if (!hub) hub = new WallHub(QCoreApplication::instance());
    return hub;
}

void WallHub::consume(const QString &topic, const QByteArray &json)
{
    if (topic != u"wall.works" && topic != u"wall.view") return;
    m_pool.start([this, works = topic == u"wall.works", json, epoch = m_epoch] {
        if (works) {
            auto got = readWorks(json);
            QMetaObject::invokeMethod(this, [this, got, epoch] { if (epoch != m_epoch) return; keep(got->lib); m_works.insert(got->lib, got); }, Qt::QueuedConnection);
        } else {
            auto got = readView(json);
            QMetaObject::invokeMethod(this, [this, got, epoch] {
                if (epoch != m_epoch) return;
                // Places in the cards of another reading mean nothing.
                if (const auto works = m_works.value(got->lib); !works || works->rev != got->rev) return;
                m_views.insert(got->lib, got);
                emit viewCame(got->lib);
            }, Qt::QueuedConnection);
        }
    });
}

void WallHub::keep(const QString &lib)
{
    m_libs.removeAll(lib);
    m_libs.append(lib);
    while (m_libs.size() > 4) { const QString old = m_libs.takeFirst(); m_works.remove(old); m_views.remove(old); }
}

void WallHub::forget() { ++m_epoch; m_works.clear(); m_views.clear(); m_libs.clear(); }

// ---- one wall -------------------------------------------------------------------------------

WallData::WallData(QObject *parent) : QAbstractListModel(parent)
{
    // The cards follow with the view of the same reading; until then the old ones stand.
    connect(WallHub::instance(), &WallHub::viewCame, this, [this](const QString &lib) { if (lib == m_lib && !m_paused) take(); });
}

void WallData::setLibrary(const QString &lib)
{
    if (lib == m_lib) return;
    m_lib = lib;
    m_works.reset(); m_view.reset();
    emit libraryChanged();
    take();
}

void WallData::setImageTemplate(const QString &text)
{
    if (text == m_template) return;
    m_template = text;
    emit libraryChanged();
    if (m_view) feed();
}

void WallData::setField(PosterField *field)
{
    if (field == m_field) return;
    if (m_field) disconnect(m_field, nullptr, this, nullptr);
    m_field = field;
    if (field) connect(field, &PosterField::layoutChanged, this, [this] { if (m_unplaced) QMetaObject::invokeMethod(this, &WallData::place, Qt::QueuedConnection); });
    emit libraryChanged();
    if (m_view) feed();
}

void WallData::setPaused(bool paused)
{
    if (paused == m_paused) return;
    m_paused = paused;
    emit libraryChanged();
    if (!paused && WallHub::instance()->view(m_lib) != m_view) take();
}

PosterField::Change WallData::changeFor(const QString &reason)
{
    if (reason == u"open") return PosterField::Enter;
    if (reason == u"data" || reason == u"back" || reason == u"page") return PosterField::Quiet;
    return PosterField::Reorder;                             // facet, preset, text, sort, view
}

QString WallData::posterOf(const QString &id, const QString &tag) const
{
    if (tag.isEmpty() || m_template.isEmpty()) return {};
    QString address = m_template;
    return address.replace(QStringLiteral("{id}"), id).replace(QStringLiteral("{tag}"), tag);
}

void WallData::take()
{
    const auto works = WallHub::instance()->works(m_lib);
    const auto view = WallHub::instance()->view(m_lib);
    if (!works || !view || view->rev != works->rev) return;
    const bool other = works != m_works;
    m_works = works; m_view = view;
    if (other) emit worksChanged();
    feed();
}

void WallData::directory(const QVariantList &rows, bool append, const QVariantMap &header, const QVariantMap &state)
{
    auto works = append && m_works ? std::make_shared<WallWorks>(*m_works) : std::make_shared<WallWorks>();
    auto view = std::make_shared<WallView>();
    works->lib = view->lib = m_lib;
    works->rest = header;
    view->rest = state;
    const auto count = works->cards.size() + size_t(rows.size());
    works->cards.reserve(count);
    works->more.reserve(count);
    for (const QVariant &value : rows) {
        const auto row = value.toMap();
        WallCard card;
        card.key = row.value(QStringLiteral("id")).toString();
        card.title = row.value(QStringLiteral("title")).toString();
        card.meta = row.value(QStringLiteral("caption")).toString();
        card.poster = row.value(QStringLiteral("picture")).toString();
        card.done = row.value(QStringLiteral("played")).toBool();
        card.progress = row.value(QStringLiteral("percent")).toFloat() / 100;
        works->cards.push_back(std::move(card));
        WallWorks::More more;
        more.second = row.value(QStringLiteral("subtitle")).toString();
        more.updated = row.value(QStringLiteral("added")).toString();
        more.state = row.value(QStringLiteral("status")).toString();
        works->more.push_back(std::move(more));
    }
    view->order.reserve(count);
    for (size_t n = 0; n < count; ++n) view->order.push_back(int(n));
    m_works = works;
    m_view = view;
    emit worksChanged();
    feed();
}

void WallData::feed()
{
    beginResetModel();
    m_cards.clear(); m_more.clear();
    m_cards.reserve(m_view->order.size()); m_more.reserve(m_view->order.size());
    size_t group = 0;
    QString heading;
    for (size_t at = 0; at < m_view->order.size(); ++at) {
        const int place = m_view->order[at];
        if (group < m_view->groups.size() && int(at) >= m_view->groups[group].first) heading = m_view->groups[group++].second;
        if (place < 0 || place >= int(m_works->cards.size())) continue;
        WallCard card = m_works->cards[size_t(place)];
        WallWorks::More more = m_works->more[size_t(place)];
        card.group = heading;
        if (const auto over = m_view->over.constFind(place); over != m_view->over.cend()) {
            const auto text = [&](const char *name, QString &to) { if (const auto one = over->constFind(QLatin1String(name)); one != over->cend()) to = one->toString(); };
            text("ribbon", card.ribbon); text("kind", card.kind); text("meta", card.meta); text("episodes", more.episodes);
            if (over->contains(QStringLiteral("warn"))) more.warn = over->value(QStringLiteral("warn")).toBool();
            if (const auto score = over->constFind(QStringLiteral("score")); score != over->cend()) {
                const QVariantList both = score->toList();
                card.score = both.value(0).toString(); card.tmdb = both.value(1).toInt() == 1; card.top = both.value(1).toInt() == 2;
            }
            if (const auto poster = over->constFind(QStringLiteral("poster")); poster != over->cend()) { const QString tag = poster->toString(); card.poster = tag.isEmpty() || tag.contains(u'/') ? tag : card.key + u'/' + tag; }
        }
        if (!card.poster.isEmpty() && !card.poster.contains(u"://") && !card.poster.contains(u':')) { const auto slash = card.poster.indexOf(u'/'); card.poster = posterOf(card.poster.left(slash), card.poster.mid(slash + 1)); }
        m_cards.push_back(std::move(card));
        m_more.push_back(std::move(more));
    }
    endResetModel();
    const QVariantMap &rest = m_view->rest;
    const PosterField::Change change = changeFor(rest.value(QStringLiteral("reason")).toString());
    const int focus = indexOf(rest.value(QStringLiteral("focus")).toString());
    const qreal here = m_field ? m_field->scrollY() : 0;
    // Left before it was ever scrolled, or by the web page: only the work is known. It may stand there already.
    const bool byWork = rest.value(QStringLiteral("reason")).toString() == u"back" && focus >= 0 && rest.value(QStringLiteral("scroll")).isNull();
    qreal y = byWork || rest.value(QStringLiteral("keep")).toBool() ? here : std::max(0.0, rest.value(QStringLiteral("scroll")).toDouble());
    if (m_field) {
        m_field->setCards(m_cards, change, y, focus);
        if (byWork) y = m_field->scrollFor(focus, m_field->topPad(), m_field->bottomPad());
        m_unplaced = !m_field->laidOut() && (byWork || y > 0 && !rest.value(QStringLiteral("keep")).toBool());
    }
    emit viewChanged();
    emit fed(y, change, focus);
}

// The page was made while its cards were already here: now it is laid out and can go where the wall was left.
void WallData::place()
{
    if (!m_unplaced || !m_view || !m_field || !m_field->laidOut()) return;
    m_unplaced = false;
    const int focus = indexOf(m_view->rest.value(QStringLiteral("focus")).toString());
    const QVariant scroll = m_view->rest.value(QStringLiteral("scroll"));
    emit fed(scroll.isNull() ? m_field->scrollFor(focus, m_field->topPad(), m_field->bottomPad()) : std::max(0.0, scroll.toDouble()), PosterField::Quiet, focus);
}

QVariantList WallData::groups() const
{
    QVariantList all;
    for (size_t at = 0; m_view && at < m_view->groups.size(); ++at) {
        const int first = m_view->groups[at].first, next = at + 1 < m_view->groups.size() ? m_view->groups[at + 1].first : total();
        if (first < total()) all << QVariant(QVariantList{first, m_view->groups[at].second, next - first});
    }
    return all;
}

int WallData::indexOf(const QString &id) const
{
    if (!id.isEmpty()) for (size_t at = 0; at < m_cards.size(); ++at) if (m_cards[at].key == id) return int(at);
    return -1;
}

QHash<int, QByteArray> WallData::roleNames() const
{
    static const QHash<int, QByteArray> names{{Key, "id"}, {Title, "title"}, {Second, "second"}, {Meta, "meta"}, {Ribbon, "ribbon"}, {Kind, "kind"}, {Score, "score"}, {ScoreKind, "scoreKind"}, {Episodes, "episodes"}, {Warn, "warn"}, {Rank, "rank"},
        {Studios, "studios"}, {Updated, "updated"}, {Tone, "tone"}, {State, "state"}, {Unwatched, "unwatched"}, {Done, "done"}, {Fresh, "fresh"}, {Progress, "progress"}, {Poster, "poster"}};
    return names;
}

QVariant WallData::data(const QModelIndex &index, int role) const
{
    if (index.row() < 0 || index.row() >= total()) return {};
    const WallCard &card = m_cards[size_t(index.row())];
    const WallWorks::More &more = m_more[size_t(index.row())];
    switch (role) {
    case Key: return card.key;
    case Title: return card.title;
    case Second: return more.second;
    case Meta: return card.meta;
    case Ribbon: return card.ribbon;
    case Kind: return card.kind;
    case Score: return card.score;
    case ScoreKind: return card.tmdb ? 1 : card.top ? 2 : 0;
    case Episodes: return more.episodes;
    case Warn: return more.warn;
    case Rank: return more.rank;
    case Studios: return more.studios;
    case Updated: return more.updated;
    case Tone: return more.tone;
    case State: return more.state;
    case Unwatched: return card.unwatched;
    case Done: return card.done;
    case Fresh: return card.fresh;
    case Progress: return card.progress;
    case Poster: return card.poster;
    }
    return {};
}

QVariantMap WallData::card(int index) const
{
    QVariantMap all;
    if (index < 0 || index >= total()) return all;
    const QHash<int, QByteArray> names = roleNames();
    for (auto one = names.cbegin(); one != names.cend(); ++one) all.insert(QString::fromLatin1(one.value()), data(this->index(index), one.key()));
    return all;
}

// ---- the list ------------------------------------------------------------------------------

void WallLines::setWall(WallData *wall)
{
    if (wall == m_wall) return;
    if (m_wall) disconnect(m_wall, nullptr, this, nullptr);
    m_wall = wall;
    if (wall) connect(wall, &WallData::modelReset, this, &WallLines::take);
    emit wallChanged();
    take();
}

void WallLines::take()
{
    beginResetModel();
    m_groups.clear();
    if (m_wall) for (const QVariant &one : m_wall->groups()) { const QVariantList group = one.toList(); m_groups.push_back({group[0].toInt(), group[2].toInt(), group[1].toString()}); }
    endResetModel();
    emit read();
}

int WallLines::groupAt(int line) const
{
    const auto after = std::partition_point(m_groups.begin(), m_groups.end(), [&](const Group &one) { return one.first + int(&one - m_groups.data()) <= line; });
    return int(after - m_groups.begin()) - 1;
}

int WallLines::workAt(int line) const
{
    if (!m_wall || line < 0 || line >= rowCount()) return -1;
    const int group = groupAt(line);
    return group >= 0 && m_groups[size_t(group)].first + group == line ? -1 : line - group - 1;
}

QVariant WallLines::data(const QModelIndex &index, int role) const
{
    if (!m_wall || index.row() < 0 || index.row() >= rowCount()) return {};
    const int work = workAt(index.row());
    if (work >= 0) return role >= Head ? QVariant() : m_wall->data(m_wall->index(work), role);
    const Group &group = m_groups[size_t(groupAt(index.row()))];
    return role == WallData::Key ? QVariant(QStringLiteral("group-") + group.label) : role == Head ? QVariant(group.label) : role == Many ? QVariant(group.many) : QVariant();
}

QHash<int, QByteArray> WallLines::roleNames() const
{
    static const QHash<int, QByteArray> names = [] { QHash<int, QByteArray> all = WallData().roleNames(); all.insert(Head, "head"); all.insert(Many, "many"); return all; }();
    return names;
}
