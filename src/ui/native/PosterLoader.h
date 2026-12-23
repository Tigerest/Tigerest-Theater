#pragma once
#include <QImage>
#include <QObject>
#include <QPointer>
#include <QSize>
#include <QtQml/qqmlregistration.h>
#include <atomic>
#include <functional>
#include <memory>

// Where the pictures of a wall come from. The field knows nothing of servers: the client gives it its
// PictureStore, the tests one that makes pictures up.
class PosterLoader : public QObject
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("")
public:
    explicit PosterLoader(QObject *parent = nullptr) : QObject(parent) {}
    struct Request {
        QString poster;                              // WallCard::poster
        QSize layer;                                 // the picture must come back in exactly this size (fitCover)
        int urgency = 0;                             // 0: in sight, 1: beside it
        std::shared_ptr<std::atomic<bool>> dropped;  // set when nobody waits any more
        std::function<void(QImage, bool away)> done; // any thread, exactly once; a null picture: there is none, or (away) its server did not answer
    };
    virtual void load(Request request) = 0;          // called on the GUI thread, must not block

    static PosterLoader *shared() { return s_shared; }
    static void share(PosterLoader *loader) { s_shared = loader; }
signals:
    void serverBack(const QString &server);          // it answers again: what did not come from an address that begins like this is worth another try
private:
    static inline QPointer<PosterLoader> s_shared;
};
