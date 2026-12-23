#ifndef NATIVEPAGESTEST_H
#define NATIVEPAGESTEST_H

// A test's hands and eyes in the native pages. DevTools sees the web page only, so its session reaches
// Qt Quick through this object of the web channel: window.api.nativePagesTest. It exists only in the
// profiles "MessagesFixture…" (tests/community_browser.cjs) or with TIGEREST_NATIVE_TEST=1.
//
//   state()                        {enabled, connected, epoch, covering, page, active, blocked, expected, view, overlay, counts,
//                                   web {z, enabled, visible, zoom, focus}, focus {type, name}, startupCover, error, window {width,
//                                   height, dpr, chrome, pointer: false while it is hidden}, stage: testState() of the stage, or null}
//   find(name)                     every visible item with this objectName: [{x, y, width, height, visible, enabled, opacity, text?}],
//                                  in window coordinates
//   evaluate(expression, name)     a QML expression in the scope of the stage, or of the first item with that name: {value} or {error}
//   move(x, y)  press(x, y, button, modifiers)  release(...)  click(x, y, button, modifiers)  wheel(x, y, steps, modifiers)
//   pinch(x, y, by, piece)         two fingers on a touchpad, as a Mac tells it (sent on Windows and macOS); by: a factor, in ten equal
//                                  parts, or the parts themselves; piece: "start" leaves out the end, "rest" the beginning,
//                                  "middle" both
//   clickItem(name, button)        in the middle of the item; false when there is none
//   key(name, modifiers)           "Escape", "Alt+Left"'s "Left" with "alt", "F5", "/"; a window shortcut takes it first, as for a real key
//   type(text)                     into whatever has the focus
//   host(actions)                  what a remote or gamepad sends
//   grab(name)                     the window's picture as <folder>/<name>.png; the full path, or "" (folder: TIGEREST_NATIVE_SHOTS,
//                                  else shots/ in the profile)
//   colours([[x, y], ...])         "#rrggbb" of these places of the window, all from one picture
//   button: "left" | "right" | "middle" | "back" | "forward"; modifiers: any of "ctrl shift alt meta"
//
// Nothing here moves the real pointer or takes the desktop's focus.

#include <QVariantMap>

#include "core/ComponentManager.h"
#include "utils/Utils.h"

class QQuickItem;
class QQuickWindow;

class NativePagesTest : public ComponentBase
{
  Q_OBJECT
  DEFINE_SINGLETON(NativePagesTest);

public:
  static bool wanted();
  bool componentInitialize() override { return true; }
  const char* componentName() override { return "nativePagesTest"; }
  bool componentExport() override { return true; }

  Q_INVOKABLE QVariantMap state();
  Q_INVOKABLE QVariantList find(const QString& name);
  Q_INVOKABLE QVariantMap evaluate(const QString& expression, const QString& name = {});
  Q_INVOKABLE bool move(double x, double y);
  Q_INVOKABLE bool press(double x, double y, const QString& button = {}, const QString& modifiers = {});
  Q_INVOKABLE bool release(double x, double y, const QString& button = {}, const QString& modifiers = {});
  Q_INVOKABLE bool click(double x, double y, const QString& button = {}, const QString& modifiers = {});
  Q_INVOKABLE bool clickItem(const QString& name, const QString& button = {});
  Q_INVOKABLE bool wheel(double x, double y, double steps, const QString& modifiers = {});
  Q_INVOKABLE bool pinch(double x, double y, const QVariant& by, const QString& piece = {});
  Q_INVOKABLE bool key(const QString& name, const QString& modifiers = {});
  Q_INVOKABLE bool type(const QString& text);
  Q_INVOKABLE bool host(const QStringList& actions);
  Q_INVOKABLE QString grab(const QString& name);
  Q_INVOKABLE QStringList colours(const QVariantList& places);

private:
  NativePagesTest() = default;
  QQuickWindow* window() const;
  QQuickItem* stage() const;
  bool mouse(int type, double x, double y, const QString& button, const QString& modifiers);
  bool stroke(int key, Qt::KeyboardModifiers modifiers, const QString& text);
};

#endif // NATIVEPAGESTEST_H
