#ifndef CONNECTIONCHECK_H
#define CONNECTIONCHECK_H

#include <QObject>
#include <QString>
#include <QUrl>

#include <functional>

// What the diagnostic log needs when the player got no connection to the server
// while the page, whose connections are open already, goes on working: whether
// Windows has a proxy set (the page follows it, mpv does not), and whether a new
// direct connection is answered now. Addresses are never part of it.
namespace ConnectionCheck
{
  // mpv's curl stream says "error: Timeout was reached" or "HTTP error 404" before a
  // load fails with nothing but "loading failed". Returns the part that names the cause.
  QString cause(const char* prefix, const char* text);
  // Whether a cause is about the connection, not about what the server answered.
  bool isConnectionFault(const QString& cause);
  void run(const QUrl& url, QObject* parent, std::function<void(const QString&)> done, int limitMs = 5000);
}

#endif
