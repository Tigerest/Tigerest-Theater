#ifndef FILMEND_H
#define FILMEND_H

#include <QString>
#include <QUrl>

// Whether the end that mpv tells of is the end of the film. When the server or the network
// goes away in the middle, mpv shows what it has read and then ends the file as it ends one
// that was shown whole: the next episode began, the room moved on with it, and the server
// was told that the film had been seen. The rule and the words are those of the phone
// (PlaybackContract.cutShortNotice).
class FilmEnd
{
public:
  // What is asked for next. No song and no film behind a page, and no file of this machine:
  // of those a short one has nothing to do with a connection.
  void expect(const QUrl& url, bool film);
  void begin();                          // mpv starts with a file
  void jump();                           // and where it goes on is told later
  void setPlace(double seconds);
  void setLength(double seconds);        // 0: nobody knows, as with live television
  void setRead(qint64 position);         // how far into the file mpv has taken it
  void setSize(qint64 size);
  void hear(const char* prefix, const char* text);   // mpv's log

  // What the viewer is told about a film that ended early, empty after one that did not.
  QString notice() const;
  // The same for the log.
  QString report() const;

private:
  double left() const;
  bool cutShort() const;

  bool m_counts = false;
  bool m_broken = false;                 // curl gave the stream up
  double m_place = -1;
  double m_length = 0;
  qint64 m_read = -1;
  qint64 m_size = 0;
};

#endif
