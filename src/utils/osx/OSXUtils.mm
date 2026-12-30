#include "OSXUtils.h"
#include <QDebug>
#include <QScreen>
#include <QPointer>
#include <QWindow>
#import <Cocoa/Cocoa.h>

// Qt puts a hidden, disabled Settings… into the application menu and gives it ⌘, . AppKit takes the
// key for that item, so the page never had it and nothing opened. This one replaces it: the
// page's own ⌘, opens the settings, so the item hands the page that key.
@interface TigerestSettingsMenu : NSObject <NSMenuItemValidation>
@end

@implementation TigerestSettingsMenu
{
@public
  QPointer<QWindow> page;
}
- (NSWindow*)pageWindow
{
  return page && page->handle() ? [reinterpret_cast<NSView*>(page->winId()) window] : nil;
}
- (BOOL)validateMenuItem:(NSMenuItem*)item
{
  // While the video has a window of its own, the page is behind it.
  return self.pageWindow.isVisible && (!NSApp.keyWindow || NSApp.keyWindow == self.pageWindow);
}
- (void)openSettings:(id)sender
{
  NSWindow* window = self.pageWindow;
  if (![self validateMenuItem:nil])
    return;
  for (NSNumber* type in @[@(NSEventTypeKeyDown), @(NSEventTypeKeyUp)])
    [window sendEvent:[NSEvent keyEventWithType:static_cast<NSEventType>(type.unsignedIntegerValue)
                                       location:NSZeroPoint
                                  modifierFlags:NSEventModifierFlagCommand
                                      timestamp:NSProcessInfo.processInfo.systemUptime
                                   windowNumber:window.windowNumber
                                        context:nil
                                     characters:@","
                    charactersIgnoringModifiers:@","
                                      isARepeat:NO
                                        keyCode:43]];
}
@end

/////////////////////////////////////////////////////////////////////////////////////////
QString OSXUtils::ComputerName()
{
  return QString::fromNSString([[NSHost currentHost] localizedName]);
}

/////////////////////////////////////////////////////////////////////////////////////////
OSStatus OSXUtils::SendAppleEventToSystemProcess(AEEventID eventToSendID)
{
  AEAddressDesc targetDesc;
  static const  ProcessSerialNumber kPSNOfSystemProcess = {0, kSystemProcess };
  AppleEvent    eventReply  = {typeNull, nullptr};
  AppleEvent    eventToSend = {typeNull, nullptr};

  OSStatus status = AECreateDesc(typeProcessSerialNumber,
    &kPSNOfSystemProcess, sizeof(kPSNOfSystemProcess), &targetDesc);

  if (status != noErr)
    return status;

  status = AECreateAppleEvent(kCoreEventClass, eventToSendID,
    &targetDesc, kAutoGenerateReturnID, kAnyTransactionID, &eventToSend);
  AEDisposeDesc(&targetDesc);

  if (status != noErr)
    return status;

  status = AESendMessage(&eventToSend, &eventReply, kAENormalPriority, kAEDefaultTimeout);
  AEDisposeDesc(&eventToSend);

  if (status != noErr)
    return status;

  AEDisposeDesc(&eventReply);

  return status;
}

/////////////////////////////////////////////////////////////////////////////////////////
void OSXUtils::SetCursorVisible(bool visible)
{
  if (visible)
    [NSCursor unhide];
  else
    [NSCursor hide];
}

bool OSXUtils::ReducesMotion()
{
  return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

/////////////////////////////////////////////////////////////////////////////////////////
bool OSXUtils::ScreenSupportsEDR(const QScreen* screen)
{
  if (!screen)
    return false;
  // Qt and CoreGraphics share the global top-left point space; Qt's display
  // index is not a CGDirectDisplayID.
  const QPoint center = screen->geometry().center();
  CGDirectDisplayID display = kCGNullDirectDisplay;
  uint32_t count = 0;
  if (CGGetDisplaysWithPoint(CGPointMake(center.x(), center.y()), 1, &display, &count) != kCGErrorSuccess || !count)
    return false;
  for (NSScreen* candidate in [NSScreen screens])
  {
    NSNumber* number = candidate.deviceDescription[@"NSScreenNumber"];
    if (number && number.unsignedIntValue == display)
      return candidate.maximumPotentialExtendedDynamicRangeColorComponentValue > 1.0;
  }
  return false;
}

/////////////////////////////////////////////////////////////////////////////////////////
void OSXUtils::InstallSettingsMenuItem(QWindow* page)
{
  // The menu holds its items' target weakly.
  static TigerestSettingsMenu* target = [[TigerestSettingsMenu alloc] init];
  target->page = page;
  NSMenu* menu = [[NSApp.mainMenu itemAtIndex:0] submenu];
  if (!menu || [menu indexOfItemWithTarget:target andAction:@selector(openSettings:)] >= 0)
    return;
  for (NSMenuItem* item in menu.itemArray)
  {
    if (![item.keyEquivalent isEqualToString:@","])
      continue;
    item.keyEquivalent = @"";
    NSMenuItem* settings = [[NSMenuItem alloc] initWithTitle:@"设置…" action:@selector(openSettings:) keyEquivalent:@","];
    settings.target = target;
    [menu insertItem:settings atIndex:[menu indexOfItem:item]];
    return;
  }
  qWarning() << "No Settings item in the application menu; ⌘, goes to the page as it is.";
}
