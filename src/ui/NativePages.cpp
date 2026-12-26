#include "NativePages.h"
#ifndef TIGEREST_MOBILE
#include "NativePagesTest.h"
#include "settings/SettingsComponent.h"
#endif

#include <QCoreApplication>
#include <QDebug>
#include <QJSEngine>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMetaMethod>
#include <QQuickItem>
#include <QRegularExpression>
#include <QTimer>
#include <QtQml>
#include <algorithm>

namespace
{
const QStringList StateTopics{"session", "view", "playback", "prefs", "bar", "overlay"};
const QStringList OtherTopics{"item", "userData", "library", "tour"};
// Kept for a consumer that is made after the page has sent them.
const QStringList KeptTopics{"wall.works", "wall.view"};
// The pages the stage may draw; anything else is the web page's.
const QStringList NativeViews{"home", "favorites", "wall", "schedule", "item"};

// Milliseconds; 0 waits for the page, however long (its dialog is open).
const QHash<QString, int> MethodTimes{
  {"play", 5000}, {"queue", 15000}, {"trailer", 5000}, {"sources", 20000}, {"open", 30000}, {"back", 30000}, {"ui", 8000},
  {"menu", 15000}, {"menuRun", 0}, {"setPlayed", 15000}, {"setFavorite", 15000}, {"hideFromResume", 15000}, {"download", 15000}, {"anchors", 5000},
  {"getItem", 30000}, {"getSeasons", 30000}, {"getEpisodes", 30000}, {"nextUp", 30000}, {"section", 30000}};
constexpr int FamilyTime = 30000;

// home.*, wall.* and work.* belong to the pages' own models.
bool inFamily(const QString& name)
{
  static const QRegularExpression pattern(QStringLiteral("\\A(?:home|wall|work)\\.[a-zA-Z][a-zA-Z0-9]{0,39}\\z"));
  return pattern.match(name).hasMatch();
}

QVariantMap failure(const QString& code, const QString& message = {})
{
  return {{"code", code}, {"message", message}};
}

// The page's text may be any JSON value; QJsonDocument itself takes objects and arrays only.
bool parse(const QString& json, QVariant* value)
{
  QJsonParseError error;
  const auto document = QJsonDocument::fromJson("[" + json.toUtf8() + "]", &error);
  if (error.error != QJsonParseError::NoError || document.array().size() != 1)
    return false;
  *value = document.array().first().toVariant();
  return true;
}

QUrl originOf(const QUrl& address)
{
  const QString scheme = address.scheme();
  if (!address.isValid() || (scheme != "http" && scheme != "https") || address.host().isEmpty())
    return {};
  QUrl origin;
  origin.setScheme(scheme);
  origin.setHost(address.host());
  origin.setPort(address.port(scheme == "https" ? 443 : 80));
  return origin;
}
}

///////////////////////////////////////////////////////////////////////////////////////////////////
NativePagesHost::NativePagesHost(NativePages* pages) : QObject(pages), m_pages(pages)
{
  QQmlEngine::setObjectOwnership(this, QQmlEngine::CppOwnership);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
int NativePagesHost::epoch() const { return m_pages->epoch(); }
QStringList NativePagesHost::hostActions() const { return NativePages::hostActions(); }
QUrl NativePagesHost::stage() const
{
#ifdef TIGEREST_MOBILE
  return QUrl("qrc:/native/NativeStage.qml");
#else
  const QString other = NativePagesTest::wanted() ? qEnvironmentVariable("TIGEREST_NATIVE_STAGE") : QString();
  return other.isEmpty() ? QUrl("qrc:/native/NativeStage.qml") : QUrl::fromLocalFile(other);
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QString NativePagesHost::call(const QString& method, const QVariantMap& args, const QJSValue& done)
{
  NativePages::Done answer;
  if (done.isCallable())
  {
    answer = [engine = QPointer<QJSEngine>(qjsEngine(this)), done, method](bool ok, const QVariant& result) {
      if (!engine)
        return;
      const QJSValue thrown = done.call({QJSValue(ok), engine->toScriptValue(result)});
      if (thrown.isError())
        qWarning().noquote() << "Native pages: the answer of" << method << "failed in"
                             << thrown.property("fileName").toString() + ":" + thrown.property("lineNumber").toString() << thrown.toString();
    };
  }
  return m_pages->request(method, args, answer);
}

void NativePagesHost::cancel(const QString& id) { m_pages->cancel(id); }

///////////////////////////////////////////////////////////////////////////////////////////////////
void NativePagesHost::setCovering(bool on, const QString& page)
{
  const bool renamed = on && page != m_page;
  m_wanted = on;
  if (on)
    m_page = page;
  const bool before = m_covering;
  updateCovering();
  if (renamed && before && m_covering)
  {
    emit coveringChanged();
    emit m_pages->covering(m_pages->m_epoch, true, m_page);
  }
}

void NativePagesHost::updateCovering()
{
  const bool covering = m_wanted && m_connected && m_enabled && !m_blocked;
  if (covering == m_covering)
    return;
  m_covering = covering;
  emit coveringChanged();
  // A page that is on its way out keeps what it shows; the next one starts uncovered.
  if (m_connected || !m_enabled)
    emit m_pages->covering(m_pages->m_epoch, covering, covering ? m_page : QString());
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void NativePagesHost::updateExpected()
{
  bool expected = m_enabled && !m_refused;
  if (expected && m_connected)
  {
    // Until Emby has shown its first page it may only not have signed in yet.
    const QString name = view().value("name").toString();
    expected = name.isEmpty() || (session().value("signedIn").toBool() && NativeViews.contains(name));
  }
  if (expected == m_expected)
    return;
  m_expected = expected;
  emit expectedChanged();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void NativePagesHost::fail(const QString& reason)
{
  if (!m_pages->m_failure.isEmpty())
    return;
  m_pages->m_failure = reason.isEmpty() ? QStringLiteral("unknown") : reason;
  qWarning().noquote() << "Native pages are off, the web pages are used:" << m_pages->m_failure.left(300);
  setEnabled(false);
}

void NativePagesHost::letPointerThrough(QQuickItem* view, bool on)
{
#ifdef TIGEREST_MOBILE
  Q_UNUSED(view)
  Q_UNUSED(on)
#else
  for (const auto& [object, cursor] : m_through)
    if (auto* item = qobject_cast<QQuickItem*>(object.data()))
    {
      item->setAcceptHoverEvents(true);
      item->setCursor(cursor);
    }
  m_through.clear();
  if (!on || !view)
    return;
  // The web engine's own item is somewhere inside the view.
  const auto look = [this](const auto& self, QQuickItem* item) -> void {
    if (item->acceptHoverEvents())
    {
      m_through.emplace_back(item, item->cursor());
      item->setAcceptHoverEvents(false);
      item->unsetCursor();
    }
    for (QQuickItem* child : item->childItems())
      self(self, child);
  };
  look(look, view);
#endif
}

void NativePagesHost::pageLeaving()
{
  m_leaving = true;
  m_refused = false;
  setConnected(false);
  m_pages->endAll("gone");
  updateExpected();
}

void NativePagesHost::pageStayed()
{
  m_leaving = false;
  if (m_pages->m_attached && !m_pages->m_counts.isEmpty())
    setConnected(true);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void NativePagesHost::setState(const QString& topic, const QVariantMap& value)
{
  if (m_state.value(topic) == value)
    return;
  m_state.insert(topic, value);
  if (topic == "session") emit sessionChanged();
  else if (topic == "view") emit viewChanged();
  else if (topic == "playback") emit playbackChanged();
  else if (topic == "prefs") emit prefsChanged();
  else if (topic == "bar") emit barChanged();
  else if (topic == "overlay") emit overlayChanged();
  updateExpected();
}

void NativePagesHost::setEnabled(bool enabled)
{
  if (enabled == m_enabled)
    return;
  m_enabled = enabled;
  updateCovering();
  emit enabledChanged();
  updateExpected();
}

void NativePagesHost::setConnected(bool connected)
{
  connected = connected && !m_leaving;
  if (connected == m_connected)
    return;
  m_connected = connected;
  emit connectedChanged();
  updateCovering();
  updateExpected();
}

void NativePagesHost::setBlocked(bool blocked)
{
  if (blocked == m_blocked)
    return;
  m_blocked = blocked;
  emit blockedChanged();
  updateCovering();
}

void NativePagesHost::setActive(bool active)
{
  if (active == m_active)
    return;
  m_active = active;
  emit activeChanged();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
#ifdef TIGEREST_MOBILE
void NativePages::detach()
{
  m_attached = false;
  m_host->pageLeaving();
  clear("gone");
}

NativePages::NativePages(QObject* parent) : QObject(parent), m_host(new NativePagesHost(this))
#else
NativePages::NativePages(QObject* parent) : ComponentBase(parent), m_host(new NativePagesHost(this))
#endif
{
  setSwitch(true);
}

#ifndef TIGEREST_MOBILE
bool NativePages::componentInitialize()
{
  auto* settings = &SettingsComponent::Get();
  setSwitch(settings->value(SETTINGS_SECTION_MAIN, "nativePages").toBool());
  connect(settings, &SettingsComponent::sectionValueUpdate, this, [this](const QString& section, const QVariantMap& values) {
    if (section == SETTINGS_SECTION_MAIN && values.contains("nativePages"))
      setSwitch(values.value("nativePages").toBool());
  });
  // The callbacks hold values of the QML engine, which goes first.
  connect(qApp, &QCoreApplication::aboutToQuit, this, [this] { m_pending.clear(); m_raw.clear(); });
  return true;
}

#endif

void NativePages::setSwitch(bool on)
{
  m_switch = on;
  m_host->setEnabled(on && m_failure.isEmpty());
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool NativePages::topicAllowed(const QString& topic) { return StateTopics.contains(topic) || OtherTopics.contains(topic) || inFamily(topic); }
bool NativePages::methodAllowed(const QString& method) { return MethodTimes.contains(method) || inFamily(method); }
int NativePages::timeoutFor(const QString& method) { return MethodTimes.value(method, FamilyTime); }

const QStringList& NativePages::hostActions()
{
  static const QStringList actions{"left", "right", "up", "down", "enter", "back", "home", "search"};
  return actions;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void NativePages::complain(const QString& what, const QString& name)
{
  const QString line = what + " " + name.left(60);
  if (m_complained.size() >= 64 || m_complained.contains(line))
    return;
  m_complained.insert(line);
  qWarning().noquote() << "Native pages:" << line;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariantMap NativePages::attach(const QVariantMap& info)
{
  const auto refuse = [this](const char* reason) {
    qInfo("Native pages: this web page keeps its own pages (%s)", reason);
    m_host->m_refused = true;
    m_host->updateExpected();
    return QVariantMap{{"accepted", false}, {"epoch", 0}, {"protocol", Protocol}, {"reason", reason}};
  };
  // Who the page is comes from the view, never from what it says.
  const QUrl origin = m_address ? originOf(m_address()) : QUrl();
  if (origin.isEmpty() || origin != originOf(QUrl(info.value("origin").toString())))
    return refuse("address");
  // From here on the page that was attached is another one, or the same one starting over.
  m_attached = false;
  m_host->m_leaving = false;
  m_host->setConnected(false);
  clear("gone");
  if (!m_switch)
    return refuse("off");
  if (!m_failure.isEmpty())
    return refuse("stage");
  if (info.value("protocol").toInt() != Protocol)
    return refuse("protocol");
  if (const QString kind = info.value("kind").toString(); kind != "emby" && kind != "jellyfin")
    return refuse("kind");

  m_methods.clear();
  for (const QVariant& name : info.value("methods").toList())
    if (m_methods.size() < 256 && methodAllowed(name.toString()))
      m_methods.insert(name.toString());
  m_origin = origin;
  m_attached = true;
  ++m_epoch;
  m_counter = 0;
  m_host->m_refused = false;
  m_host->updateExpected();
  qInfo("Native pages: web page attached, epoch %d, %d methods", m_epoch, int(m_methods.size()));
  return {{"accepted", true}, {"epoch", m_epoch}, {"protocol", Protocol}};
}

bool NativePages::fromPage(int epoch) const
{
  return m_attached && epoch == m_epoch && m_address && originOf(m_address()) == m_origin;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
void NativePages::publish(int epoch, const QString& topic, const QString& json)
{
  if (!fromPage(epoch))
    return;
  if (!topicAllowed(topic))
    return complain("unknown topic", topic);
  if (json.size() > (KeptTopics.contains(topic) ? MaxWall : MaxText))
    return complain("dropped, too large:", topic);
  m_counts[topic] = m_counts.value(topic).toInt() + 1;

  if (StateTopics.contains(topic))
  {
    QVariant value;
    if (!parse(json, &value) || (value.isValid() && value.typeId() != QMetaType::QVariantMap))
      return complain("not an object:", topic);
    const QVariantMap next = value.toMap();
    if (topic == "session")
    {
      const QVariantMap before = m_host->session();
      const bool left = before.value("signedIn").toBool() &&
        (!next.value("signedIn").toBool() || before.value("key") != next.value("key"));
      if (left)
        clear("signed-out");
    }
    m_host->setState(topic, next);
    m_host->setConnected(true);
    return;
  }

  m_host->setConnected(true);
  const Raw* raw = rawFor(topic);
  if (raw || KeptTopics.contains(topic))
  {
    const QByteArray text = json.toUtf8();
    if (KeptTopics.contains(topic))
      m_lastRaw.insert(topic, text);
    if (raw)
      return deliver(raw->prefix, topic, text);
  }
  // The engine of the pages reads the text itself. By way of C++ values the episodes of a long season
  // held up the interface for 10 ms more.
  emit m_host->told(topic, json);
  static const QMetaMethod read = QMetaMethod::fromSignal(&NativePagesHost::message);
  if (!m_host->isSignalConnected(read))
    return;
  QVariant value;
  if (!parse(json, &value))
    return complain("not JSON:", topic);
  emit m_host->message(topic, value);
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QString NativePages::request(const QString& method, const QVariantMap& args, Done done, int timeout)
{
  const QString id = QStringLiteral("n%1-%2").arg(m_epoch).arg(++m_counter);
  const auto refuse = [&](const char* code) {
    // Never before the caller has its id.
    if (done)
      QMetaObject::invokeMethod(this, [done, code = QString(code), method] { done(false, failure(code, method)); }, Qt::QueuedConnection);
    return id;
  };
  if (!methodAllowed(method))
  {
    complain("unknown method", method);
    return refuse("invalid");
  }
  if (!m_host->connected())
    return refuse("gone");
  if (!m_methods.contains(method))
    return refuse("unavailable");
  const QByteArray json = QJsonDocument(QJsonObject::fromVariantMap(args)).toJson(QJsonDocument::Compact);
  if (json.size() > MaxArguments)
    return refuse("too-large");
  if (m_pending.size() >= MaxPending)
    return refuse("busy");

  m_counts[method] = m_counts.value(method).toInt() + 1;
  Pending entry{std::move(done), nullptr};
  if (timeout < 0)
    timeout = timeoutFor(method);
  if (timeout > 0)
  {
    entry.timer = new QTimer(this);
    entry.timer->setSingleShot(true);
    connect(entry.timer, &QTimer::timeout, this, [this, id, method] {
      qWarning().noquote() << "Native pages: no answer to" << method;
      emit cancelled(m_epoch, id);
      finish(id, false, failure("timeout", method));
    });
    entry.timer->start(timeout);
  }
  m_pending.insert(id, entry);
  emit requested(m_epoch, id, method, QString::fromUtf8(json));
  return id;
}

void NativePages::cancel(const QString& id)
{
  const auto entry = m_pending.constFind(id);
  if (entry == m_pending.constEnd())
    return;
  delete entry->timer;
  m_pending.erase(entry);
  emit cancelled(m_epoch, id);
}

void NativePages::answer(int epoch, const QString& id, bool ok, const QString& json)
{
  if (!fromPage(epoch) || !m_pending.contains(id))
    return;
  if (json.size() > MaxText)
    return finish(id, false, failure("too-large"));
  QVariant value;
  if (!parse(json, &value))
    return finish(id, false, failure("failed", "not JSON"));
  if (!ok)
  {
    const QVariantMap error = value.toMap();
    value = failure(error.value("code", "failed").toString().left(40), error.value("message").toString().left(500));
  }
  finish(id, ok, value);
}

void NativePages::finish(const QString& id, bool ok, const QVariant& result)
{
  const Pending entry = m_pending.take(id);
  if (entry.timer)
    entry.timer->deleteLater();
  if (entry.done)
    entry.done(ok, result);
}

void NativePages::endAll(const QString& code)
{
  const QStringList ids = m_pending.keys();
  for (const QString& id : ids)
  {
    if (!m_pending.contains(id))
      continue;
    if (code != "gone")
      emit cancelled(m_epoch, id);
    finish(id, false, failure(code));
  }
}

// Another page, server or account.
void NativePages::clear(const QString& code)
{
  endAll(code);
  m_lastRaw.clear();
  m_counts.clear();
  m_host->m_wanted = false;
  m_host->updateCovering();
  // The page first: with only the account gone, the stage would cover the web page once more for it.
  // The colour and the motion setting outlive the account.
  m_host->setState("view", {});
  for (const QString& topic : StateTopics)
    if (topic != "prefs")
      m_host->setState(topic, {});
  emit m_host->reset();
}

///////////////////////////////////////////////////////////////////////////////////////////////////
const NativePages::Raw* NativePages::rawFor(const QString& topic) const
{
  for (const Raw& raw : m_raw)
    if (topic.startsWith(raw.prefix) && (!raw.bound || raw.context))
      return &raw;
  return nullptr;
}

void NativePages::deliver(const QString& topicPrefix, const QString& topic, const QByteArray& json)
{
  for (Raw& raw : m_raw)
  {
    if (raw.prefix != topicPrefix)
      continue;
    raw.seen.insert(topic);
    const RawConsumer consumer = raw.consumer;  // it may take itself out while it runs
    return consumer(topic, json);
  }
}

void NativePages::setRawConsumer(const QString& topicPrefix, RawConsumer consumer, QObject* context)
{
  m_raw.erase(std::remove_if(m_raw.begin(), m_raw.end(), [&](const Raw& raw) {
    return raw.prefix == topicPrefix || (raw.bound && !raw.context);
  }), m_raw.end());
  if (!consumer)
    return;
  m_raw.push_back({topicPrefix, std::move(consumer), context, context != nullptr, {}});
  // Later, so that the consumer may still be under construction.
  QMetaObject::invokeMethod(this, [this, topicPrefix] {
    for (const QString& topic : KeptTopics)
    {
      const Raw* raw = m_lastRaw.contains(topic) ? rawFor(topic) : nullptr;
      if (raw && raw->prefix == topicPrefix && !raw->seen.contains(topic))
        deliver(topicPrefix, topic, m_lastRaw.value(topic));
    }
  }, Qt::QueuedConnection);
}
