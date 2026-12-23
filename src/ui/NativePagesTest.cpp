#include "NativePagesTest.h"

#include <QDir>
#include <QImage>
#include <QElapsedTimer>
#include <QGuiApplication>
#include <QJSValue>
#include <QKeySequence>
#include <QPointingDevice>
#include <QQmlContext>
#include <QQmlExpression>
#include <QQuickItem>
#include <QQuickWindow>
#include <QtQml>
#include <cmath>
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
#include <qpa/qwindowsysteminterface.h>
#endif

#include "NativePages.h"
#include "core/Globals.h"
#include "core/ProfileManager.h"
#include "input/InputComponent.h"
#ifdef Q_OS_WIN
#include <windows.h>
#endif

// Qt's own entries for test input (QtTest uses them): the events take the way of real ones.
#if QT_VERSION >= QT_VERSION_CHECK(6, 8, 0)
#define NATIVE_TEST_INPUT 1
QT_BEGIN_NAMESPACE
Q_GUI_EXPORT void qt_handleMouseEvent(QWindow*, const QPointF& local, const QPointF& global, Qt::MouseButtons, Qt::MouseButton, QEvent::Type, Qt::KeyboardModifiers, int timestamp);
Q_GUI_EXPORT void qt_handleWheelEvent(QWindow*, const QPointF& local, const QPointF& global, QPoint pixels, QPoint angle, Qt::KeyboardModifiers, Qt::ScrollPhase);
Q_GUI_EXPORT void qt_handleKeyEvent(QWindow*, QEvent::Type, int key, Qt::KeyboardModifiers, const QString& text, bool repeat, ushort count);
Q_GUI_EXPORT bool qt_sendShortcutOverrideEvent(QObject*, ulong timestamp, int key, Qt::KeyboardModifiers, const QString& text, bool repeat, ushort count);
QT_END_NAMESPACE
#endif

namespace
{
bool layered(const QQuickWindow* window)
{
#ifdef Q_OS_WIN
  return GetWindowLongPtrW(reinterpret_cast<HWND>(window->winId()), GWL_EXSTYLE) & WS_EX_LAYERED;
#else
  Q_UNUSED(window)
  return false;
#endif
}

template <typename F> void eachItem(QQuickItem* root, const F& visit)
{
  visit(root);
  for (QQuickItem* child : root->childItems())
    eachItem(child, visit);
}

Qt::MouseButton buttonNamed(const QString& name)
{
  static const QHash<QString, Qt::MouseButton> names{{"right", Qt::RightButton}, {"middle", Qt::MiddleButton}, {"back", Qt::BackButton}, {"forward", Qt::ForwardButton}};
  return names.value(name, Qt::LeftButton);
}

Qt::KeyboardModifiers modifiersNamed(const QString& names)
{
  Qt::KeyboardModifiers all;
  if (names.contains("ctrl")) all |= Qt::ControlModifier;
  if (names.contains("shift")) all |= Qt::ShiftModifier;
  if (names.contains("alt")) all |= Qt::AltModifier;
  if (names.contains("meta")) all |= Qt::MetaModifier;
  return all;
}

QVariant plain(QVariant value)
{
  if (value.userType() == qMetaTypeId<QJSValue>())
    value = value.value<QJSValue>().toVariant();
  if (auto* object = value.value<QObject*>())
    return QString::fromLatin1(object->metaObject()->className()) + " " + object->objectName();
  return value;
}

Qt::MouseButtons heldButtons;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool NativePagesTest::wanted()
{
  return ProfileManager::activeProfile().name().startsWith("MessagesFixture") || qEnvironmentVariableIntValue("TIGEREST_NATIVE_TEST") == 1;
}

QQuickWindow* NativePagesTest::window() const
{
  return Globals::Engine()->rootObjects().isEmpty() ? nullptr : Globals::MainWindow();
}

QQuickItem* NativePagesTest::stage() const
{
  auto* loader = window() ? window()->findChild<QQuickItem*>("nativePages") : nullptr;
  return loader ? qobject_cast<QQuickItem*>(loader->property("item").value<QObject*>()) : nullptr;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariantMap NativePagesTest::state()
{
  auto* host = NativePages::Get().host();
  QVariantMap all{{"enabled", host->enabled()}, {"connected", host->connected()}, {"epoch", host->epoch()}, {"covering", host->covering()},
                  {"page", host->page()}, {"active", host->active()}, {"blocked", host->property("blocked")}, {"expected", host->expected()},
                  {"view", host->view()}, {"overlay", host->overlay()}, {"counts", NativePages::Get().counts()}, {"stage", QVariant()}};
  auto* win = window();
  if (!win)
    return all;
  if (auto* web = win->findChild<QQuickItem*>("web"))
    all["web"] = QVariantMap{{"z", web->z()}, {"enabled", web->isEnabled()}, {"visible", web->isVisible()}, {"zoom", web->property("zoomFactor")}, {"focus", web->hasActiveFocus()}};
  if (auto* focus = win->activeFocusItem())
    all["focus"] = QVariantMap{{"type", QString::fromLatin1(focus->metaObject()->className())}, {"name", focus->objectName()}};
  all["startupCover"] = win->property("startupCoverVisible");
  all["error"] = win->property("loadErrorVisible");
  all["window"] = QVariantMap{{"width", win->width()}, {"height", win->height()}, {"dpr", win->effectiveDevicePixelRatio()}, {"chrome", win->property("chromeHeight")},
                              {"pointer", win->cursor().shape() != Qt::BlankCursor}, {"cursor", int(win->cursor().shape())},
                              {"alpha", win->requestedFormat().alphaBufferSize() > 0}, {"layered", layered(win)}};
  auto* root = stage();
  if (root && root->metaObject()->indexOfMethod("testState()") >= 0)
  {
    QVariant told;
    QMetaObject::invokeMethod(root, "testState", Q_RETURN_ARG(QVariant, told));
    all["stage"] = plain(told);
  }
  return all;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QVariantList NativePagesTest::find(const QString& name)
{
  QVariantList found;
  if (!window())
    return found;
  eachItem(window()->contentItem(), [&](QQuickItem* item) {
    if (item->objectName() != name || !item->isVisible())
      return;
    const QRectF box = item->mapRectToScene(item->boundingRect());
    QVariantMap entry{{"x", box.x()}, {"y", box.y()}, {"width", box.width()}, {"height", box.height()}, {"visible", true},
                      {"enabled", item->isEnabled()}, {"opacity", item->opacity()}};
    if (item->metaObject()->indexOfProperty("text") >= 0)
      entry["text"] = item->property("text");
    found.append(entry);
  });
  return found;
}

QVariantMap NativePagesTest::evaluate(const QString& expression, const QString& name)
{
  QQuickItem* scope = name.isEmpty() ? stage() : nullptr;
  if (!name.isEmpty() && window())
    // Kept pages have items of the same name: the one in sight is meant.
    eachItem(window()->contentItem(), [&](QQuickItem* item) { if ((!scope || (!scope->isVisible() && item->isVisible())) && item->objectName() == name) scope = item; });
  if (!scope || !qmlContext(scope))
    return {{"error", "no such item"}};
  QQmlExpression code(qmlContext(scope), scope, expression);
  const QVariant value = code.evaluate();
  if (code.hasError())
    return {{"error", code.error().toString()}};
  return {{"value", plain(value)}};
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool NativePagesTest::mouse(int type, double x, double y, const QString& button, const QString& modifiers)
{
#ifdef NATIVE_TEST_INPUT
  if (!window())
    return false;
  static QElapsedTimer clock;
  if (!clock.isValid())
    clock.start();
  const bool moves = type == QEvent::MouseMove;
  const Qt::MouseButton which = moves ? Qt::NoButton : buttonNamed(button);
  if (type == QEvent::MouseButtonPress)
    heldButtons |= which;
  else if (!moves)
    heldButtons &= ~Qt::MouseButtons(which);
  const QPointF at(x, y);
  qt_handleMouseEvent(window(), at, window()->mapToGlobal(at), heldButtons, which, QEvent::Type(type), modifiersNamed(modifiers), int(clock.elapsed()) + 1000);
  return true;
#else
  Q_UNUSED(type); Q_UNUSED(x); Q_UNUSED(y); Q_UNUSED(button); Q_UNUSED(modifiers);
  return false;
#endif
}

bool NativePagesTest::move(double x, double y) { return mouse(QEvent::MouseMove, x, y, {}, {}); }
bool NativePagesTest::press(double x, double y, const QString& button, const QString& modifiers) { return mouse(QEvent::MouseButtonPress, x, y, button, modifiers); }
bool NativePagesTest::release(double x, double y, const QString& button, const QString& modifiers) { return mouse(QEvent::MouseButtonRelease, x, y, button, modifiers); }
bool NativePagesTest::click(double x, double y, const QString& button, const QString& modifiers)
{
  return move(x, y) && press(x, y, button, modifiers) && release(x, y, button, modifiers);
}

bool NativePagesTest::clickItem(const QString& name, const QString& button)
{
  const QVariantList found = find(name);
  if (found.isEmpty())
    return false;
  const QVariantMap box = found.first().toMap();
  return click(box["x"].toDouble() + box["width"].toDouble() / 2, box["y"].toDouble() + box["height"].toDouble() / 2, button);
}

bool NativePagesTest::wheel(double x, double y, double steps, const QString& modifiers)
{
#ifdef NATIVE_TEST_INPUT
  if (!window())
    return false;
  const QPointF at(x, y);
  qt_handleWheelEvent(window(), at, window()->mapToGlobal(at), QPoint(), QPoint(0, qRound(steps * 120)), modifiersNamed(modifiers), Qt::NoScrollPhase);
  return true;
#else
  Q_UNUSED(x); Q_UNUSED(y); Q_UNUSED(steps); Q_UNUSED(modifiers);
  return false;
#endif
}

bool NativePagesTest::pinch(double x, double y, const QVariant& by, const QString& piece)
{
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
  if (!window())
    return false;
  const QPointF at(x, y), global = window()->mapToGlobal(at);
  const auto send = [&](Qt::NativeGestureType type, qreal value) {
    QWindowSystemInterface::handleGestureEventWithRealValue(window(), 0, QPointingDevice::primaryPointingDevice(), type, value, at, global);
  };
  if (piece.isEmpty() || piece == QLatin1String("start"))
    send(Qt::BeginNativeGesture, 0);
  // As the fingers do it: in small parts.
  const bool whole = by.canConvert<double>();
  const QVariantList parts = whole ? QVariantList(10, std::pow(by.toDouble(), .1)) : by.toList();
  for (const QVariant& part : parts)
    send(Qt::ZoomNativeGesture, part.toDouble() - 1);
  if (piece.isEmpty() || piece == QLatin1String("rest"))
    send(Qt::EndNativeGesture, 0);
  QWindowSystemInterface::flushWindowSystemEvents();
  return true;
#else
  Q_UNUSED(x); Q_UNUSED(y); Q_UNUSED(by); Q_UNUSED(piece);
  return false;
#endif
}

///////////////////////////////////////////////////////////////////////////////////////////////////
bool NativePagesTest::stroke(int key, Qt::KeyboardModifiers modifiers, const QString& text)
{
#ifdef NATIVE_TEST_INPUT
  if (!window())
    return false;
#if defined(Q_OS_WIN) || defined(Q_OS_MACOS)
  // A window shortcut asks for the focus window. Only Qt is told; the desktop's focus stays where it is.
  if (QGuiApplication::focusWindow() != window())
    QWindowSystemInterface::handleFocusWindowChanged<QWindowSystemInterface::SynchronousDelivery>(window());
#endif
  if (!qt_sendShortcutOverrideEvent(window(), 0, key, modifiers, text, false, 1))
    qt_handleKeyEvent(window(), QEvent::KeyPress, key, modifiers, text, false, 1);
  qt_handleKeyEvent(window(), QEvent::KeyRelease, key, modifiers, text, false, 1);
  return true;
#else
  Q_UNUSED(key); Q_UNUSED(modifiers); Q_UNUSED(text);
  return false;
#endif
}

bool NativePagesTest::key(const QString& name, const QString& modifiers)
{
  const QKeySequence keys = QKeySequence::fromString(name, QKeySequence::PortableText);
  if (keys.isEmpty() || keys[0].key() == Qt::Key_unknown)
    return false;
  const auto held = modifiersNamed(modifiers);
  return stroke(keys[0].key(), held, name.size() == 1 && !(held & (Qt::ControlModifier | Qt::AltModifier | Qt::MetaModifier)) ? name : QString());
}

bool NativePagesTest::type(const QString& text)
{
  for (const QChar letter : text)
    if (!stroke(letter.toUpper().unicode(), Qt::NoModifier, QString(letter)))
      return false;
  return true;
}

bool NativePagesTest::host(const QStringList& actions)
{
  emit InputComponent::Get().hostInput(actions);
  return true;
}

///////////////////////////////////////////////////////////////////////////////////////////////////
QString NativePagesTest::grab(const QString& name)
{
  static const QRegularExpression simple(QStringLiteral("\\A[\\w.-]{1,80}\\z"));
  // Of a minimised window the picture takes the web page's output away from under the web engine, which ends the client.
  if (!window() || window()->visibility() == QWindow::Minimized || !simple.match(name).hasMatch())
    return {};
  const QDir folder(qEnvironmentVariable("TIGEREST_NATIVE_SHOTS", ProfileManager::activeProfile().dataDir("shots")));
  const QString path = folder.absoluteFilePath(name + ".png");
  return folder.mkpath(".") && window()->grabWindow().save(path) ? path : QString();
}

QStringList NativePagesTest::colours(const QVariantList& places)
{
  QStringList found;
  if (!window() || window()->visibility() == QWindow::Minimized)
    return found;
  const QImage picture = window()->grabWindow();
  const qreal ratio = picture.devicePixelRatio();
  for (const QVariant& place : places)
  {
    const QVariantList at = place.toList();
    const QPoint pixel(int(at.value(0).toDouble() * ratio), int(at.value(1).toDouble() * ratio));
    found << (picture.valid(pixel) ? picture.pixelColor(pixel).name() : QString());
  }
  return found;
}
