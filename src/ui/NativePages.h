#ifndef NATIVEPAGES_H
#define NATIVEPAGES_H

// The bridge between the server's web page and the native pages (Qt Quick) that lie over it.
// The page stays the owner of sign-in, routing, playback and data; it publishes finished data and
// answers calls. See docs/superpowers/specs/2026-12-23-native-pages-design.md, section 4.
//
// PAGE  window.api.nativePages (native/nativePages.js is its only user)
//   attach({protocol: 1, kind, version, origin, methods: [...]}) -> {accepted, epoch, protocol, reason?}
//     reason: off | stage | address | protocol | kind
//   publish(epoch, topic, json)     answer(epoch, id, ok, json)
//   signals requested(epoch, id, method, json), cancelled(epoch, id), covering(epoch, on, page)
//   Every attach starts a new epoch; whatever carries an older one is dropped. `connected` becomes
//   true with the first publish of an epoch, so nothing is requested before attach has answered.
//   A failed call answers {code, message}; codes: gone timeout cancelled unavailable invalid
//   signed-out busy too-large failed.
//
// QML   context property nativePages (NativePagesHost)
//   enabled      the setting main.nativePages, and nothing has failed
//   connected, epoch, session, view, playback, prefs, bar, overlay    what the page said last
//   covering     a native page is drawn; page is its name
//   active       ... and has the input (false while a window of the web page is open above it)
//   call(method, args, function(ok, result) {}) -> id     cancel(id): the callback is not called any more
//   setCovering(on, page)    said by the stage: there is a page to show (or not any more)
//   fail(reason)             said by the stage: it cannot work here; the web pages come back
//   signal message(topic, data)     every other topic
//   signal reset()                  another page, server or account: drop every model. It takes covering back.
//   webview.qml alone writes blocked and active.
//
// STAGE  root of qrc:/native/NativeStage.qml, as large as the web view (webview.qml, objectName nativePages).
//   Everything here is optional:
//   property real zoom              web.zoomFactor; the stage scales itself with it
//   property bool ready             false holds the startup cover although the stage covers already
//   function handleBack(): bool     Esc, Backspace, Alt+Left, mouse Back ...: true = something was closed
//   function hostAction(action): bool     HostActions below, from a remote or gamepad; also "search" for "/"
//   function testState(): object    shown to tests as state().stage
//
// TESTS  tests/native_pages_browser.cjs starts the client with the native pages on (every other client test has
//   them off) and wraps window.api.nativePagesTest: state, find, click, key, wheel, grab ... (NativePagesTest.h). That
//   object, and TIGEREST_NATIVE_STAGE=<file> for another stage, exist only in the profiles "MessagesFixture…" or
//   with TIGEREST_NATIVE_TEST=1.

#include <QObject>
#ifndef TIGEREST_MOBILE
#include <QCursor>
#endif
#include <QHash>
#include <QJSValue>
#include <QPointer>
#include <QSet>
#include <QStringList>
#include <QUrl>
#include <QVariantMap>
#include <functional>
#include <vector>

#ifndef TIGEREST_MOBILE
#include "core/ComponentManager.h"
#include "utils/Utils.h"
#endif

class NativePages;
class QQuickItem;
class QTimer;

///////////////////////////////////////////////////////////////////////////////////////////////////
// What QML sees. Handed to QML as nativePages, never to the web channel, which would send every
// changed property back to the page.
class NativePagesHost : public QObject
{
  Q_OBJECT
  Q_MOC_INCLUDE(<QQuickItem>)
  Q_PROPERTY(bool enabled READ enabled NOTIFY enabledChanged)
  Q_PROPERTY(bool connected READ connected NOTIFY connectedChanged)
  Q_PROPERTY(int epoch READ epoch NOTIFY connectedChanged)
  Q_PROPERTY(QVariantMap session READ session NOTIFY sessionChanged)
  Q_PROPERTY(QVariantMap view READ view NOTIFY viewChanged)
  Q_PROPERTY(QVariantMap playback READ playback NOTIFY playbackChanged)
  Q_PROPERTY(QVariantMap prefs READ prefs NOTIFY prefsChanged)
  Q_PROPERTY(QVariantMap bar READ bar NOTIFY barChanged)
  Q_PROPERTY(QVariantMap overlay READ overlay NOTIFY overlayChanged)
  Q_PROPERTY(bool covering READ covering NOTIFY coveringChanged)
  Q_PROPERTY(QString page READ page NOTIFY coveringChanged)
  Q_PROPERTY(QStringList hostActions READ hostActions CONSTANT)
  Q_PROPERTY(QUrl stage READ stage CONSTANT)
  // The first page may still turn out to be a native one: the startup cover waits for it.
  Q_PROPERTY(bool expected READ expected NOTIFY expectedChanged)
  Q_PROPERTY(bool blocked MEMBER m_blocked WRITE setBlocked NOTIFY blockedChanged)
  Q_PROPERTY(bool active MEMBER m_active WRITE setActive NOTIFY activeChanged)

public:
  explicit NativePagesHost(NativePages* pages);

  bool enabled() const { return m_enabled; }
  bool connected() const { return m_connected; }
  int epoch() const;
  QVariantMap session() const { return m_state.value(QStringLiteral("session")); }
  QVariantMap view() const { return m_state.value(QStringLiteral("view")); }
  QVariantMap playback() const { return m_state.value(QStringLiteral("playback")); }
  QVariantMap prefs() const { return m_state.value(QStringLiteral("prefs")); }
  QVariantMap bar() const { return m_state.value(QStringLiteral("bar")); }
  QVariantMap overlay() const { return m_state.value(QStringLiteral("overlay")); }
  bool covering() const { return m_covering; }
  QString page() const { return m_page; }
  bool expected() const { return m_expected; }
  bool active() const { return m_active; }
  QStringList hostActions() const;
  QUrl stage() const;
  void setBlocked(bool blocked);
  void setActive(bool active);

  Q_INVOKABLE QString call(const QString& method, const QVariantMap& args = {}, const QJSValue& done = {});
  Q_INVOKABLE void cancel(const QString& id);
  Q_INVOKABLE void setCovering(bool on, const QString& page = {});
  Q_INVOKABLE void fail(const QString& reason);

  // From webview.qml: a new document is on its way, or the old one stays after all.
  Q_INVOKABLE void pageLeaving();
  Q_INVOKABLE void pageStayed();
  // The web view lies above the page and only says something: the pointer still belongs to the page below. A disabled item
  // gets no clicks, but it goes on taking the hover, and its pointer shape is the one that is shown.
  Q_INVOKABLE void letPointerThrough(QQuickItem* view, bool on);

signals:
  void enabledChanged();
  void connectedChanged();
  void sessionChanged();
  void viewChanged();
  void playbackChanged();
  void prefsChanged();
  void barChanged();
  void overlayChanged();
  void coveringChanged();
  void expectedChanged();
  void blockedChanged();
  void activeChanged();
  void told(const QString& topic, const QString& json);  // every message, as it came
  void message(const QString& topic, const QVariant& data);  // the same, read; only while somebody listens
  void reset();

private:
  friend class NativePages;
  void setState(const QString& topic, const QVariantMap& value);
  void setEnabled(bool enabled);
  void setConnected(bool connected);
  void updateCovering();
  void updateExpected();

  NativePages* m_pages;
  QHash<QString, QVariantMap> m_state;
  QString m_page;
  bool m_enabled = false;
  bool m_connected = false;
  bool m_refused = false;
  bool m_leaving = false;
  bool m_wanted = false;
  bool m_covering = false;
  bool m_expected = false;
  bool m_blocked = false;
  bool m_active = false;
#ifndef TIGEREST_MOBILE
  std::vector<std::pair<QPointer<QObject>, QCursor>> m_through;
#endif
};

///////////////////////////////////////////////////////////////////////////////////////////////////
#ifdef TIGEREST_MOBILE
class NativePages : public QObject
#else
class NativePages : public ComponentBase
#endif
{
  Q_OBJECT
#ifndef TIGEREST_MOBILE
  DEFINE_SINGLETON(NativePages);
#endif

public:
  static constexpr int Protocol = 1;
  static constexpr int MaxPending = 64;
  static constexpr qsizetype MaxArguments = 64 * 1024;
  static constexpr qsizetype MaxText = 2 * 1024 * 1024;
  static constexpr qsizetype MaxWall = 16 * 1024 * 1024; // the kept topics: 12 000 films are 2.2 million characters

  // done(ok, result or {code, message})
  using Done = std::function<void(bool, const QVariant&)>;
  using RawConsumer = std::function<void(const QString& topic, const QByteArray& json)>;

  explicit NativePages(QObject* parent = nullptr);

#ifdef TIGEREST_MOBILE
  // The embedding view has left the document, even when the next URL is identical.
  void detach();
#else
  bool componentInitialize() override;
  const char* componentName() override { return "nativePages"; }
  bool componentExport() override { return true; }
#endif

  // The page's half. Everything else in this class is out of its reach.
  Q_INVOKABLE QVariantMap attach(const QVariantMap& info);
  Q_INVOKABLE void answer(int epoch, const QString& id, bool ok, const QString& json);
  Q_INVOKABLE void publish(int epoch, const QString& topic, const QString& json);

  NativePagesHost* host() const { return m_host; }
  int epoch() const { return m_epoch; }

  // timeout: milliseconds, 0 = none, -1 = the method's own.
  QString request(const QString& method, const QVariantMap& args, Done done, int timeout = -1);
  void cancel(const QString& id);

  // Takes the topics that begin with the prefix as JSON text instead of QML's message(). The last
  // wall.works and wall.view are kept, and a late consumer still gets them. One consumer per prefix:
  // a new one replaces it, an empty function or the end of `context` removes it.
  void setRawConsumer(const QString& topicPrefix, RawConsumer consumer, QObject* context = nullptr);

  // The address the client's view shows; set by WindowManager. Without one nothing can attach.
  void setPageAddress(std::function<QUrl()> address) { m_address = std::move(address); }
  void setSwitch(bool on);

  static bool topicAllowed(const QString& topic);
  static bool methodAllowed(const QString& method);
  static int timeoutFor(const QString& method);
  // Remote and gamepad actions that go to the native page while it has the input, and only then.
  // Every other action always goes to the web page (native/inputPlugin.js keeps the same list).
  static const QStringList& hostActions();

  // How often each topic and method was seen in this epoch, for tests.
  QVariantMap counts() const { return m_counts; }

signals:
  void requested(int epoch, const QString& id, const QString& method, const QString& json);
  void cancelled(int epoch, const QString& id);
  void covering(int epoch, bool on, const QString& page);

private:
  friend class NativePagesHost;
  struct Pending { Done done; QTimer* timer = nullptr; };
  struct Raw { QString prefix; RawConsumer consumer; QPointer<QObject> context; bool bound = false; QSet<QString> seen; };

  bool fromPage(int epoch) const;
  void finish(const QString& id, bool ok, const QVariant& result);
  void endAll(const QString& code);
  void clear(const QString& code);
  const Raw* rawFor(const QString& topic) const;
  void deliver(const QString& topicPrefix, const QString& topic, const QByteArray& json);
  void complain(const QString& what, const QString& name);

  NativePagesHost* m_host;
  std::function<QUrl()> m_address;
  QUrl m_origin;
  int m_epoch = 0;
  quint64 m_counter = 0;
  bool m_attached = false;
  bool m_switch = true;
  QString m_failure;
  QSet<QString> m_methods;
  QSet<QString> m_complained;
  QHash<QString, Pending> m_pending;
  std::vector<Raw> m_raw;
  QHash<QString, QByteArray> m_lastRaw;
  QVariantMap m_counts;
};

#endif // NATIVEPAGES_H
