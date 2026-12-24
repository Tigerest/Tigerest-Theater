#pragma once
#include "NativeKit.h"
#include "Ticker.h"
#include <QAbstractItemModel>
#include <QPointer>
#include <QQmlComponent>
#include <QQuickItem>
#include <QVariant>
#include <vector>

// A repeater whose items are known by their key: after another filter or order the ones that stay
// flow to their new places, new ones rise in a wave, gone ones fade out, and all of it can be broken
// off by the next change. Only what is in sight has a delegate, and delegates are used again.
//
// The delegate is an Item with `property var modelData` and `property int index`. In a grid and in a
// row it is given the size of a cell; in Wrap it brings its own (implicitWidth, implicitHeight). The
// repeater moves a box round it, so its own x, y, scale and opacity stay free; its z is used.
class FlowRepeater : public QQuickItem
{
    Q_OBJECT
    QML_ELEMENT
    Q_PROPERTY(QVariant model READ model WRITE setModel NOTIFY modelChanged)               // an array, or a model with roles
    Q_PROPERTY(QString keyRole MEMBER m_keyRole NOTIFY layoutChanged)                      // "" : the entry itself
    Q_PROPERTY(QQmlComponent *delegate MEMBER m_delegate WRITE setDelegate NOTIFY layoutChanged)
    Q_PROPERTY(Layout layout MEMBER m_layout WRITE setLayout NOTIFY layoutChanged)
    Q_PROPERTY(int columns MEMBER m_columns WRITE setColumns NOTIFY layoutChanged)         // of a grid; 0: as many as fit
    Q_PROPERTY(qreal cellWidth MEMBER m_cellW WRITE setCellWidth NOTIFY layoutChanged)     // 0 in a grid with columns: shares the width
    Q_PROPERTY(qreal cellHeight MEMBER m_cellH WRITE setCellHeight NOTIFY layoutChanged)
    Q_PROPERTY(qreal gapX MEMBER m_gapX WRITE setGapX NOTIFY layoutChanged)
    Q_PROPERTY(qreal gapY MEMBER m_gapY WRITE setGapY NOTIFY layoutChanged)
    Q_PROPERTY(QRectF view MEMBER m_view WRITE setView NOTIFY viewChanged)                 // the part in sight, in this item; empty: all of it
    Q_PROPERTY(Change change MEMBER m_change NOTIFY changeChanged)                         // what the next model does; back to Reorder after each
    Q_PROPERTY(int motion MEMBER m_motion NOTIFY changeChanged)                            // Kit.Motion; -1: Kit's own
    Q_PROPERTY(bool busy MEMBER m_busy WRITE setBusy NOTIFY changeChanged)                 // the page is covered: everything stands still
    Q_PROPERTY(int count READ count NOTIFY layoutDone)
    Q_PROPERTY(int fitting READ fitting NOTIFY layoutDone)                                 // columns there are now
    Q_PROPERTY(qreal cellWidthNow READ cellWidthNow NOTIFY layoutDone)
public:
    enum Layout { Grid, Row, Wrap };
    Q_ENUM(Layout)
    enum Change { Quiet, Enter, Reorder };
    Q_ENUM(Change)

    explicit FlowRepeater(QQuickItem *parent = nullptr);
    ~FlowRepeater() override;

    QVariant model() const { return m_model; }
    void setModel(const QVariant &model);
    void setDelegate(QQmlComponent *delegate);
    void setLayout(Layout v) { relay(m_layout, v); }
    void setColumns(int v) { relay(m_columns, v); }
    void setCellWidth(qreal v) { relay(m_cellW, v); }
    void setCellHeight(qreal v) { relay(m_cellH, v); }
    void setGapX(qreal v) { relay(m_gapX, v); }
    void setGapY(qreal v) { relay(m_gapY, v); }
    void setView(QRectF view);
    void setBusy(bool busy);
    int count() const { return int(m_keys.size()); }
    int fitting() const { return m_fitting; }
    qreal cellWidthNow() const { return m_width; }
    bool moving() const { return m_clock.running(); }

    Q_INVOKABLE void show(const QVariant &model, Change change);          // model and change in one
    Q_INVOKABLE void enter();                                             // the entrance once more
    Q_INVOKABLE QQuickItem *itemAt(int index) const;                      // null: not in sight
    Q_INVOKABLE int indexOf(const QString &key) const { return m_keys.indexOf(key); }
    Q_INVOKABLE QString keyAt(int index) const { return m_keys.value(index); }
    Q_INVOKABLE QVariant dataAt(int index) const;
    Q_INVOKABLE QRectF rectOf(int index) const;                           // where it stands at rest
    Q_INVOKABLE int next(int index, int dx, int dy) const;                // the arrow keys; -1: nowhere to go that way
    Q_INVOKABLE void setAway(const QString &key, bool away);              // it is flying between two pages: tells the delegate, if it has a property `away`, or hides it

    bool advance(float dt);                                               // the clock calls it; tests may
    int alive() const { return int(m_cells.size()); }
    int made() const { return m_made; }

signals:
    void modelChanged();
    void layoutChanged();
    void layoutDone();
    void viewChanged();
    void changeChanged();
    void itemShown(int index, QQuickItem *item);                          // a delegate stands for this entry from now on
    void itemGone(int index, QQuickItem *item);

protected:
    void componentComplete() override;
    void geometryChange(const QRectF &now, const QRectF &before) override;
    void updatePolish() override;

private:
    struct Cell {
        QQuickItem *box = nullptr, *item = nullptr;
        QString key;
        int index = -1;
        QPointF at, flow;                                                 // where it belongs, and how far from there it started
        float flowAt = 1e9f, comeAt = 0, comeSpan = 0, goneAt = -1, goneFrom = 1;
        float opacity = 1, rise = 0;
        bool away = false;
        QVariant given;                                                   // what the delegate was told last
    };
    struct Spare { QQuickItem *box, *item; QVariant given; };
    template <typename T> void relay(T &field, const T &value) { if (field == value) return; field = value; emit layoutChanged(); m_again = true; polish(); }
    int motionNow() const { return m_motion >= 0 ? m_motion : NativeKit::instance()->motion(); }
    void read();
    void arrange(Change change, bool keyed);
    QRectF place(int index) const;
    bool sees(const QRectF &rect, qreal more) const;
    bool fill(double budget);                                            // true: there is more to make
    float turn(int index) const;
    void line(const Cell &cell);
    void order();
    bool create(int index, bool wave);
    void give(Cell &cell);
    void put(Cell &cell);
    void drop(Cell &cell);
    QPointF shown(const Cell &cell) const;
    Cell *cellOf(int index);
    void measure();

    QVariant m_model;
    QPointer<QAbstractItemModel> m_source;
    QVariantList m_list;                                                  // of an array
    QStringList m_keys;
    QPointer<QQmlComponent> m_delegate;
    QString m_keyRole = QStringLiteral("id");
    Layout m_layout = Grid;
    int m_columns = 0, m_fitting = 1, m_motion = -1, m_made = 0, m_rounds = 0, m_held = 0;
    qreal m_cellW = 0, m_cellH = 0, m_gapX = 0, m_gapY = 0, m_width = 0;
    QRectF m_view;
    QPointF m_carry;                                                      // how far the view was put away from its place for the next model
    Change m_change = Reorder, m_doing = Quiet;
    bool m_busy = false, m_fresh = false, m_again = false, m_filled = false, m_told = false, m_moved = false;
    std::vector<Cell> m_cells;
    std::vector<Spare> m_pool;
    QList<QRectF> m_wrapped;
    QHash<QString, QSizeF> m_sizes;                                       // of Wrap, by key
    float m_since = 0;                                                    // of the last change
    FrameClock m_clock;
};
