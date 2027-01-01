#ifndef OSXUTILS_H
#define OSXUTILS_H

#include <QString>
#include <ApplicationServices/ApplicationServices.h>

class QScreen;
class QWindow;

namespace OSXUtils
{
  QString ComputerName();
  OSStatus SendAppleEventToSystemProcess(AEEventID eventToSendID);

  void SetCursorVisible(bool visible);

  // True when the display under this screen can show EDR/HDR above SDR white
  // (XDR, Pro Display XDR, HDR external monitors with HDR enabled).
  bool ScreenSupportsEDR(const QScreen* screen);

  // 减弱动态效果, as it is set now.
  bool ReducesMotion();

  // The application menu's 设置…, ⌘, : it opens the settings window of the page in this window.
  void InstallSettingsMenuItem(QWindow* page);
};

#endif /* OSXUTILS_H */
