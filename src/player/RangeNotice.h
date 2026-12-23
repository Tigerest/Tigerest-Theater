#pragma once

#include <QStringList>
#include <QVariantMap>

// The notice at the top right that tells HDR or SDR output, as an osd-overlay command. A separate
// overlay: show-text shares mpv's one message slot, and the danmaku script's notices use their own
// top-left overlay. `stage` is the place uosc tells (user-data/tigerest/stage/rect): with one of
// its pages open the video is small in the page, and the notice stands in the video, smaller with
// it but never less than half as big, instead of over the page.
inline QStringList rangeNoticeOverlay(const QString& text, int width, int height, const QVariantMap& stage)
{
  int margin = qMax(16, height / 30), size = qMax(14, height / 40), right = width, top = 0;
  QString clip;
  const QVariantList edge = stage.value(QStringLiteral("clip")).toList();
  if (stage.value(QStringLiteral("s"), 1).toDouble() < 1 && edge.size() == 4)
  {
    const double scale = qMax(0.5, stage.value(QStringLiteral("s")).toDouble());
    margin = qRound(margin * scale);
    size = qMax(14, qRound(size * scale));
    right = qRound(edge[2].toDouble() * width);
    top = qRound(edge[1].toDouble() * height);
    clip = QStringLiteral("\\clip(%1,%2,%3,%4)").arg(qRound(edge[0].toDouble() * width)).arg(top)
        .arg(right).arg(qRound(edge[3].toDouble() * height));
  }
  // Fixed wording and mpv enum names only: no ASS braces or backslashes.
  QString ass = text;
  ass.replace('\n', QStringLiteral("\\N"));
  const QString data = QStringLiteral("{\\an9\\pos(%1,%2)%3\\fs%4\\bord%5\\shad0\\1c&HFFFFFF&\\3c&H000000&\\3a&H40&}")
      .arg(right - margin).arg(top + margin).arg(clip).arg(size).arg(qMax(2, size / 12)) + ass;
  return {QStringLiteral("osd-overlay"), QStringLiteral("47"), QStringLiteral("ass-events"), data,
          QString::number(width), QString::number(height), QStringLiteral("10")};
}
