#ifndef SEEKPREVIEWS_H
#define SEEKPREVIEWS_H

#include <QByteArray>
#include <QHash>
#include <QJsonObject>
#include <QNetworkAccessManager>
#include <QObject>
#include <QStringList>
#include <QTemporaryDir>
#include <functional>
#include <memory>

class QNetworkReply;
class QNetworkRequest;

// The picture over the seek line: what the video shows at the time under the cursor.
//
// The server has made them already, one every ten seconds or so, and gives all of an item's in
// one file (BIF: a table of times, then a JPEG for each). It is fetched once per item, when the
// control bar first shows, and kept in memory; nothing here opens the video a second time,
// which a cloud drive would count as another download.
//
// uosc says which time and how large, and gets one picture as raw pixels (see PlayerPixels).
// The address stays here.
class SeekPreviews : public QObject
{
  Q_OBJECT

public:
  // `prepare` adds the client's own headers and TLS settings to a request.
  explicit SeekPreviews(const QString& directory, std::function<void(QNetworkRequest&)> prepare, QObject* parent = nullptr);
  ~SeekPreviews() override;

  void setIgnoreTlsErrors(std::function<bool()> ignore) { m_ignoreTlsErrors = std::move(ignore); }
  // The file of the item that plays now; empty for none.
  void setSource(const QString& address);
  // {"at": seconds, "w": pixels, "h": pixels, "space": "sdr"|"pq"}: the picture of that time, no
  // larger than that. Without "at" it only makes sure that the file is here.
  void request(const QByteArray& json);

Q_SIGNALS:
  // {"there": true} while there may be pictures, with {"file", "w", "h", "space", "at", "every"}
  // once there is one. Empty: this item has none.
  void changed(const QJsonObject& state);

private:
  struct Request
  {
    double at = 0;
    int width = 0, height = 0;
    bool pq = false;
    bool valid = false;
  };

  void fetch();
  void arrived();
  void answer();
  void drop();
  int nearest(double seconds) const;
  QByteArray picture(int index) const;

  QNetworkAccessManager* m_network;
  std::function<void(QNetworkRequest&)> m_prepare;
  std::function<bool()> m_ignoreTlsErrors;
  QString m_directory, m_address;
  std::unique_ptr<QTemporaryDir> m_files;
  QNetworkReply* m_reply = nullptr;
  QByteArray m_bytes; // the file
  int m_count = 0;    // pictures in it
  double m_unit = 1;  // seconds a step of its times stands for
  Request m_request;  // the newest one, until it is answered
  bool m_busy = false;
  int m_epoch = 0;    // what was on its way for an earlier source does not count
  int m_turn = 0;     // numbers the files
  QHash<QString, QJsonObject> m_made; // by picture and size
  QStringList m_order;                // oldest first
};

#endif // SEEKPREVIEWS_H
