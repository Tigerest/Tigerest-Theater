#include <QtTest>
#include <QDir>
#include <QFile>
#include <QTemporaryDir>
#include <QUrl>
#include "system/LocalMedia.h"

static QString touch(const QDir& dir, const QString& name)
{
  QFile file(dir.filePath(name));
  file.open(QIODevice::WriteOnly);
  file.write("x");
  return QDir::toNativeSeparators(QFileInfo(file).absoluteFilePath());
}

class TestLocalMedia : public QObject
{
  Q_OBJECT
private slots:
  void keepsExistingFilesInOrder()
  {
    QTemporaryDir root;
    QDir dir(root.path());
    dir.mkdir("folder");
    const QString first = touch(dir, QStringLiteral("测试 视频 [01].mkv"));
    const QString second = touch(dir, QStringLiteral("100% #2.mp4"));
    const QStringList files = LocalMedia::filesFromArguments(
      {QStringLiteral("100% #2.mp4"), QUrl::fromLocalFile(first).toString(), dir.filePath("missing.mkv"),
       dir.filePath("folder"), QString(), QStringLiteral("https://example.org/video.mkv"), second},
      root.path());
    // Relative paths resolve against the launch directory; duplicates, folders,
    // missing files and remote URLs are dropped.
    QCOMPARE(files, QStringList({second, first}));
  }

  void aFileOnAShareIsOpenedByItsPath()
  {
    // As the page has it from playlist(). mpv looks for server/share/… in the folder of the program when it gets such a URL.
    QCOMPARE(LocalMedia::address(QUrl(QStringLiteral("file://nas/%E7%95%AA%E5%89%A7/100%25%20%232.mkv"))),
             QDir::toNativeSeparators(QStringLiteral("//nas/番剧/100% #2.mkv")));
#ifdef Q_OS_WIN
    const QString share = QStringLiteral("\\\\nas\\番剧\\第 1 集 #a.mkv");
    QCOMPARE(LocalMedia::address(QUrl(LocalMedia::playlist({share})[0].toMap()["url"].toString())), share);
#endif
    // Everything else stays the URL it is.
    for (const QString& url : {QStringLiteral("file:///D:/a%20%23b.mkv"), QStringLiteral("https://example.org/a%20b.mkv?x=%26"), QStringLiteral("file:///Volumes/x/%E7%95%AA.mkv")})
      QCOMPARE(LocalMedia::address(QUrl(url)), url);
  }

  void sortsByFolderThenNaturalName()
  {
    const QStringList files = LocalMedia::sorted({QStringLiteral("D:/b/第10集.mkv"), QStringLiteral("D:/a/z.mkv"),
                                                  QStringLiteral("D:/b/第2集.mkv"), QStringLiteral("D:/b/第1集.mkv")});
    QCOMPARE(files, QStringList({QStringLiteral("D:/a/z.mkv"), QStringLiteral("D:/b/第1集.mkv"),
                                 QStringLiteral("D:/b/第2集.mkv"), QStringLiteral("D:/b/第10集.mkv")}));
  }

  void sortsNaturallyInTheCLocale()
  {
    // Shells and CI runners without a locale run in C, where a collator
    // compares code points and would put episode 10 before episode 2.
    const QLocale previous;
    QLocale::setDefault(QLocale::c());
    const auto restore = qScopeGuard([previous] { QLocale::setDefault(previous); });
    QCOMPARE(LocalMedia::sorted({QStringLiteral("ep 10.mkv"), QStringLiteral("ep 2.mkv"), QStringLiteral("ep 1.mkv")}),
             QStringList({QStringLiteral("ep 1.mkv"), QStringLiteral("ep 2.mkv"), QStringLiteral("ep 10.mkv")}));
  }

  void folderListsTheOtherEpisodes()
  {
    QTemporaryDir root;
    QDir dir(root.path());
    dir.mkdir("ep 5.mkv");
    const QString first = touch(dir, QStringLiteral("ep 1.mkv"));
    const QString second = touch(dir, QStringLiteral("ep 2.mp4"));
    const QString tenth = touch(dir, QStringLiteral("ep 10.MKV"));
    const QString opened = touch(dir, QStringLiteral("ep 3.xyz"));
    touch(dir, QStringLiteral("ep 4.txt"));
    // Folders and other files stay out; the opened file stays in whatever it is.
    QCOMPARE(LocalMedia::folderVideos(opened), QStringList({first, second, opened, tenth}));
    QCOMPARE(LocalMedia::folderVideos(second), QStringList({first, second, tenth}));
  }

  void playlistEncodesEveryCharacter()
  {
    QTemporaryDir root;
    const QString path = touch(QDir(root.path()), QStringLiteral("100% #2 [x].mp4"));
    const QVariantList entries = LocalMedia::playlist({path});
    QCOMPARE(entries.size(), 1);
    const QVariantMap entry = entries.first().toMap();
    const QString url = entry.value("url").toString();
    // '#' and '%' would otherwise cut or corrupt the path that mpv opens.
    QVERIFY(url.startsWith("file:///"));
    QVERIFY(url.contains("100%25%20%232"));
    QCOMPARE(QUrl(url).toLocalFile(), QDir::fromNativeSeparators(path));
    QCOMPARE(entry.value("title").toString(), QStringLiteral("100% #2 [x]"));
    QCOMPARE(entry.value("fileName").toString(), QStringLiteral("100% #2 [x].mp4"));
  }

  void dropsTakeVideosOnly()
  {
    QTemporaryDir root;
    QDir dir(root.path());
    const QString one = touch(dir, QStringLiteral("第1集 100%.mkv"));
    const QString two = touch(dir, QStringLiteral("ep 2.MP4"));
    const QString words = touch(dir, QStringLiteral("ep 2.ass"));
    dir.mkdir("folder.mkv");
    const auto url = [](const QString& path) { return QUrl::fromLocalFile(path); };
    QCOMPARE(LocalMedia::droppedVideos({url(one), url(words), url(two), url(one)}), QStringList({one, two}));
    QCOMPARE(LocalMedia::droppedVideos({url(words), url(dir.filePath("folder.mkv")), url(dir.filePath("gone.mkv")),
                                        QUrl("https://example.invalid/a.mkv"), QUrl()}), QStringList());
    QCOMPARE(LocalMedia::droppedVideos({}), QStringList());
    // On a playing video subtitles and danmaku, when there is nothing else among them.
    const QString comments = touch(dir, QStringLiteral("第10集.XML")), more = touch(dir, QStringLiteral("第10集.json"));
    const auto onVideo = [](const QList<QUrl>& urls, bool danmaku = true) {
      const LocalMedia::ForVideo files = LocalMedia::droppedOnVideo(urls, danmaku);
      return QList<QStringList>{files.subtitles, files.danmaku};
    };
    const QList<QStringList> nothing{{}, {}};
    QCOMPARE(onVideo({url(words), url(words)}), QList<QStringList>({{words}, {}}));
    QCOMPARE(onVideo({url(comments), url(words), url(more), url(comments)}), QList<QStringList>({{words}, {comments, more}}));
    QCOMPARE(onVideo({url(comments)}, false), nothing);
    QCOMPARE(onVideo({url(words), url(comments)}, false), nothing);
    QCOMPARE(onVideo({url(words), url(one)}), nothing);
    QCOMPARE(onVideo({QUrl("https://example.com/a.srt")}), nothing);
    QCOMPARE(onVideo({QUrl("https://example.com/a.xml")}), nothing);
    QCOMPARE(onVideo({url(dir.filePath("gone.xml"))}), nothing);
    QCOMPARE(onVideo({}), nothing);
  }

  void dialogOffersVideosFirst()
  {
    const QStringList filters = LocalMedia::dialogFilters();
    QCOMPARE(filters.size(), 2);
    QVERIFY(filters.first().startsWith(QStringLiteral("视频文件 (*.mkv *.mp4 ")));
    QCOMPARE(filters.last(), QStringLiteral("所有文件 (*)"));
    QCOMPARE(LocalMedia::videoExtensions().size(), 24);
  }
};

QTEST_APPLESS_MAIN(TestLocalMedia)
#include "test_local_media.moc"
