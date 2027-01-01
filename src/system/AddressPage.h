#ifndef ADDRESSPAGE_H
#define ADDRESSPAGE_H

#include <QObject>
#include <QTimer>
#include <QUrl>

#include "AddressWatch.h"

// The server's page that did not come: what the error page says about it, and when it is loaded
// once more by itself. For webview.qml only; pages do not see it.
class AddressPage : public QObject
{
  Q_OBJECT
  // Somebody reads the error: only then the repeats go on.
  Q_PROPERTY(bool watched READ watched WRITE setWatched NOTIFY watchedChanged)
  // The first line of the error page. Empty: this fault says nothing of the server's address.
  Q_PROPERTY(QString text READ text NOTIFY textChanged)

public:
  // Gives the server's base address and its id for the address of a page, no base for another page.
  using Find = std::function<AddressWatch::Question(const QUrl& page)>;
  AddressPage(AddressWatch* watch, Find find, QObject* parent = nullptr);

  bool watched() const { return m_watched; }
  void setWatched(bool watched);
  QString text() const { return m_text; }

  Q_INVOKABLE void started(const QUrl& page);
  Q_INVOKABLE void loaded();
  // Chromium's number: below zero for a fault of the connection.
  Q_INVOKABLE void failed(const QUrl& page, int code);
  // The viewer has gone elsewhere, or the load was stopped.
  Q_INVOKABLE void left();

  static QString away();
  static QString trying();
  static QString offline();
  static QString proxy();

signals:
  void watchedChanged();
  void textChanged();
  // Once for each round, and only when the server has proved to be there.
  void loadAgain(const QUrl& page);

private:
  void ask(const QString& event, AddressWatch::Cause cause);
  void take(const AddressWatch::Answer& answer);
  void load();
  void again();
  void forget();
  void say(const QString& text);

  AddressWatch* m_watch;
  Find m_find;
  AddressWatch::Question m_question;
  QUrl m_page;
  bool m_watched = false;
  bool m_own = false;                      // the load that begins is a repeat of ours
  bool m_failed = false;
  bool m_asking = false;
  bool m_ready = false;                    // the server is there, but nobody looks
  quint64 m_turn = 0;                      // only the last question's answer counts
  QString m_event;
  QString m_text;
  QTimer m_slow;
  QTimer m_repeat;
};

#endif
