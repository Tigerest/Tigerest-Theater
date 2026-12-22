#ifndef EPISODESTILLS_H
#define EPISODESTILLS_H

#include <QCache>
#include <QHash>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QStringList>
#include <QTemporaryDir>
#include <QTimer>
#include <QVector>
#include <functional>
#include <memory>

class QNetworkReply;
class QNetworkRequest;

// Pictures for the player's own pages (the season's episodes, the next episode).
//
// uosc shows a picture with mpv's overlay-add, which takes raw pixels from a file and does not
// scale them well, and mpv uploads every such picture again when one of them changes. So the
// script says how large its tiles are in this window, and gets one strip for the whole row,
// once bright and once dimmed, and the next episode's picture in the size it is shown.
//
// mpv reads the pixels in the colours of the video that is playing: over a PQ video an sRGB
// picture came out at 5310 nits where 141 were due. For those the strip is encoded as
// BT.2020 PQ with white at 203 nits.
//
// The addresses stay here; the script never sees them.
class EpisodeStills : public QObject
{
  Q_OBJECT

public:
  struct Picture
  {
    QString id;    // the queue item it belongs to
    QString row;   // address for the row
    QString large; // address for the next episode's picture
    bool operator==(const Picture& other) const { return id == other.id && row == other.row && large == other.large; }
  };

  // `prepare` adds the client's own headers and TLS settings to a request.
  explicit EpisodeStills(const QString& directory, std::function<void(QNetworkRequest&)> prepare, QObject* parent = nullptr);
  ~EpisodeStills() override;

  void setIgnoreTlsErrors(std::function<bool()> ignore) { m_ignoreTlsErrors = std::move(ignore); }
  // The queue in its order, and which of it is playing (-1 for none).
  void setPictures(const QVector<Picture>& pictures, int current);
  // What the script asks for, as it sent it.
  void request(const QByteArray& json);
  // Playback is over: nothing is on its way any more and the files go.
  void clear();

Q_SIGNALS:
  void ready(const QJsonObject& stills);

private:
  struct Request
  {
    QString queue, space;
    int k = 0, first = 0, count = 0, width = 0, height = 0, gap = 0, nextWidth = 0, nextHeight = 0;
    bool valid = false;
    bool operator==(const Request& other) const;
  };

  void begin();
  void fetch(const QString& address);
  void arrived(QNetworkReply* reply);
  void compose();
  void stop();

  QNetworkAccessManager* m_network;
  std::function<void(QNetworkRequest&)> m_prepare;
  std::function<bool()> m_ignoreTlsErrors;
  QString m_directory;
  std::unique_ptr<QTemporaryDir> m_files;
  QVector<Picture> m_pictures;
  int m_current = -1;
  Request m_request;
  bool m_done = false; // the request and the pictures as they are have been answered in full
  QHash<QString, QNetworkReply*> m_pending;
  QCache<QString, QByteArray> m_bytes; // cost in bytes
  QTimer m_partial;
  int m_turn = 0;     // numbers the files
  int m_shown = 0;    // the newest turn handed out
  int m_epoch = 0;    // results from before a clear() or a new request do not count
  QStringList m_live; // the files handed out last, and those before them
  QStringList m_old;
};

#endif // EPISODESTILLS_H
