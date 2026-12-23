#pragma once
#include "PosterLoader.h"
#include <QCache>
#include <QElapsedTimer>
#include <QHash>
#include <QMutex>
#include <QNetworkAccessManager>
#include <QSslConfiguration>
#include <QThread>
#include <QThreadPool>
#include <QTimer>
#include <deque>
#include <vector>

// All pictures of the native pages: from memory, from the disk, or from the server; read and made as
// large as they are shown on threads of its own. An address may hold {width}, which becomes the width
// asked for in steps of 100, so that a window drawn wider does not fetch everything again.
// Also takes data: addresses, qrc: and local files. No address is ever written to the log.
class PictureStore : public PosterLoader
{
    Q_OBJECT
    QML_ELEMENT
    QML_UNCREATABLE("")
    Q_PROPERTY(int fade MEMBER m_fade NOTIFY fadeChanged)    // ms a picture takes to come up, unless the Picture says otherwise
    Q_PROPERTY(qreal zoom MEMBER m_zoom NOTIFY zoomChanged)  // of the pages: pictures are made that much finer
public:
    struct Options {
        QString folder;                                      // empty: nothing is kept on the disk
        qint64 limit = 300ll * 1024 * 1024;
        qsizetype memory = 96 * 1024 * 1024;
        QByteArray userAgent;
        std::function<bool()> ignoreTlsErrors;               // asked on the GUI thread with every request
        std::function<QSslConfiguration()> tls;              // as well: whom the client trusts. None: Qt's own
        QHash<QString, std::function<QImage(const QString &, QSize)>> makers;    // by scheme, before anything else: the preview's pictures
        int second = 1000;                                   // ms: for a test, how fast a server that is away is asked again
    };
    enum Treat {
        Whole,          // the whole picture, no larger than it takes to cover `size`
        Cover,          // cut to exactly `size`
        Blur            // tiny and soft, for the ground of a page; `size` is not used
    };
    struct Got {
        QImage image;                                        // null: there is none
        bool away = false;                                   // the server did not answer: serverBack() will tell when it does
    };
    struct Want {
        QString source;
        QSize size;                                          // device pixels
        Treat treat = Whole;
        int urgency = 0;                                     // 0: in sight, 1: beside it, 2: some time
        std::shared_ptr<std::atomic<bool>> dropped;
        std::function<void(Got)> done;                       // any thread, exactly once
    };

    explicit PictureStore(Options options, QObject *parent = nullptr);
    ~PictureStore() override;

    void fetch(Want want);                                   // GUI thread
    QImage held(const QString &source, QSize size, Treat treat);     // at once, when it is in memory
    void load(Request request) override;
    Q_INVOKABLE void forget();                               // the account or the server is another one: nothing stays in memory
    int fade() const { return m_fade; }
    qreal zoom() const { return m_zoom; }
    int pending() const { return m_pending; }
    int fetched() const { return m_fetched; }                // from the server, since the start
    bool away() const { return m_away > 0; }                 // one of the servers is

    static PictureStore *instance() { return qobject_cast<PictureStore *>(shared()); }
    static QImage softened(const QImage &picture);           // the Blur of any picture
    static QString filled(QString source, int width);        // {width}

signals:
    void fadeChanged();
    void zoomChanged();

private:
    struct Tls { bool ignore = false; QSslConfiguration own; };
    struct Waiter { Want want; Tls tls; };
    struct Flight { QNetworkReply *reply = nullptr; std::vector<Waiter> waiters; QString file, server; int urgency = 0; };
    // Each server for itself: one that says nothing must not hold up the pictures of another.
    struct Missed { int times = 0, turn = -1; };
    struct Server {
        int running = 0, wait = 0, wrong = 0;                // wait: seconds until the next probe; wrong: errors in a row
        bool away = false, held = false;                     // held: we asked too much (429), nothing is sent until the probe
        int turn = 0;                                        // how often it has come back
        QHash<QString, Missed> missed;
        QString probed;
        Tls tls;
        QTimer *probe = nullptr;
        QElapsedTimer since;                                 // it went away
    };
    static QString memoryKey(const Want &want) { return want.source + u'|' + QString::number(want.size.width()) + u'x' + QString::number(want.size.height()) + u'|' + QString::number(want.treat); }
    void finish(const Want &want, Got got);
    void look(Waiter waiter);                                // a thread of the pool: the disk, or on to the server
    void decode(const Want &want, const QByteArray &body, const QString &file);
    void keep(const Want &want, QImage image);
    static QImage make(QByteArray body, const Want &want);
    static QImage fit(QImage image, const Want &want);
    QString fileOf(const QString &source) const;
    // The thread of the network
    void queue(Waiter waiter, const QString &file);
    void next();
    void sweep();
    void start(const QString &source);
    QNetworkReply *get(const QString &source, const Tls &tls, int patience);
    void arrived(const QString &source);
    void gone(const QString &server, const QString &source, const Tls &tls, int hold);
    void back(const QString &server);
    void probe(const QString &server);
    void trim();

    Options m_options;
    QMutex m_mutex;                                          // for m_memory
    QCache<QString, QImage> m_memory;
    QThreadPool m_pool;
    QThread m_netThread;
    QNetworkAccessManager *m_net;
    QHash<QString, Server> m_servers;
    QHash<QString, Flight> m_flights;                        // waiting and under way, by address
    std::deque<QString> m_line[3];                           // by urgency
    std::atomic<bool> m_closing{false};
    std::atomic<int> m_away{0}, m_pending{0}, m_fetched{0};
    std::atomic<qint64> m_written{0};
    int m_fade = 260;
    qreal m_zoom = 1;
};
