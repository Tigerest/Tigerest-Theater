#pragma once

#include <QString>
#include <QStringList>

// What the player says while it waits, in 妹抖酱's voice: the same on every client. tests/fixtures/wait-words.json is the
// one table of it, and test_start_black compares these with it. Errors, questions and settings are said plainly.
namespace WaitWords
{
inline const QStringList& opening()
{
  static const QStringList lines{
      QStringLiteral("妹抖酱正在全力烧烤~"),
      QStringLiteral("影片马上出炉，妹抖酱先闻一下~"),
      QStringLiteral("妹抖酱去搬影片啦，稍等一小下~"),
      QStringLiteral("妹抖酱准备拉幕啦，偷偷数到三~"),
      QStringLiteral("妹抖酱端着影片一路小跑~"),
      QStringLiteral("妹抖酱偷尝了一颗爆米花，马上开演~"),
  };
  return lines;
}

// In the place of these when an episode follows the one before it.
inline QString next() { return QStringLiteral("下一集马上端来，妹抖酱早有准备~"); }
// Said on the page, when the wait has come to nothing.
inline QString unanswered() { return QStringLiteral("服务器一直没有回应，请稍后再试"); }

// What is waited for, after some seconds.
inline QString asked() { return QStringLiteral("服务器还没有回应，妹抖酱再去敲敲门~"); }
inline QString server() { return QStringLiteral("妹抖酱正在哄服务器交出影片~"); }
inline QString reading() { return QStringLiteral("影片来啦，让妹抖酱先帮你瞅一眼~"); }
inline QString subtitle() { return QStringLiteral("妹抖酱正在摆字幕，摆得整整齐齐~"); }
inline QString audio() { return QStringLiteral("妹抖酱正在试音，先偷听一小段~"); }
inline QString display() { return QStringLiteral("妹抖酱正在给显示器换挡，黑一下别担心~"); }
inline QString compiling() { return QStringLiteral("妹抖酱正在给补帧引擎生火~"); }
inline QString engine() { return QStringLiteral("妹抖酱正在把补帧引擎推出来~"); }

// And when it takes really long. The way out follows on a line of its own.
inline QString longServer() { return QStringLiteral("服务器很久没有回应，妹抖酱也没辙了。可以再等等"); }
inline QString longFile() { return QStringLiteral("影片送得很慢，请检查一下网络和服务器。可以再等等"); }
inline QString longPicture() { return QStringLiteral("第一个画面还没有出来，这台设备解码这部影片可能很吃力"); }
inline QString longPictureDry() { return QStringLiteral("画面的数据来得很慢，请检查一下网络和服务器"); }

// The way out: over the pages, and over mpv's window, where the mouse is mpv's and its Back does nothing.
inline QString leavePage() { return QStringLiteral("等不及的话，按 Esc 或返回就能开溜"); }
inline QString leaveVideo() { return QStringLiteral("等不及的话，按 Esc 就能开溜"); }

// The film plays already.
inline QString subtitleComes() { return QStringLiteral("妹抖酱正在翻找字幕~"); }
}
