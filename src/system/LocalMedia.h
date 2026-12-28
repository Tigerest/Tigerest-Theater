#pragma once

#include <QString>
#include <QStringList>
#include <QUrl>
#include <QVariantList>

// Video files on this computer, opened from the command line, a second launch
// ("Open with" in Explorer) or the file dialog. They play without a media
// server: nothing here contacts one.
namespace LocalMedia
{
// Extensions the file dialog offers and the installer registers for "Open with".
const QStringList& videoExtensions();
// The file dialog's name filters: videos first, then every file.
QStringList dialogFilters();
// The existing regular files among command-line arguments, which are paths or
// file:// URLs. Relative paths resolve against workingDirectory. Absolute,
// native separators, in the given order, without duplicates.
QStringList filesFromArguments(const QStringList& arguments, const QString& workingDirectory);
// The videos among what is dropped on the window, by their extensions; empty when there is none.
QStringList droppedVideos(const QList<QUrl>& urls);
// What a playing video takes of what is dropped on it, subtitles and danmaku: all of it, or nothing. Danmaku only
// where its plugin runs.
struct ForVideo
{
  QStringList subtitles;
  QStringList danmaku;
  bool isEmpty() const { return subtitles.isEmpty() && danmaku.isEmpty(); }
};
ForVideo droppedOnVideo(const QList<QUrl>& urls, bool danmaku);
// A batch in file-name order, numbers compared by value ("第2集" before "第10集").
QStringList sorted(QStringList files);
// The videos in a file's folder in that order, including the file itself even
// when its extension is not listed: one opened episode lists its season.
QStringList folderVideos(const QString& file);
// What mpv is given to open. It takes file:// URLs, but not one with a server in it: a file on a share
// (\\server\share\film.mkv, file://server/share/film.mkv) goes to it by its path.
QString address(const QUrl& url);
// What the page plays: {url, title, fileName} for each file.
QVariantList playlist(const QStringList& files);
}
