#include "AddressPage.h"

#include <utility>

#include "AddressWorld.h"

QString AddressPage::away() { return QStringLiteral("连不上服务器。可能没有开机，或者网络断了。会自动再试。"); }
QString AddressPage::trying() { return QStringLiteral("服务器没有回应，正在再试…"); }
QString AddressPage::offline() { return QStringLiteral("没有连上网络，连上以后会自动再试。"); }
QString AddressPage::proxy() { return QStringLiteral("连不上服务器。网页要经过系统代理，可以在代理软件里让这台服务器不走代理。"); }

AddressPage::AddressPage(AddressWatch* watch, Find find, QObject* parent) : QObject(parent), m_watch(watch), m_find(std::move(find))
{
  m_slow.setSingleShot(true);
  m_repeat.setSingleShot(true);
  connect(&m_slow, &QTimer::timeout, this, [this] { ask(QStringLiteral("slow"), m_question.cause); });
  connect(&m_repeat, &QTimer::timeout, this, [this] {
    if (m_failed && m_watched) ask(m_event, AddressWatch::Cause::Timer);
  });
}

void AddressPage::say(const QString& text)
{
  if (m_text == text) return;
  m_text = text;
  emit textChanged();
}

void AddressPage::started(const QUrl& page)
{
  const bool own = std::exchange(m_own, false);
  forget();
  m_question = m_find(page);
  m_page = page;
  if (!own) say({});
  if (m_question.base.isEmpty()) return;
  // F5, the link of the error page, another server: at once, and the waits begin anew.
  m_question.cause = own ? AddressWatch::Cause::Failure : AddressWatch::Cause::Viewer;
  m_slow.start(m_watch->limits().slowAfterMs);
}

void AddressPage::loaded()
{
  if (!m_question.base.isEmpty()) m_watch->through(m_question.base);
  m_own = false;
  left();
}

void AddressPage::left()
{
  forget();
  say({});
}

void AddressPage::forget()
{
  ++m_turn;
  m_failed = m_asking = m_ready = false;
  m_slow.stop();
  m_repeat.stop();
}

void AddressPage::failed(const QUrl& page, int code)
{
  forget();
  m_own = false;
  if (m_question.base.isEmpty()) m_question = m_find(page);
  m_page = page;
  m_event = SystemAddressWorld::eventOfPage(code);
  m_failed = !m_question.base.isEmpty() && AddressRules::mayBeTheAddress(m_event);
  if (!m_failed) { say({}); return; }
  // A round that began while the page was only slow is joined, and tells about this fault as well.
  ask(m_event, m_question.cause);
}

void AddressPage::ask(const QString& event, AddressWatch::Cause cause)
{
  m_asking = true;
  if (m_failed) say(trying());
  AddressWatch::Question question = m_question;
  question.event = event;
  question.cause = cause;
  question.watched = m_watched;
  m_watch->ask(question, this, [this, turn = ++m_turn](const AddressWatch::Answer& answer) {
    if (turn == m_turn) take(answer);
  });
}

void AddressPage::take(const AddressWatch::Answer& answer)
{
  m_asking = false;
  using What = AddressWatch::Answer::What;
  if (answer.what == What::Again)
  {
    // Nobody looks at the error: the page comes when somebody does.
    m_ready = m_failed && !m_watched;
    if (!m_ready) load();
    return;
  }
  if (!m_failed) return;
  if (answer.reason == QLatin1String("unproven")) { say({}); return; }
  say(answer.reason == QLatin1String("offline") ? offline() : answer.reason == QLatin1String("proxy") ? proxy() : away());
  again();
}

void AddressPage::load()
{
  // The web engine takes a moment until it has forgotten the old address.
  QTimer::singleShot(50, this, [this, turn = m_turn] {
    if (turn != m_turn) return;
    // Not the viewer's any more, whatever becomes of it. While the page is still awaited the web engine does not
    // tell of a new start either.
    m_own = true;
    m_question.cause = AddressWatch::Cause::Failure;
    emit loadAgain(m_page);
  });
}

void AddressPage::again()
{
  if (m_watched) m_repeat.start(qMax(m_watch->waitMs(m_question.base), 100));
}

void AddressPage::setWatched(bool watched)
{
  if (m_watched == watched) return;
  m_watched = watched;
  if (!watched) m_repeat.stop();
  else if (std::exchange(m_ready, false)) load();
  else if (m_failed && !m_asking) again();
  emit watchedChanged();
}
