#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>

#include <QtTest/QtTest>
#include <QKeyEvent>
#include <QQuickWindow>
#include <QTemporaryDir>
#include <QScopeGuard>
#include <MpvController>
#include "player/MpvVideoItem.h"
#include "settings/SettingsComponent.h"
#include "settings/SettingsSection.h"

class TestMacosPause : public QObject
{
  Q_OBJECT
private slots:
  void keyNames();
  void qtKeyNames();
  void nativeWindowPause_data();
  void nativeWindowPause();
};

namespace
{
// Whether the layout macOS keeps for shortcuts is ABC or U.S.: the checks
// that name a key's character expect the ones printed on those keyboards.
bool asciiLayoutIsUs()
{
  TISInputSourceRef source = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
  if (!source)
    return false;
  NSString* identifier = (__bridge NSString*)TISGetInputSourceProperty(source, kTISPropertyInputSourceID);
  const bool us = [identifier isEqualToString:@"com.apple.keylayout.ABC"] ||
                  [identifier isEqualToString:@"com.apple.keylayout.US"];
  CFRelease(source);
  return us;
}

QString keyNameOf(const char* code, bool shift)
{
  return MpvVideoItem::macKeyNames().value(code).toStringList().value(shift ? 1 : 0);
}
}

// The names the shortcut editor gets for the character keys: one printable
// character each, the same the key bridge sends for that key. An input source
// that types no ASCII on a key (Pinyin's full-width comma, its …… on Shift+6)
// leaves the key the ASCII-capable layout's character.
void TestMacosPause::keyNames()
{
  const QVariantMap names = MpvVideoItem::macKeyNames();
  QCOMPARE(names.size(), 47);
  for (auto entry = names.cbegin(); entry != names.cend(); ++entry) {
    const QStringList pair = entry.value().toStringList();
    QCOMPARE(pair.size(), 2);
    for (const QString& name : pair) {
      const auto characters = name.toUcs4();
      QVERIFY2(name.isEmpty() || (characters.size() == 1 && QChar::isPrint(characters.front())),
               qPrintable(entry.key() + ": " + name));
      // Latin letters and symbols only: nothing full-width, no CJK, no Bopomofo.
      QVERIFY2(name.isEmpty() || characters.front() < 0x250, qPrintable(entry.key() + ": " + name));
    }
  }
  for (const char* code : {"KeyA", "KeyZ", "Digit1", "Comma", "Slash"})
    QVERIFY2(!keyNameOf(code, false).isEmpty(), code);
  if (!asciiLayoutIsUs())
    QSKIP("The ASCII-capable keyboard layout is not ABC or U.S.");
  const QList<QPair<const char*, QStringList>> expected = {
      {"KeyQ", {"q", "Q"}}, {"Digit1", {"1", "!"}}, {"Digit6", {"6", "^"}}, {"Minus", {"-", "_"}},
      {"Comma", {",", "<"}}, {"Period", {".", ">"}}, {"Slash", {"/", "?"}}, {"Backquote", {"`", "~"}},
      {"Quote", {"'", "\""}}, {"Backslash", {"\\", "|"}}};
  for (const auto& entry : expected)
    QCOMPARE(names.value(entry.first).toStringList(), entry.second);
}

// The libmpv render mode: the keys reach the Qt item, and get the same names.
// Qt's text is Option's character and its Control is the Command key.
void TestMacosPause::qtKeyNames()
{
  // A key press as Cocoa delivers it through Qt: key, modifiers, the Mac's
  // key code, its modifier flags, the text.
  const auto name = [](int key, Qt::KeyboardModifiers modifiers, quint32 keyCode, const QString& text) {
    QKeyEvent event(QEvent::KeyPress, key, modifiers, 0, keyCode, 0x100, text);
    return MpvVideoItem::keyName(&event);
  };
  QCOMPARE(name(Qt::Key_1, Qt::AltModifier, kVK_ANSI_1, QStringLiteral("\u00a1")), "Alt+" + keyNameOf("Digit1", false));
  QCOMPARE(name(Qt::Key_Comma, Qt::AltModifier, kVK_ANSI_Comma, QStringLiteral("\u2264")), "Alt+" + keyNameOf("Comma", false));
  QCOMPARE(name(Qt::Key_Less, Qt::ShiftModifier, kVK_ANSI_Comma, QStringLiteral("<")), keyNameOf("Comma", true));
  // A full-width comma from the Pinyin layout, whatever layout runs the test.
  QCOMPARE(name(0xff0c, Qt::NoModifier, kVK_ANSI_Comma, QStringLiteral("\uff0c")), keyNameOf("Comma", false));
  // The A key of a layout without Latin letters; its key code is 0.
  QCOMPARE(name(0x0444, Qt::NoModifier, kVK_ANSI_A, QStringLiteral("\u0444")), keyNameOf("KeyA", false));
  // The Control key is Qt's Meta, the Command key its Control.
  QCOMPARE(name(Qt::Key_K, Qt::MetaModifier, kVK_ANSI_K, QStringLiteral("\u000b")), QStringLiteral("Ctrl+k"));
  QCOMPARE(name(Qt::Key_K, Qt::ControlModifier, kVK_ANSI_K, QStringLiteral("k")), QStringLiteral("Meta+k"));
  QCOMPARE(name(Qt::Key_J, Qt::MetaModifier | Qt::ShiftModifier, kVK_ANSI_J, QString()), QStringLiteral("Ctrl+J"));
  // Keys with names of their own are not character keys.
  QCOMPARE(name(Qt::Key_Space, Qt::AltModifier, kVK_Space, QStringLiteral("\u00a0")), QStringLiteral("Alt+SPACE"));
  QCOMPARE(name(Qt::Key_5, Qt::KeypadModifier, kVK_ANSI_Keypad5, QStringLiteral("5")), QStringLiteral("KP5"));
  // The keypad's operators are the characters; the key bridge names them the same way.
  QCOMPARE(name(Qt::Key_Plus, Qt::KeypadModifier, kVK_ANSI_KeypadPlus, QStringLiteral("+")), QStringLiteral("+"));
  QCOMPARE(name(Qt::Key_Slash, Qt::KeypadModifier | Qt::MetaModifier, kVK_ANSI_KeypadDivide, QStringLiteral("/")),
           QStringLiteral("Ctrl+/"));
  QCOMPARE(name(Qt::Key_F2, Qt::NoModifier, kVK_F2, QString()), QStringLiteral("F2"));
  QCOMPARE(name(Qt::Key_Left, Qt::ShiftModifier, kVK_LeftArrow, QString()), QStringLiteral("Shift+LEFT"));
  // An event made in code carries no key code (0 is the A key's): its text names it.
  QKeyEvent period(QEvent::KeyPress, Qt::Key_Period, Qt::NoModifier, QStringLiteral("."));
  QCOMPARE(MpvVideoItem::keyName(&period), QStringLiteral("."));
  QKeyEvent slash(QEvent::KeyPress, Qt::Key_Slash, Qt::AltModifier, QStringLiteral("/"));
  QCOMPARE(MpvVideoItem::keyName(&slash), QStringLiteral("Alt+/"));
  if (asciiLayoutIsUs()) {
    QCOMPARE(name(Qt::Key_1, Qt::AltModifier, kVK_ANSI_1, QStringLiteral("\u00a1")), QStringLiteral("Alt+1"));
    QCOMPARE(name(0xff0c, Qt::NoModifier, kVK_ANSI_Comma, QStringLiteral("\uff0c")), QStringLiteral(","));
    QCOMPARE(name(0x0444, Qt::NoModifier, kVK_ANSI_A, QStringLiteral("\u0444")), QStringLiteral("a"));
  }
}

void TestMacosPause::nativeWindowPause_data()
{
  QTest::addColumn<bool>("uosc");
  QTest::addColumn<bool>("minimalConfig");
  QTest::addColumn<bool>("spaceOverride");
  QTest::newRow("native") << false << false << false;
  QTest::newRow("native-with-uosc") << true << false << false;
  QTest::newRow("system-without-default-bindings") << true << true << false;
  QTest::newRow("system-custom-space") << false << true << true;
}

void TestMacosPause::nativeWindowPause()
{
  QFETCH(bool, uosc);
  QFETCH(bool, minimalConfig);
  QFETCH(bool, spaceOverride);
  QTemporaryDir config;
  QVERIFY(config.isValid());
  QFile conf(config.filePath("mpv.conf"));
  QVERIFY(conf.open(QIODevice::WriteOnly));
  conf.write("vo=null\nao=null\nosc=no\nload-scripts=no\n");
  if (!minimalConfig)
    conf.write("input-default-bindings=yes\n");
  if (uosc)
    conf.write("script=\"" SOURCE_ROOT "/resources/mpv/plugins/uosc.lua\"\n");
  conf.close();
  if (uosc) {
    QVERIFY(QDir(config.path()).mkdir("script-opts"));
    QVERIFY(QFile::copy(QStringLiteral(SOURCE_ROOT "/resources/mpv/script-opts/uosc.conf"),
                       config.filePath("script-opts/uosc.conf")));
  }
  if (!minimalConfig) {
    QVERIFY(QFile::copy(QStringLiteral(SOURCE_ROOT "/resources/mpv/input.conf"),
                       config.filePath("input.conf")));
  }
  QFile customBindings(config.filePath("input.conf"));
  QVERIFY(customBindings.open(QIODevice::Append));
  customBindings.write("\nCtrl+k repeatable add volume 1\nCtrl+K set volume 39\n"
                       "Alt+1 set volume 47\nMeta+k set volume 58\n"
                       "! set volume 63\nF5 set volume 64\nKP1 set volume 65\n"
                       ", set volume 66\n< set volume 67\n^ set volume 68\n"
                       "+ set volume 69\n- set volume 70\n* set volume 71\n/ set volume 72\n"
                       "Ctrl+- set volume 73\n");
  if (spaceOverride)
    customBindings.write("SPACE set volume 29\n");
  customBindings.close();
  qputenv("TIGEREST_MPV_CONFIG_DIR", config.path().toUtf8());
  qunsetenv("TIGEREST_MPV_INCLUDE");
  qunsetenv("TIGEREST_MPV_SAFE_SCRIPTS");

  auto* section = new SettingsSection("mpv", PLATFORM_ANY, -1, &SettingsComponent::Get());
  section->registerSetting(new SettingsValue("renderBackend", "gpu-next"));
  SettingsComponent::Get().registerSection(section);
  MpvVideoItem item;
  const auto stopBeforeDestroy = qScopeGuard([&]() {
    item.commandAsync({"stop"});
    QTest::qWait(500);
  });
  QVERIFY(item.usingNativeGpuNext());
  item.setPropertyBlocking("vo", "gpu-next");
  item.setPropertyBlocking("gpu-api", "vulkan");
  item.setPropertyBlocking("gpu-context", "macvk");
  item.setPropertyBlocking("input-vo-keyboard", true);
  item.setPropertyBlocking("input-cursor", true);
  item.setPropertyBlocking("loop-file", "inf");
  item.setPropertyBlocking("fullscreen", false);
  QSignalSpy loaded(item.controller(), &MpvController::fileLoaded);
  item.commandAsync({"loadfile", QStringLiteral(SOURCE_ROOT "/resources/testmedia/high_1920x1080.h264")});
  QTRY_VERIFY_WITH_TIMEOUT(loaded.count() > 0, 15000);

  NSWindow* native = nil;
  // fileLoaded can arrive before Cocoa has made the native window visible.
  const auto findNativeWindow = [&]() {
    for (NSWindow* candidate in NSApp.windows) {
      if (candidate.visible && [NSStringFromClass(candidate.class) hasSuffix:@".Window"]) {
        native = candidate;
        return true;
      }
    }
    return false;
  };
  QTRY_VERIFY_WITH_TIMEOUT(findNativeWindow(), 5000);
  [native makeKeyAndOrderFront:nil];
  [NSApp activateIgnoringOtherApps:YES];
  auto key = [&](NSEventType type, bool repeat = false, NSEventModifierFlags modifiers = 0,
                 NSWindow* target = nil, unsigned short code = 49, NSString* text = @" ") {
    NSWindow* window = target ?: native;
    NSEvent* event = [NSEvent keyEventWithType:type location:NSZeroPoint modifierFlags:modifiers
        timestamp:NSProcessInfo.processInfo.systemUptime windowNumber:window.windowNumber
        context:nil characters:text charactersIgnoringModifiers:text isARepeat:repeat keyCode:code];
    [NSApp postEvent:event atStart:NO];
    QTest::qWait(100);
  };
  auto click = [&](NSEventType type, NSInteger count) {
    NSEvent* event = [NSEvent mouseEventWithType:type location:NSMakePoint(100, 100)
        modifierFlags:0 timestamp:NSProcessInfo.processInfo.systemUptime
        windowNumber:native.windowNumber context:nil eventNumber:0 clickCount:count pressure:1];
    [NSApp postEvent:event atStart:NO];
    QTest::qWait(30);
  };
  auto paused = [&]() { return item.getProperty("pause").toBool(); };
  QVERIFY(!paused());
  key(NSEventTypeKeyDown);
  if (spaceOverride) {
    key(NSEventTypeKeyUp);
    QCOMPARE(item.getProperty("volume").toInt(), 29);
    QVERIFY2(!paused(), "Explicit user SPACE bindings must override the host fallback");
    return;
  }
  QVERIFY2(paused(), "Space in the native macvk window must pause playback");
  key(NSEventTypeKeyDown, true);
  key(NSEventTypeKeyUp);
  QVERIFY2(paused(), "Key repeats and release must not toggle pause a second time");
  key(NSEventTypeKeyDown);
  key(NSEventTypeKeyUp);
  QVERIFY(!paused());

  click(NSEventTypeLeftMouseDown, 1);
  click(NSEventTypeLeftMouseUp, 1);
  click(NSEventTypeLeftMouseDown, 2);
  click(NSEventTypeLeftMouseUp, 2);
  QTest::qWait(350);
  QVERIFY2(paused(), "One native double-click must toggle pause exactly once");
  item.setPropertyBlocking("pause", false);
  if (minimalConfig)
    return; // No SPACE input.conf entry or libmpv default bindings in system mode.

  const auto press = [&](unsigned short code, NSString* text, NSEventModifierFlags modifiers = 0) {
    key(NSEventTypeKeyDown, false, modifiers, nil, code, text);
    key(NSEventTypeKeyUp, false, modifiers, nil, code, text);
  };
  if (uosc) {
    const QString menu = QStringLiteral(R"({"type":"keyboard-test","selected_index":2,
      "search_style":"disabled","items":[
        {"title":"Root action","value":["set","volume","19"]},
        {"title":"Submenu","search_style":"disabled","items":[
          {"title":"First","value":["set","volume","31"]},
          {"title":"Second","value":["set","volume","62"]}]}]})");
    const auto openMenu = [&]() {
      item.commandAsync({"script-message-to", "uosc", "open-menu", menu});
      QTest::qWait(150);
    };
    openMenu();
    QCOMPARE(item.getProperty("user-data/uosc/menu/type").toString(), QString("keyboard-test"));
    item.setPropertyBlocking("volume", 50);
    press(124, @"\uF703"); // Right: enter submenu
    press(125, @"\uF701"); // Down: select second item
    press(36, @"\r"); // Return: execute
    QTRY_COMPARE(item.getProperty("volume").toInt(), 62);

    openMenu();
    press(124, @"\uF703");
    press(123, @"\uF702"); // Left: back to parent
    press(126, @"\uF700");
    press(36, @"\r");
    QTRY_COMPARE(item.getProperty("volume").toInt(), 19);
    openMenu();
    press(124, @"\uF703");
    press(53, @"\x1b");
    QTRY_VERIFY(item.getProperty("user-data/uosc/menu/type").toString().isEmpty());
    QVERIFY2(!item.getProperty("path").toString().isEmpty(), "Escape in a menu must not stop playback");

    // Space and letters must reach menu search instead of playback shortcuts.
    item.commandAsync({"script-message-to", "uosc", "open-menu", QStringLiteral(R"({
      "type":"keyboard-search","search_style":"palette","items":[
      {"title":"Other","value":["set","volume","10"]},
      {"title":"A B","value":["set","volume","73"]}]})")});
    QTest::qWait(150);
    press(0, @"A", NSEventModifierFlagShift);
    press(49, @" ");
    press(11, @"b");
    QVERIFY2(!paused(), "Typing a space in menu search must not pause playback");
    press(36, @"\r");
    QTRY_COMPARE(item.getProperty("volume").toInt(), 73);
  }
  item.setPropertyBlocking("volume", 50);
  press(126, @"\uF700");
  QCOMPARE(item.getProperty("volume").toInt(), 55);
  press(125, @"\uF701");
  QCOMPARE(item.getProperty("volume").toInt(), 50);
  press(8, @"c");
  QVERIFY(qAbs(item.getProperty("speed").toDouble() - 1.1) < 0.001);
  press(6, @"Z", NSEventModifierFlagShift);
  QCOMPARE(item.getProperty("speed").toDouble(), 1.0);
  const bool deband = item.getProperty("deband").toBool();
  press(2, @"d", NSEventModifierFlagOption);
  QCOMPARE(item.getProperty("deband").toBool(), !deband);
  press(18, @"1", NSEventModifierFlagOption);
  QCOMPARE(item.getProperty("volume").toInt(), 47);
  press(40, @"k", NSEventModifierFlagControl);
  QCOMPARE(item.getProperty("volume").toInt(), 48);
  press(40, @"K", NSEventModifierFlagControl | NSEventModifierFlagShift);
  QCOMPARE(item.getProperty("volume").toInt(), 39);
  press(40, @"k", NSEventModifierFlagCommand);
  QCOMPARE(item.getProperty("volume").toInt(), 58);
  press(18, @"!", NSEventModifierFlagShift);
  QCOMPARE(item.getProperty("volume").toInt(), 63);
  press(96, @"\uF708"); // F5
  QCOMPARE(item.getProperty("volume").toInt(), 64);
  press(83, @"1", NSEventModifierFlagNumericPad);
  QCOMPARE(item.getProperty("volume").toInt(), 65);
  // The Pinyin layout types a full-width comma and 《 on the comma key; the
  // key is still the one bound as "," and "<".
  if (asciiLayoutIsUs()) {
    press(43, @"\uFF0C");
    QCOMPARE(item.getProperty("volume").toInt(), 66);
    press(43, @"\u300A", NSEventModifierFlagShift);
    QCOMPARE(item.getProperty("volume").toInt(), 67);
    // Shift+6 types two characters there (……).
    press(22, @"\u2026\u2026", NSEventModifierFlagShift);
    QCOMPARE(item.getProperty("volume").toInt(), 68);
  }
  // The keypad's + - * / are the keys bound as "+", "-", "*" and "/": the
  // names the shortcut editor records for them.
  press(kVK_ANSI_KeypadPlus, @"+", NSEventModifierFlagNumericPad);
  QCOMPARE(item.getProperty("volume").toInt(), 69);
  press(kVK_ANSI_KeypadMinus, @"-", NSEventModifierFlagNumericPad);
  QCOMPARE(item.getProperty("volume").toInt(), 70);
  press(kVK_ANSI_KeypadMultiply, @"*", NSEventModifierFlagNumericPad);
  QCOMPARE(item.getProperty("volume").toInt(), 71);
  press(kVK_ANSI_KeypadDivide, @"/", NSEventModifierFlagNumericPad);
  QCOMPARE(item.getProperty("volume").toInt(), 72);
  press(kVK_ANSI_KeypadMinus, @"-", NSEventModifierFlagNumericPad | NSEventModifierFlagControl);
  QCOMPARE(item.getProperty("volume").toInt(), 73);

  // Releasing a modifier before its key must release the ORIGINAL chord.
  item.setPropertyBlocking("input-ar-delay", 100);
  item.setPropertyBlocking("input-ar-rate", 20);
  key(NSEventTypeKeyDown, false, NSEventModifierFlagControl, nil, 40, @"k");
  QTest::qWait(250);
  QVERIFY(item.getProperty("volume").toInt() > 66);
  key(NSEventTypeKeyUp, false, 0, nil, 40, @"k");
  const int releasedVolume = item.getProperty("volume").toInt();
  QTest::qWait(250);
  QCOMPARE(item.getProperty("volume").toInt(), releasedVolume);

  key(NSEventTypeKeyDown, false, NSEventModifierFlagCommand);
  key(NSEventTypeKeyUp, false, NSEventModifierFlagCommand);
  QVERIFY2(!paused(), "Modified Space must retain its original behavior");
  QQuickWindow library;
  key(NSEventTypeKeyDown, false, 0, nil, 126, @"\uF700");
  [native resignKeyWindow];
  QTest::qWait(100);
  const int unfocusedVolume = item.getProperty("volume").toInt();
  QTest::qWait(250);
  QCOMPARE(item.getProperty("volume").toInt(), unfocusedVolume);
  library.show();
  NSWindow* qtWindow = [reinterpret_cast<NSView*>(library.winId()) window];
  key(NSEventTypeKeyDown, false, 0, qtWindow);
  key(NSEventTypeKeyUp, false, 0, qtWindow);
  QVERIFY2(!paused(), "Space in the Qt library must not control the native player");
  key(NSEventTypeKeyDown, false, 0, qtWindow, 125, @"\uF701");
  key(NSEventTypeKeyUp, false, 0, qtWindow, 125, @"\uF701");
  QCOMPARE(item.getProperty("volume").toInt(), unfocusedVolume);
  item.setVisible(false);
  key(NSEventTypeKeyDown);
  key(NSEventTypeKeyUp);
  QVERIFY2(!paused(), "Hidden playback must not consume input");
  item.commandAsync({"stop"});
  QTest::qWait(300);
}

int main(int argc, char** argv)
{
  QQuickWindow::setGraphicsApi(QSGRendererInterface::OpenGL);
  QGuiApplication app(argc, argv);
  TestMacosPause test;
  return QTest::qExec(&test, argc, argv);
}

#include "test_macos_pause.moc"
