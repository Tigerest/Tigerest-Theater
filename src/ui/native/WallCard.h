#pragma once
#include <QColor>
#include <QImage>
#include <QJsonObject>
#include <QSize>
#include <QString>

// One card, in the words of AnimeIndex.view(): what the page's own script already works out.
struct WallCard
{
    QString key;                               // unique in the wall: the work's id, with the season where a wall lists seasons
    QString poster;                            // what the loader is asked for; empty: no picture
    QString title, meta, tags, ribbon, kind;   // kind of the ribbon: "", airing, gap, soon
    QString group;                             // the heading it stands under; empty: none
    QString score;
    bool top = false, tmdb = false;            // of the score
    int unwatched = 0;
    bool fresh = false, done = false;
    float progress = 0;

    static WallCard fromJson(const QJsonObject &from);
    bool sameTexts(const WallCard &o) const
    {
        return title == o.title && meta == o.meta && tags == o.tags && ribbon == o.ribbon && kind == o.kind && score == o.score
            && top == o.top && tmdb == o.tmdb && unwatched == o.unwatched && fresh == o.fresh && done == o.done;
    }
};

// How the texts of a card are laid out in their layer. Everything in device pixels, so that a layer
// is shown one to one: the strip with the badges, the ribbon's words, the caption, one below the other.
struct LabelStyle
{
    QSize layer;                               // of the texture; the texts use `width` of it
    int width = 0;                             // the card's, device pixels
    int captionHeight = 0;
    qreal dpr = 1;
    QStringList families;
    QColor accent{0xff, 0xb6, 0x38}, text{0xf6, 0xf8, 0xfc}, dim{0xd1, 0xd6, 0xdf}, mute{0xa6, 0xae, 0xbd}, meta{0xbc, 0xba, 0xb3};

    static constexpr int Badges = 46, Ribbon = 60, Gap = 2;     // logical pixels
    static constexpr int above() { return Badges + Gap + Ribbon + Gap; }
    static int layerHeight(int caption) { return above() + caption; }
};

struct PaintedLabel
{
    QImage image;
    bool badges = false;
    float shade = 0;                           // logical height of the ground under the ribbon, 0: no ribbon
    float titleEnds = 0;                       // logical, from the top of the caption
    float dpr = 1;                             // it was painted for: the picture is shown a while longer after a change of size
};

void readyForLabels();                                                         // before several threads paint; once is enough for the program
PaintedLabel paintLabel(const WallCard &card, const LabelStyle &style);        // any thread
QImage fitCover(const QImage &picture, QSize layer);                           // any thread; object-fit: cover, ready for the texture
