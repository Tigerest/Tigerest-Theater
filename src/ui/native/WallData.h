#pragma once
#include "PosterField.h"
#include <QAbstractListModel>
#include <QPointer>
#include <QThreadPool>
#include <QVariant>
#include <memory>

// wall.works and wall.view as they come from the page (see the head of native/wallModel.js), read on
// a thread of their own and kept for each library, so that a wall made later has them at once.
struct WallWorks
{
    struct More { QString second, episodes, studios, updated, tone, state; bool warn = false; int rank = 0; };
    QString lib;
    int rev = 0;
    std::vector<WallCard> cards;                             // poster: 'id/tag' or a whole address; the template is filled in by WallData
    std::vector<More> more;
    QVariantMap rest;                                        // everything but the cards
};
struct WallView
{
    QString lib;
    int rev = 0, seq = 0;
    std::vector<int> order;
    QHash<int, QVariantMap> over;
    std::vector<std::pair<int, QString>> groups;
    QVariantMap rest;                                        // everything but order, over and groups
};
Q_DECLARE_METATYPE(std::shared_ptr<const WallWorks>)
Q_DECLARE_METATYPE(std::shared_ptr<const WallView>)

class WallHub : public QObject
{
    Q_OBJECT
public:
    static WallHub *instance();
    void consume(const QString &topic, const QByteArray &json);
    void forget();
    std::shared_ptr<const WallWorks> works(const QString &lib) const { return m_works.value(lib); }
    std::shared_ptr<const WallView> view(const QString &lib) const { return m_views.value(lib); }
    static std::shared_ptr<const WallWorks> readWorks(const QByteArray &json);
    static std::shared_ptr<const WallView> readView(const QByteArray &json);
signals:
    void viewCame(const QString &lib);
private:
    explicit WallHub(QObject *parent);
    ~WallHub() override { m_pool.waitForDone(); }
    void keep(const QString &lib);
    QThreadPool m_pool;                                      // one thread: they come in the order they were sent
    QHash<QString, std::shared_ptr<const WallWorks>> m_works;
    QHash<QString, std::shared_ptr<const WallView>> m_views;
    QStringList m_libs;                                      // the last one used at the end; four are kept
    int m_epoch = 0;
};

// One library's wall: feeds the field, is the model of the list view, and has the texts and numbers
// of the controls as they came.
class WallData : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QString library MEMBER m_lib WRITE setLibrary NOTIFY libraryChanged)
    Q_PROPERTY(QString imageTemplate MEMBER m_template WRITE setImageTemplate NOTIFY libraryChanged)   // images.template of wall.open
    Q_PROPERTY(PosterField *field MEMBER m_field WRITE setField NOTIFY libraryChanged)
    Q_PROPERTY(bool paused MEMBER m_paused WRITE setPaused NOTIFY libraryChanged)          // another page is in front: takes no news until it is back
    Q_PROPERTY(QVariantMap works READ works NOTIFY worksChanged)                            // rev complete enriched failed count scheduleName hint facets columns tagModes
    Q_PROPERTY(QVariantMap view READ view NOTIFY viewChanged)                               // rev seq reason keep focus scroll empty textSeq
    Q_PROPERTY(QVariantMap controls READ controls NOTIFY viewChanged)
    Q_PROPERTY(QVariantList groups READ groups NOTIFY viewChanged)                          // [[first, label, how many], ...]
    Q_PROPERTY(int total READ total NOTIFY viewChanged)                                     // cards on show
    Q_PROPERTY(bool ready READ ready NOTIFY viewChanged)
public:
    enum Role { Key = Qt::UserRole + 1, Title, Second, Meta, Ribbon, Kind, Score, ScoreKind, Episodes, Warn, Rank, Studios, Updated, Tone, State, Unwatched, Done, Fresh, Progress, Poster };

    explicit WallData(QObject *parent = nullptr);
    void setLibrary(const QString &lib);
    void setImageTemplate(const QString &text);
    void setField(PosterField *field);
    void setPaused(bool paused);
    QVariantMap works() const { return m_works ? m_works->rest : QVariantMap(); }
    QVariantMap view() const { return m_view ? m_view->rest : QVariantMap(); }
    QVariantMap controls() const { return view().value(QStringLiteral("controls")).toMap(); }
    QVariantList groups() const;
    int total() const { return int(m_cards.size()); }
    bool ready() const { return m_view != nullptr; }

    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() ? 0 : int(m_cards.size()); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    Q_INVOKABLE QString idAt(int index) const { return index >= 0 && index < total() ? m_cards[size_t(index)].key : QString(); }
    Q_INVOKABLE int indexOf(const QString &id) const;
    Q_INVOKABLE QVariantMap card(int index) const;          // every role of one card
    Q_INVOKABLE QString posterOf(const QString &id, const QString &tag) const;     // an address with {width}, or ""
    // A directory page supplies its server-ordered rows incrementally, without
    // replacing the indexed wall of the same library in WallHub.
    Q_INVOKABLE void directory(const QVariantList &rows, bool append, const QVariantMap &header, const QVariantMap &state);
    static PosterField::Change changeFor(const QString &reason);

signals:
    void libraryChanged();
    void worksChanged();
    void viewChanged();
    // The new cards are in the field. The page puts its scroll position to y at once, without a glide;
    // change says how the cards move (PosterField.Change), focus is the card's place, -1: none.
    void fed(qreal y, int change, int focus);

private:
    void take();
    void feed();
    void place();
    QPointer<PosterField> m_field;
    QString m_lib, m_template;
    bool m_paused = false, m_unplaced = false;               // m_unplaced: the field knew no places yet when it was fed
    std::shared_ptr<const WallWorks> m_works;
    std::shared_ptr<const WallView> m_view;
    std::vector<WallCard> m_cards;                           // in the order shown
    std::vector<WallWorks::More> m_more;
};

// The same wall line by line for the list view: with the name of a season before the first of its
// works where the wall is in groups. A heading has head and many, a work every role of WallData.
class WallLines : public QAbstractListModel
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(WallData *wall MEMBER m_wall WRITE setWall NOTIFY wallChanged)
    Q_PROPERTY(bool headed READ headed NOTIFY read)
public:
    enum Role { Head = WallData::Poster + 1, Many };
    using QAbstractListModel::QAbstractListModel;
    void setWall(WallData *wall);
    bool headed() const { return !m_groups.empty(); }
    int rowCount(const QModelIndex &parent = {}) const override { return parent.isValid() || !m_wall ? 0 : m_wall->total() + int(m_groups.size()); }
    QVariant data(const QModelIndex &index, int role) const override;
    QHash<int, QByteArray> roleNames() const override;
    Q_INVOKABLE bool isHead(int line) const { return workAt(line) < 0; }
signals:
    void wallChanged();
    void read();
private:
    struct Group { int first = 0, many = 0; QString label; };
    int groupAt(int line) const;                              // the last one that begins at or before this line
    int workAt(int line) const;                               // its place in the wall; -1: a heading
    void take();
    QPointer<WallData> m_wall;
    std::vector<Group> m_groups;
};
