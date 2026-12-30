#ifndef ADDRESSWORLD_H
#define ADDRESSWORLD_H

#include <QNetworkReply>
#include <QSslConfiguration>
#include <QSslError>

#include "AddressWatch.h"

// The real network of AddressWatch.
class SystemAddressWorld : public AddressWorld
{
public:
  struct Setup
  {
    std::function<QSslConfiguration()> tls;
    std::function<QByteArray()> userAgent;
    std::function<void()> renewPage;       // makes the web engine forget the names it has looked up
    AddressRules::Limits limits;
  };
  explicit SystemAddressWorld(Setup setup) : m_setup(std::move(setup)) {}

  bool offline() const override;
  void viaProxy(const QUrl& base, std::function<void(bool)> done) override;
  void lookUp(const QString& name, std::function<void(const QStringList&)> done) override;
  bool asksAgain() const override;
  void drop(const QString& name) override;
  void look(const QUrl& base, const QString& address, const AddressRules::Known& known, std::function<void(const AddressRules::Seen&)> done) override;
  void renew() override;

  // valid | other-name | expired | untrusted
  static QString certificateFault(const QList<QSslError>& errors);
  // The event of AddressRules::mayBeTheAddress for a request that failed, empty for an answer of the server.
  static QString eventOf(const QNetworkReply* reply, const QList<QSslError>& errors = {});
  // The same for Chromium's own number of a page that did not load.
  static QString eventOfPage(int code);

private:
  void lookAtCertificate(const QUrl& base, const QString& address, std::function<void(const AddressRules::Seen&)> done);
  void askWhoItIs(const QUrl& base, const QString& address, std::function<void(const AddressRules::Seen&)> done);

  Setup m_setup;
  QObject m_owner;                         // of sockets and requests under way
};

#endif
