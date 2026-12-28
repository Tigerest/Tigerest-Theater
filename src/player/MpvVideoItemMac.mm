#include "MpvVideoItem.h"

#include "PlayerComponent.h"
#include "system/LocalMedia.h"
#include "system/SystemComponent.h"

#include <QDebug>
#include <QFileInfo>
#include <QKeyEvent>
#include <QQuickWindow>
#include <QWindow>

#import <AppKit/AppKit.h>
#import <Carbon/Carbon.h>
#import <objc/runtime.h>
#include <algorithm>
#include <dlfcn.h>
#include <mpv/client.h>

// Takes what is typed into an open search box (or mpv's console) through the
// system's input method: Pinyin, kana, dead keys. mpv's Cocoa view knows
// nothing of input methods, so while a box is open this empty view is the
// first responder of mpv's window and macOS composes for it. The keys come
// from the event monitor below; the pointer never finds it.
@interface TigerestTextInput : NSView <NSTextInputClient>
@property(copy) void (^committed)(NSString* text);
@property(copy) void (^composing)(NSString* text, NSUInteger cursor);
@property(copy) NSRect (^caret)(void);   // on the screen; the candidates open there
@property(weak) NSResponder* before;
// NO for a key that types nothing now: mpv gets it (Return, Escape, the arrows).
- (BOOL)take:(NSEvent*)keyDown;
- (void)drop;
@end

@implementation TigerestTextInput {
    NSString* _marked;
    NSRange _selected;
    BOOL _command;
}
- (BOOL)acceptsFirstResponder { return YES; }
- (NSView*)hitTest:(NSPoint)point { return nil; }
- (BOOL)take:(NSEvent*)keyDown
{
    _command = NO;
    [self interpretKeyEvents:@[keyDown]];
    return !_command;
}
- (void)drop
{
    if (!_marked.length)
        return;
    _marked = nil;
    [self.inputContext discardMarkedText];
}
- (void)doCommandBySelector:(SEL)selector { _command = YES; }
- (void)insertText:(id)string replacementRange:(NSRange)range
{
    NSString* text = [string isKindOfClass:NSAttributedString.class] ? [string string] : string;
    const BOOL composed = _marked.length > 0;
    _marked = nil;
    if (composed)
        self.composing(@"", 0);
    self.committed(text);
}
- (void)setMarkedText:(id)string selectedRange:(NSRange)selected replacementRange:(NSRange)range
{
    _marked = [([string isKindOfClass:NSAttributedString.class] ? [string string] : string) copy];
    _selected = selected.location == NSNotFound || NSMaxRange(selected) > _marked.length
        ? NSMakeRange(_marked.length, 0) : selected;
    self.composing(_marked, _selected.location);
}
- (void)unmarkText
{
    if (_marked.length)
        [self insertText:_marked replacementRange:NSMakeRange(NSNotFound, 0)];
}
- (BOOL)hasMarkedText { return _marked.length > 0; }
- (NSRange)markedRange { return _marked.length ? NSMakeRange(0, _marked.length) : NSMakeRange(NSNotFound, 0); }
- (NSRange)selectedRange { return _marked.length ? _selected : NSMakeRange(0, 0); }
- (NSArray<NSAttributedStringKey>*)validAttributesForMarkedText { return @[]; }
- (NSAttributedString*)attributedSubstringForProposedRange:(NSRange)range actualRange:(NSRangePointer)actual { return nil; }
- (NSUInteger)characterIndexForPoint:(NSPoint)point { return NSNotFound; }
- (NSRect)firstRectForCharacterRange:(NSRange)range actualRange:(NSRangePointer)actual { return self.caret(); }
@end

namespace
{
// The character a key types on a keyboard layout, with or without Shift.
QString layoutCharacter(TISInputSourceRef source, unsigned short keyCode, bool shift)
{
    if (!source)
        return {};
    const auto data = static_cast<CFDataRef>(TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData));
    if (!data)
        return {};
    const auto* layout = reinterpret_cast<const UCKeyboardLayout*>(CFDataGetBytePtr(data));
    UInt32 deadKeys = 0;
    UniChar text[4];
    UniCharCount length = 0;
    if (UCKeyTranslate(layout, keyCode, kUCKeyActionDown, shift ? (shiftKey >> 8) : 0, LMGetKbdType(),
                       kUCKeyTranslateNoDeadKeysMask, &deadKeys, 4, &length, text) != noErr)
        return {};
    return QString::fromUtf16(reinterpret_cast<const char16_t*>(text), length);
}

// The character that names a key for mpv, given what the current layout types
// on it. A Chinese, Japanese or Korean input source, or a layout without
// ASCII, types something else than the key's ASCII character: the Pinyin
// layout gives a full-width comma, Zhuyin gives Bopomofo for letters.
// Bindings are written in ASCII and a key must keep its name when the input
// source changes, so such a key takes its character from the ASCII-capable
// layout that macOS itself uses for shortcuts. A Latin layout's own
// characters (ö, é) stay as they are. Pinyin types two characters on some
// keys (…… with Shift+6, —— with Shift+minus); those are named the same way.
QString keyCharacter(unsigned short keyCode, bool shift, const QString& typed)
{
    const auto characters = typed.toUcs4();
    if (characters.size() == 1 && characters.front() < 0x7f)
        return typed;
    TISInputSourceRef ascii = TISCopyCurrentASCIICapableKeyboardLayoutInputSource();
    const QString name = layoutCharacter(ascii, keyCode, shift);
    if (ascii)
        CFRelease(ascii);
    return name.size() == 1 && name.front().unicode() > 0x20 && name.front().unicode() < 0x7f ? name : typed;
}

QString mpvKeyName(NSEvent* event)
{
    QString key;
    switch (event.keyCode) {
    case kVK_Space: key = "SPACE"; break;
    case kVK_Return: key = "ENTER"; break;
    case kVK_Escape: key = "ESC"; break;
    case kVK_Delete: key = "BS"; break;
    case kVK_ForwardDelete: key = "DEL"; break;
    case kVK_Tab: key = "TAB"; break;
    case kVK_LeftArrow: key = "LEFT"; break;
    case kVK_RightArrow: key = "RIGHT"; break;
    case kVK_UpArrow: key = "UP"; break;
    case kVK_DownArrow: key = "DOWN"; break;
    case kVK_Home: key = "HOME"; break;
    case kVK_End: key = "END"; break;
    case kVK_PageUp: key = "PGUP"; break;
    case kVK_PageDown: key = "PGDWN"; break;
    case kVK_Help: key = "INS"; break;
    case kVK_F1: key = "F1"; break;
    case kVK_F2: key = "F2"; break;
    case kVK_F3: key = "F3"; break;
    case kVK_F4: key = "F4"; break;
    case kVK_F5: key = "F5"; break;
    case kVK_F6: key = "F6"; break;
    case kVK_F7: key = "F7"; break;
    case kVK_F8: key = "F8"; break;
    case kVK_F9: key = "F9"; break;
    case kVK_F10: key = "F10"; break;
    case kVK_F11: key = "F11"; break;
    case kVK_F12: key = "F12"; break;
    case kVK_F13: key = "F13"; break;
    case kVK_F14: key = "F14"; break;
    case kVK_F15: key = "F15"; break;
    case kVK_F16: key = "F16"; break;
    case kVK_F17: key = "F17"; break;
    case kVK_F18: key = "F18"; break;
    case kVK_F19: key = "F19"; break;
    case kVK_F20: key = "F20"; break;
    case kVK_ANSI_KeypadEnter: key = "KP_ENTER"; break;
    case kVK_ANSI_KeypadDecimal: key = "KP_DEC"; break;
    // The keypad's operators are named by their characters, as the Qt item
    // (MpvVideoItem::keyName) and the shortcut editor name them: mpv does not
    // fall back from KP_ADD to a binding of "+".
    case kVK_ANSI_KeypadPlus: key = "+"; break;
    case kVK_ANSI_KeypadMinus: key = "-"; break;
    case kVK_ANSI_KeypadMultiply: key = "*"; break;
    case kVK_ANSI_KeypadDivide: key = "/"; break;
    case kVK_ANSI_Keypad0: key = "KP0"; break;
    case kVK_ANSI_Keypad1: key = "KP1"; break;
    case kVK_ANSI_Keypad2: key = "KP2"; break;
    case kVK_ANSI_Keypad3: key = "KP3"; break;
    case kVK_ANSI_Keypad4: key = "KP4"; break;
    case kVK_ANSI_Keypad5: key = "KP5"; break;
    case kVK_ANSI_Keypad6: key = "KP6"; break;
    case kVK_ANSI_Keypad7: key = "KP7"; break;
    case kVK_ANSI_Keypad8: key = "KP8"; break;
    case kVK_ANSI_Keypad9: key = "KP9"; break;
    default:
        // Cocoa preserves Shift here, but removes Ctrl/Option/Command. Use the
        // resulting Unicode character so layout, case and punctuation survive.
        key = keyCharacter(event.keyCode, event.modifierFlags & NSEventModifierFlagShift,
                           QString::fromNSString(event.charactersIgnoringModifiers));
        const auto characters = key.toUcs4();
        if (characters.size() != 1 || !QChar::isPrint(characters.front()))
            return {};
        break;
    }

    QStringList modifiers;
    if (event.modifierFlags & NSEventModifierFlagControl) modifiers << "Ctrl";
    if (event.modifierFlags & NSEventModifierFlagOption) modifiers << "Alt";
    if (event.modifierFlags & NSEventModifierFlagCommand) modifiers << "Meta";
    // Shift is already represented by printable text (e.g. A or !).
    if ((event.modifierFlags & NSEventModifierFlagShift) && key.toUcs4().size() != 1)
        modifiers << "Shift";
    modifiers << key;
    return modifiers.join('+');
}

bool isMpvWindow(NSWindow* window)
{
    if (!window)
        return false;

    // mpv's Swift module name varies between builds (for example "swift").
    // Identify its NSWindow by the loaded library that implements the class,
    // so Qt library/search windows and native system dialogs are left alone.
    const char* image = class_getImageName(window.class);
    return image && [[[NSString stringWithUTF8String:image] lastPathComponent]
                     hasPrefix:@"libmpv."];
}
}

namespace
{
// What is dropped on mpv's own view, mpv would open by itself: the page would
// go on as if its item still played, and tell the server how far the other
// file is. Videos go where those dropped on the library page go; subtitles are
// added by mpv, danmaku by their plugin; nothing else is taken.
enum class Drop { Refused, Videos, Subtitles, Danmaku };
IMP g_mpvDrop = nullptr;

Drop dropped(id<NSDraggingInfo> drag, QStringList* videos = nullptr, LocalMedia::ForVideo* forVideo = nullptr)
{
    QList<QUrl> urls;
    for (NSURL* url in [drag.draggingPasteboard readObjectsForClasses:@[NSURL.class] options:nil])
        urls << QUrl::fromNSURL(url.filePathURL ?: url);
    const QStringList files = LocalMedia::droppedVideos(urls);
    const LocalMedia::ForVideo added = LocalMedia::droppedOnVideo(urls, PlayerComponent::Get().danmakuLoaded());
    if (forVideo)
        *forVideo = added;
    if (videos) {
        // Qt lists a folder with composed names (が is one character), Finder
        // gives them as they are on the disk: the same file would be two.
        *videos = files;
        for (QString& file : *videos)
            file = file.normalized(QString::NormalizationForm_C);
    }
    return !files.isEmpty() ? Drop::Videos : !added.danmaku.isEmpty() ? Drop::Danmaku
        : !added.subtitles.isEmpty() ? Drop::Subtitles : Drop::Refused;
}

NSDragOperation dropEntered(id, SEL, id<NSDraggingInfo> drag)
{
    return dropped(drag) == Drop::Refused ? NSDragOperationNone : NSDragOperationCopy;
}

BOOL dropPerformed(id view, SEL method, id<NSDraggingInfo> drag)
{
    QStringList videos;
    LocalMedia::ForVideo forVideo;
    switch (dropped(drag, &videos, &forVideo)) {
    case Drop::Videos:
        SystemComponent::Get().openLocalFiles(videos);
        return YES;
    case Drop::Subtitles:
        return reinterpret_cast<BOOL (*)(id, SEL, id<NSDraggingInfo>)>(g_mpvDrop)(view, method, drag);
    case Drop::Danmaku:   // and the subtitles that came with them
        PlayerComponent::Get().addDroppedFiles(forVideo.subtitles, forVideo.danmaku);
        return YES;
    case Drop::Refused:
        break;
    }
    return NO;
}

// mpv's view class, known by its library as its window is (isMpvWindow).
void takeMpvDrops()
{
    Dl_info library;
    if (g_mpvDrop || !dladdr(reinterpret_cast<const void*>(&mpv_create), &library))
        return;
    unsigned int count = 0;
    const char** names = objc_copyClassNamesForImage(library.dli_fname, &count);
    for (unsigned int i = 0; i < count && !g_mpvDrop; ++i) {
        Class view = objc_getClass(names[i]), ancestor = view;
        while (ancestor && ancestor != NSView.class)   // Swift's own classes need not answer isSubclassOfClass:
            ancestor = class_getSuperclass(ancestor);
        if (!ancestor)
            continue;
        // Its own methods, not those NSView has for everyone.
        unsigned int methods = 0;
        Method entered = nullptr, performed = nullptr;
        Method* own = class_copyMethodList(view, &methods);
        for (unsigned int m = 0; m < methods; ++m) {
            if (method_getName(own[m]) == @selector(draggingEntered:))
                entered = own[m];
            else if (method_getName(own[m]) == @selector(performDragOperation:))
                performed = own[m];
        }
        free(own);
        if (entered && performed) {
            method_setImplementation(entered, reinterpret_cast<IMP>(dropEntered));
            g_mpvDrop = method_setImplementation(performed, reinterpret_cast<IMP>(dropPerformed));
        }
    }
    free(names);
    if (!g_mpvDrop)
        qWarning() << "mpv's view was not found: it opens what is dropped on the video by itself";
}

// mpv's playback window: the visible one, else any of its windows.
NSWindow* playbackWindow()
{
    for (NSWindow* window in NSApp.windows)
        if (isMpvWindow(window) && window.isVisible)
            return window;
    for (NSWindow* window in NSApp.windows)
        if (isMpvWindow(window))
            return window;
    return nil;
}

NSWindow* cocoaWindow(QWindow* window)
{
    if (!window)
        return nil;
    NSView* view = (__bridge NSView*)reinterpret_cast<void*>(window->winId());
    return view.window;
}

// Qt's global coordinates have their origin at the top left of the primary
// screen, Cocoa's at its bottom left; both count points.
NSRect cocoaRect(const QRectF& rect)
{
    const CGFloat height = NSScreen.screens.firstObject.frame.size.height;
    return NSMakeRect(rect.x(), height - rect.y() - rect.height(), rect.width(), rect.height());
}

QRectF qtRect(NSRect rect)
{
    const CGFloat height = NSScreen.screens.firstObject.frame.size.height;
    return QRectF(rect.origin.x, height - rect.origin.y - rect.size.height, rect.size.width, rect.size.height);
}
}

// Fullscreen transitions in progress in this application: AppKit runs one
// at a time, and a window shown or attached during one stays where it was.
// A transition that fails sends no notification; three seconds end it.
static int g_fullScreenTransitions = 0;
static CFAbsoluteTime g_fullScreenTransitionStarted = 0;
// When mpv's window was closed in full screen, until macOS has left its Space.
static CFAbsoluteTime g_fullScreenSpaceLeft = 0;
static void observeFullScreenTransitions()
{
    static bool observing = false;
    if (observing)
        return;
    observing = true;
    NSNotificationCenter* center = NSNotificationCenter.defaultCenter;
    for (NSNotificationName name in @[NSWindowWillEnterFullScreenNotification, NSWindowWillExitFullScreenNotification])
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification*) {
            g_fullScreenTransitions++;
            g_fullScreenTransitionStarted = CFAbsoluteTimeGetCurrent();
        }];
    for (NSNotificationName name in @[NSWindowDidEnterFullScreenNotification, NSWindowDidExitFullScreenNotification])
        [center addObserverForName:name object:nil queue:nil usingBlock:^(NSNotification*) {
            g_fullScreenTransitions = std::max(0, g_fullScreenTransitions - 1);
        }];
    [center addObserverForName:NSWindowWillCloseNotification object:nil queue:nil usingBlock:^(NSNotification* closing) {
        NSWindow* window = closing.object;
        if (isMpvWindow(window) && (window.styleMask & NSWindowStyleMaskFullScreen))
            g_fullScreenSpaceLeft = CFAbsoluteTimeGetCurrent();
    }];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceActiveSpaceDidChangeNotification
                                                                object:nil queue:nil usingBlock:^(NSNotification*) {
        g_fullScreenSpaceLeft = 0;
    }];
}

// The Space goes with an animation of about 0.6 s, after the window has said
// that it left full screen. Nothing changes when another Space is in front.
bool MpvVideoItem::macLeavingFullScreenSpace()
{
    return g_fullScreenSpaceLeft > 0 && CFAbsoluteTimeGetCurrent() - g_fullScreenSpaceLeft < 1;
}

bool MpvVideoItem::macFullScreenTransitionActive()
{
    observeFullScreenTransitions();
    if (g_fullScreenTransitions > 0 && CFAbsoluteTimeGetCurrent() - g_fullScreenTransitionStarted > 3)
        g_fullScreenTransitions = 0;
    return g_fullScreenTransitions > 0;
}

bool MpvVideoItem::macWindowFullScreen(QWindow* window)
{
    NSWindow* native = cocoaWindow(window);
    return native && (native.styleMask & NSWindowStyleMaskFullScreen);
}

bool MpvVideoItem::macPlaybackWindowAttached()
{
    NSWindow* window = playbackWindow();
    return window && window.parentWindow != nil;
}

QVariantMap MpvVideoItem::macKeyNames()
{
    static const struct { const char* code; unsigned short key; } keys[] = {
        {"KeyA", kVK_ANSI_A}, {"KeyB", kVK_ANSI_B}, {"KeyC", kVK_ANSI_C}, {"KeyD", kVK_ANSI_D}, {"KeyE", kVK_ANSI_E},
        {"KeyF", kVK_ANSI_F}, {"KeyG", kVK_ANSI_G}, {"KeyH", kVK_ANSI_H}, {"KeyI", kVK_ANSI_I}, {"KeyJ", kVK_ANSI_J},
        {"KeyK", kVK_ANSI_K}, {"KeyL", kVK_ANSI_L}, {"KeyM", kVK_ANSI_M}, {"KeyN", kVK_ANSI_N}, {"KeyO", kVK_ANSI_O},
        {"KeyP", kVK_ANSI_P}, {"KeyQ", kVK_ANSI_Q}, {"KeyR", kVK_ANSI_R}, {"KeyS", kVK_ANSI_S}, {"KeyT", kVK_ANSI_T},
        {"KeyU", kVK_ANSI_U}, {"KeyV", kVK_ANSI_V}, {"KeyW", kVK_ANSI_W}, {"KeyX", kVK_ANSI_X}, {"KeyY", kVK_ANSI_Y},
        {"KeyZ", kVK_ANSI_Z},
        {"Digit0", kVK_ANSI_0}, {"Digit1", kVK_ANSI_1}, {"Digit2", kVK_ANSI_2}, {"Digit3", kVK_ANSI_3},
        {"Digit4", kVK_ANSI_4}, {"Digit5", kVK_ANSI_5}, {"Digit6", kVK_ANSI_6}, {"Digit7", kVK_ANSI_7},
        {"Digit8", kVK_ANSI_8}, {"Digit9", kVK_ANSI_9},
        {"Minus", kVK_ANSI_Minus}, {"Equal", kVK_ANSI_Equal}, {"BracketLeft", kVK_ANSI_LeftBracket},
        {"BracketRight", kVK_ANSI_RightBracket}, {"Backslash", kVK_ANSI_Backslash},
        {"Semicolon", kVK_ANSI_Semicolon}, {"Quote", kVK_ANSI_Quote}, {"Backquote", kVK_ANSI_Grave},
        {"Comma", kVK_ANSI_Comma}, {"Period", kVK_ANSI_Period}, {"Slash", kVK_ANSI_Slash}};
    TISInputSourceRef current = TISCopyCurrentKeyboardLayoutInputSource();
    QVariantMap names;
    for (const auto& entry : keys) {
        QStringList pair;
        for (const bool shift : {false, true}) {
            const QString name = keyCharacter(entry.key, shift, layoutCharacter(current, entry.key, shift));
            const auto characters = name.toUcs4();
            pair << (characters.size() == 1 && QChar::isPrint(characters.front()) ? name : QString());
        }
        names.insert(QString::fromLatin1(entry.code), pair);
    }
    if (current)
        CFRelease(current);
    return names;
}

QString MpvVideoItem::macKeyName(const QKeyEvent* event)
{
    // Character keys only: Qt's codes for the others start at 0x01000000,
    // and the keypad has names of its own. An event made in code has no
    // native data at all; 0 alone is the code of the A key (which gets here
    // when the layout types no Latin letter on it).
    const quint32 keyCode = event->nativeVirtualKey();
    const bool madeInCode = keyCode == 0 && event->nativeModifiers() == 0 && !event->spontaneous();
    if (event->key() <= Qt::Key_Space || event->key() >= 0x01000000 || (event->modifiers() & Qt::KeypadModifier) ||
        keyCode > 0x7f || madeInCode)
        return {};
    const bool shift = event->modifiers() & Qt::ShiftModifier;
    TISInputSourceRef current = TISCopyCurrentKeyboardLayoutInputSource();
    const QString name = keyCharacter(keyCode, shift, layoutCharacter(current, keyCode, shift));
    if (current)
        CFRelease(current);
    const auto characters = name.toUcs4();
    return characters.size() == 1 && characters.front() > 0x20 && QChar::isPrint(characters.front()) ? name : QString();
}

// To the front, out of the Dock too, and the client with it.
void MpvVideoItem::macRaisePlaybackWindow()
{
    NSWindow* window = playbackWindow();
    if (!window || (!window.visible && !window.miniaturized))
        return;
    if (window.miniaturized)
        [window deminiaturize:nil];
    [window makeKeyAndOrderFront:nil];
    [NSApp activateIgnoringOtherApps:YES];
}

bool MpvVideoItem::macPlaybackWindowFullScreen()
{
    NSWindow* window = playbackWindow();
    return window && (window.styleMask & NSWindowStyleMaskFullScreen);
}

QRect MpvVideoItem::macPlaybackWindowGeometry() const
{
    NSWindow* window = playbackWindow();
    if (!window || !window.isVisible)
        return {};
    return qtRect([window contentRectForFrameRect:window.frame]).toRect();
}

void MpvVideoItem::setMacProAttached(bool attached)
{
    if (attached == m_macProAttached) {
        if (attached)
            updateMacProFrame();
        return;
    }
    if (attached) {
        NSWindow* video = playbackWindow();
        NSWindow* parent = cocoaWindow(window());
        if (!video || !parent || video == parent) {
            qWarning() << "Professional mode: no playback window to attach";
            return;
        }
        const NSRect frame = video.frame;
        m_macProSavedFrame = QRectF(frame.origin.x, frame.origin.y, frame.size.width, frame.size.height);
        m_macProSavedStyle = video.styleMask;
        m_macProSavedBehavior = video.collectionBehavior;
        // A borderless child follows the page's window, also into its
        // fullscreen Space, and never enters fullscreen on its own.
        video.styleMask = NSWindowStyleMaskBorderless;
        video.collectionBehavior = (video.collectionBehavior & ~NSWindowCollectionBehaviorFullScreenPrimary) |
                                   NSWindowCollectionBehaviorFullScreenAuxiliary;
        [parent addChildWindow:video ordered:NSWindowAbove];
        m_macProWindow = (__bridge_retained void*)video;
        m_macProParent = (__bridge_retained void*)parent;
        m_macProAttached = true;
        updateMacProFrame();
        qInfo() << "Professional mode: playback window attached to the page";
        return;
    }
    NSWindow* video = (__bridge_transfer NSWindow*)m_macProWindow;
    NSWindow* parent = (__bridge_transfer NSWindow*)m_macProParent;
    m_macProWindow = nullptr;
    m_macProParent = nullptr;
    m_macProAttached = false;
    if (parent && video)
        [parent removeChildWindow:video];
    if (video) {
        video.styleMask = (NSWindowStyleMask)m_macProSavedStyle;
        video.collectionBehavior = (NSWindowCollectionBehavior)m_macProSavedBehavior;
        [video setFrame:NSMakeRect(m_macProSavedFrame.x(), m_macProSavedFrame.y(),
                                   m_macProSavedFrame.width(), m_macProSavedFrame.height())
                display:YES];
        qInfo() << "Professional mode: playback window detached";
    }
}

void MpvVideoItem::updateMacProFrame()
{
    if (!m_macProAttached || !window())
        return;
    NSWindow* video = (__bridge NSWindow*)m_macProWindow;
    const QRectF rect(mapToGlobal(QPointF(0, 0)), QSizeF(qMax<qreal>(1, width()), qMax<qreal>(1, height())));
    const NSRect frame = NSIntegralRect(cocoaRect(rect));
    if (!NSEqualRects(video.frame, frame)) {
        [video setFrame:frame display:YES];
        qDebug() << "Professional mode: video area" << rect << "frame" << NSStringFromRect(frame).UTF8String
                 << "now" << NSStringFromRect(video.frame).UTF8String;
    }
}

void MpvVideoItem::installMacInputMonitor()
{
    if (m_macInputMonitor)
        return;
    takeMpvDrops();
    observeFullScreenTransitions();

    // libmpv disables default bindings in system-config mode unless opted in.
    // Keep the host's basic shortcuts available without replacing explicit
    // user bindings. Normal bindings still yield to UOSC's forced menu keys.
    const QVariantList bindings = getProperty(QStringLiteral("input-bindings")).toList();
    const QHash<QString, QString> fallbacks{
        {QStringLiteral("SPACE"), QStringLiteral("cycle pause")},
        {QStringLiteral("F11"), QStringLiteral("cycle fullscreen")},
    };
    for (auto fallback = fallbacks.cbegin(); fallback != fallbacks.cend(); ++fallback) {
        bool bound = false;
        for (const QVariant& value : bindings) {
            const QVariantMap binding = value.toMap();
            if (binding.value(QStringLiteral("key")).toString() == fallback.key() &&
                binding.value(QStringLiteral("priority")).toInt() >= 0) {
                bound = true;
                break;
            }
        }
        if (!bound)
            commandAsync({QStringLiteral("keybind"), fallback.key(), fallback.value()});
    }

    __block bool doubleClickDown = false;
    const NSEventMask mask = NSEventMaskKeyDown | NSEventMaskKeyUp |
                             NSEventMaskLeftMouseDown | NSEventMaskLeftMouseUp;
    id monitor = [NSEvent addLocalMonitorForEventsMatchingMask:mask handler:^NSEvent*(NSEvent* event) {
        if (!m_nativeGpuNext || !isVisible() || NSApp.modalWindow || !isMpvWindow(event.window)) {
            releaseMacKeys();
            doubleClickDown = false;
            return event;
        }
        // The page never sees what is pressed over mpv's own window: Emby would take the viewer for gone.
        viewerThere();

        // libmpv's Cocoa window has no keyDown handler: the standalone mpv
        // Application normally dispatches keys, but here Qt owns NSApplication.
        // Forward through mpv's bindings so forced UOSC menu/search bindings
        // take priority over playback shortcuts, including Space and Escape.
        if (event.type == NSEventTypeKeyUp) {
            const QString key = m_macPressedKeys.take(event.keyCode);
            if (!key.isEmpty()) {
                commandAsync({QStringLiteral("keyup"), key});
                return nil;
            }
            return event;
        }
        if (event.type == NSEventTypeKeyDown) {
            if (macTextInputTakes((__bridge void*)event))
                return nil;
            // mpv owns repeat timing after keydown. Cocoa repeats must not
            // toggle non-repeatable commands such as pause multiple times.
            if (event.isARepeat || m_macPressedKeys.contains(event.keyCode))
                return nil;
            if ((event.modifierFlags & NSEventModifierFlagCommand) &&
                [NSApp.mainMenu performKeyEquivalent:event])
                return nil;
            const QString key = mpvKeyName(event);
            if (key.isEmpty())
                return event;
            m_macPressedKeys.insert(event.keyCode, key);
            commandAsync({QStringLiteral("keydown"), key});
            return nil;
        }

        // input.conf suppresses mpv's own double-click action because the Qt
        // host handles it. The separate Cocoa window needs the same treatment:
        // consume the second press AND release to avoid duplicate mpv/UOSC input.
        // Two quick clicks on a control (forward 10 seconds, twice) are two
        // clicks and go on to mpv, as in the Qt item. mpv lets go at once of a
        // press that counts as a second one, so a slider could not be held:
        // each counts as the first.
        if (event.type == NSEventTypeLeftMouseDown && event.clickCount > 1 && m_pointerOnControl)
            return [NSEvent mouseEventWithType:event.type location:event.locationInWindow
                modifierFlags:event.modifierFlags timestamp:event.timestamp
                windowNumber:event.windowNumber context:nil eventNumber:event.eventNumber
                clickCount:1 pressure:event.pressure];
        if (event.type == NSEventTypeLeftMouseDown && event.clickCount == 2) {
            NSView* content = event.window.contentView;
            const NSPoint point = [content convertPoint:event.locationInWindow fromView:nil];
            if (NSPointInRect(point, content.bounds)) {
                doubleClickDown = true;
                togglePause();
                return nil;
            }
        }
        if (event.type == NSEventTypeLeftMouseUp && doubleClickDown) {
            doubleClickDown = false;
            return nil;
        }
        return event;
    }];
    m_macInputMonitor = (__bridge_retained void*)monitor;
    id observer = [NSNotificationCenter.defaultCenter addObserverForName:NSWindowDidResignKeyNotification
        object:nil queue:nil usingBlock:^(NSNotification* notification) {
            if (isMpvWindow(notification.object)) {
                releaseMacKeys();
                doubleClickDown = false;
            }
        }];
    m_macInputFocusObserver = (__bridge_retained void*)observer;
    connect(this, &QQuickItem::visibleChanged, this, [this]() {
        if (!isVisible())
            releaseMacKeys();
    });
}

void MpvVideoItem::updateMacTextInput()
{
    TigerestTextInput* input = (__bridge TigerestTextInput*)m_macTextInput;
    NSWindow* window = playbackWindow();
    // In professional mode the page's window has the keyboard, and Qt asks for
    // the input method there.
    if (!m_textInput || !m_nativeGpuNext || !window || window.parentWindow) {
        closeMacTextInput();
        return;
    }
    if (input && input.window == window) {
        [input.inputContext invalidateCharacterCoordinates];
        return;
    }
    closeMacTextInput();
    input = [[TigerestTextInput alloc] initWithFrame:NSZeroRect];
    input.committed = ^(NSString* text) {
        if (m_textInput)
            typeText(QString::fromNSString(text));
    };
    input.composing = ^(NSString* text, NSUInteger cursor) {
        setPreedit(m_textInput ? QString::fromNSString(text) : QString(), m_textInput ? qsizetype(cursor) : 0);
    };
    __weak TigerestTextInput* weakInput = input;
    input.caret = ^NSRect {
        NSWindow* const host = weakInput.window;
        if (!host)
            return NSZeroRect;
        // uosc counts pixels from the top left. The console draws its line at the bottom left.
        const CGFloat scale = host.backingScaleFactor;
        const auto pixels = [this, scale](const char* name) {
            return m_searchCursor.value(QString::fromLatin1(name)).toDouble() / scale;
        };
        const NSRect line = m_searchCursor.isEmpty() ? NSMakeRect(0, 20, 1, 20)
            : NSMakeRect(pixels("x"), NSHeight(host.contentView.bounds) - pixels("y") - pixels("h"), 1, pixels("h"));
        return [host convertRectToScreen:[host.contentView convertRect:line toView:nil]];
    };
    input.before = window.firstResponder;
    [window.contentView addSubview:input];
    [window makeFirstResponder:input];
    m_macTextInput = (__bridge_retained void*)input;
}

void MpvVideoItem::closeMacTextInput()
{
    if (!m_macTextInput)
        return;
    TigerestTextInput* input = (__bridge_transfer TigerestTextInput*)m_macTextInput;
    m_macTextInput = nullptr;
    [input drop];
    NSWindow* window = input.window;
    if (window.firstResponder == input)
        [window makeFirstResponder:input.before ?: window.contentView];
    [input removeFromSuperview];
}

bool MpvVideoItem::macTextInputTakes(void* keyDown)
{
    if (!m_textInput)
        return false;
    updateMacTextInput();
    NSEvent* event = (__bridge NSEvent*)keyDown;
    TigerestTextInput* input = (__bridge TigerestTextInput*)m_macTextInput;
    // A key that went to mpv belongs to it until it is let go. Command and
    // Control make commands (paste, delete a word); while something is being
    // composed, Control is the input method's: Kotoeri converts with it.
    if (!input || input.window != event.window || m_macPressedKeys.contains(event.keyCode) ||
        (event.modifierFlags & NSEventModifierFlagCommand) ||
        ((event.modifierFlags & NSEventModifierFlagControl) && !input.hasMarkedText))
        return false;
    return [input take:event];
}

void MpvVideoItem::releaseMacKeys()
{
    if (m_macPressedKeys.isEmpty())
        return;
    // Some libmpv builds crash on a keyup command with its optional name
    // omitted. Explicit names also limit cleanup to keys owned by this bridge.
    for (const QString& key : m_macPressedKeys)
        commandAsync({QStringLiteral("keyup"), key});
    m_macPressedKeys.clear();
}

void MpvVideoItem::removeMacInputMonitor()
{
    closeMacTextInput();
    if (!m_macInputMonitor)
        return;
    releaseMacKeys();
    id observer = (__bridge_transfer id)m_macInputFocusObserver;
    m_macInputFocusObserver = nullptr;
    [NSNotificationCenter.defaultCenter removeObserver:observer];
    id monitor = (__bridge_transfer id)m_macInputMonitor;
    m_macInputMonitor = nullptr;
    [NSEvent removeMonitor:monitor];
}
