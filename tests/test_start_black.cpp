#include <QtTest/QtTest>
#include <QAccessible>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJSValue>
#include <QJsonObject>
#include <QTemporaryDir>
#include <QTcpServer>
#include <QtEndian>
#include <QTcpSocket>
#include <QQmlComponent>
#include <QQmlContext>
#include <QQmlEngine>
#include <QQmlExpression>
#include <QQuickItem>
#include <QQuickWindow>
#include <MpvController>
#include "Paths.h"
#include "core/ProfileManager.h"
#include "settings/SettingsComponent.h"
#include "input/InputComponent.h"
#include "player/PlayerComponent.h"
#include "player/WaitWords.h"
#include "player/WaitingFigure.h"
#ifdef Q_OS_WIN
#include "player/interpolation/windows/RifePreparationOverlay.h"
#endif
#include "player/MpvConfigManager.h"

// A film starts in black (StartCurtain, StartSign, PlayerComponent): the way in, the way out, and that
// nothing of it stays, whatever becomes of the film.
class TestStartBlack : public QObject
{
  Q_OBJECT
  QTemporaryDir profile;
  QString media, other;

  // What the curtain has mpv show: the strength of the black, or -1, and whether there is a sign.
  struct Shown {
    int black = -1;
    bool words = false, spinner = false;
    QList<int> course;
    explicit Shown(StartCurtain* curtain)
    {
      QObject::connect(curtain, &StartCurtain::draw, curtain, [this](const QStringList& command, const QImage& picture) {
        const bool add = command[0] == QLatin1String("overlay-add");
        QVERIFY(add || (command[0] == QLatin1String("overlay-remove") && command.size() == 2 && picture.isNull()));
        QCOMPARE(int(command.size()), add ? (command[1] == QLatin1String("61") ? 12 : 10) : 2);
        if (command[1] == QLatin1String("61"))
        {
          black = add ? command[5].toInt() / 64 : -1;
          course << black;
          // The points themselves are what the number says, or mpv would read past them.
          if (add)
            QCOMPARE(*reinterpret_cast<const quint32*>(command[4].mid(1).toULongLong() + command[5].toULongLong()), quint32(black) << 24);
        }
        else
          (command[1] == QLatin1String("62") ? words : spinner) = add;
        QVERIFY(picture.isNull() || quintptr(picture.constBits()) == command[4].mid(1).toULongLong());
      });
    }
    bool nothing() const { return black < 0 && !words && !spinner; }
  };

  struct Mpv {
    QObject owner;
    MpvController* controller = nullptr;
    PlayerComponent player;
    QList<QPair<bool, int>> pages;     // what the pages were told
    Shown shown{player.m_startCurtain};
    Mpv()
    {
      controller = new MpvController(&owner);
      controller->init();
      player.setMpvController(controller);
      player.setNativeVideoOutput(true);
      player.initializeMpv();
      for (const char* name : {"vo", "ao"})
        controller->setProperty(name, "null");
      controller->setProperty("audio", "no");
      controller->setProperty("force-window", true);     // it stays between two films, as in the client
      QObject::connect(&player, &PlayerComponent::startBlackChanged, &owner, [this](bool black, int ms) { pages.append({black, ms}); });
    }
    ~Mpv()
    {
      mpv_set_wakeup_callback(controller->mpv(), nullptr, nullptr);
      mpv_terminate_destroy(controller->mpv());
    }
    bool load(const QString& url, const QVariantMap& metadata = {})
    {
      return player.load(url, {{"autoplay", true}}, metadata, QVariant(), -1);
    }
    bool over() const { return !player.m_startSign->running() && player.m_startCurtain->gone() && shown.nothing() && (pages.isEmpty() || !pages.last().first); }
  };
  static QVariantMap named(const char* id) { return {{"metadata", QVariantMap{{"Id", id}}}}; }
  QString file() const { return QUrl::fromLocalFile(media).toString(); }

private slots:
  void initTestCase()
  {
    QVERIFY(profile.isValid());
    Paths::setConfigDir(profile.path());
    Paths::setCacheDir(profile.filePath("cache"));
    ProfileManager::Get().setActiveProfile(ProfileManager::createProfile("Black start fixture"));
    QVERIFY(SettingsComponent::Get().componentInitialize());
    SettingsComponent::Get().setValue(SETTINGS_SECTION_VIDEO, "hdr.auto_switch", false);
    SettingsComponent::Get().setValue(SETTINGS_SECTION_VIDEO, "refreshrate.auto_switch", false);
    QVERIFY(InputComponent::Get().componentInitialize());
    QVERIFY(MpvConfigManager::prepare());
    const auto make = [&](const QString& name, int frames) {
      const QString path = profile.filePath(name);
      QFile out(path);
      if (!out.open(QIODevice::WriteOnly))
        return QString();
      out.write("YUV4MPEG2 W64 H36 F25:1 Ip A1:1 C420jpeg\n");
      for (int i = 0; i < frames; ++i)
        out.write(QByteArray("FRAME\n") + QByteArray(64 * 36 * 3 / 2, char(0x80)));
      return path;
    };
    media = make("film.y4m", 500);
    other = make("short.y4m", 15);
    QVERIFY(!media.isEmpty() && !other.isEmpty());
  }

  // Something of a second before it is told, and not more often than it can be read.
  void theSpeedIsTold()
  {
    QCOMPARE(StartSign::speedText(0), QString());
    QCOMPARE(StartSign::speedText(999), QString());
    QCOMPARE(StartSign::speedText(45600), QStringLiteral("45 KB/s"));
    QCOMPARE(StartSign::speedText(1999741), QStringLiteral("2.0 MB/s"));
    StartSign sign;
    const auto speed = [&] { return sign.words().progress; };
    sign.enter(StartSign::Stage::Server);
    sign.readSpeed(382342);
    QCOMPARE(sign.words(), StartWords());
    QTRY_VERIFY_WITH_TIMEOUT(!sign.words().title.isEmpty(), 1000);
    const QString line = sign.words().title;
    QCOMPARE(speed(), QString());
    // mpv's means of two seconds, of which the first one was empty: the server sends two megabytes.
    sign.readSpeed(1385329);
    QCOMPARE(speed(), QStringLiteral("2.0 MB/s"));
    sign.readSpeed(3000000);
    QCOMPARE(speed(), QStringLiteral("2.0 MB/s"));
    QTRY_COMPARE_WITH_TIMEOUT(speed(), QStringLiteral("3.0 MB/s"), 1200);
    // Never 0.0: where nothing comes there is no speed.
    sign.readSpeed(0);
    QTRY_COMPARE_WITH_TIMEOUT(speed(), QString(), 1200);
    QCOMPARE(sign.words().title, line);
    sign.end();
    QCOMPARE(sign.words(), StartWords());
    // mpv tells it while the film plays, too. That is not how fast the next one comes.
    for (int i = 0; i < 3; ++i)
      sign.readSpeed(5000000);
    sign.enter(StartSign::Stage::Server);
    QTRY_VERIFY_WITH_TIMEOUT(!sign.words().title.isEmpty(), 1000);
    QCOMPARE(speed(), QString());
  }

  // Every client says the same, and the file is the one list of it.
  void theWordsAreThoseOfEveryClient()
  {
    QFile file(QStringLiteral(WAIT_WORDS_JSON));
    QVERIFY(file.open(QIODevice::ReadOnly));
    const QJsonObject all = QJsonDocument::fromJson(file.readAll()).object(), soon = all["soon"].toObject(), ways = all["leaveWays"].toObject();
    QCOMPARE(WaitWords::opening(), QVariant(all["opening"].toArray().toVariantList()).toStringList());
    const auto leave = [&](const char* way) { return all["leave"].toString().replace(QStringLiteral("{leave}"), ways[QLatin1String(way)].toString()); };
    QCOMPARE(WaitWords::leavePage(), leave("desktop"));
    QCOMPARE(WaitWords::leaveVideo(), leave("desktopVideo"));
    QCOMPARE(WaitWords::subtitleComes(), all["moving"].toObject()["subtitleLoading"].toString());
    QCOMPARE(WaitWords::compiling(), all["interpolation"].toObject()["compiling"].toString());
    QCOMPARE(WaitWords::engine(), all["interpolation"].toObject()["loading"].toString());
#ifdef Q_OS_WIN
    QCOMPARE(rife::preparationWords(true, 1000).title, WaitWords::compiling());
    QCOMPARE(rife::preparationWords(false, 1000).title, WaitWords::engine());
#endif
    using Stage = StartSign::Stage;
    const QList<std::pair<Stage, const char*>> stages{{Stage::Asked, "asked"}, {Stage::Display, "display"}, {Stage::Server, "server"}, {Stage::LocalFile, "reading"},
                                                      {Stage::Reading, "reading"}, {Stage::Subtitle, "subtitle"}, {Stage::Audio, "audio"}};
    for (const auto& [stage, key] : stages)
      QVERIFY2(!soon[QLatin1String(key)].toString().isEmpty() && StartSign::waitingFor(stage) == soon[QLatin1String(key)].toString(), key);
    QVERIFY(StartSign::waitingFor(Stage::None).isEmpty());
    QCOMPARE(WaitWords::next(), all["moving"].toObject()["next"].toString());
    const auto slow = [&](const char* key) { return all["long"].toObject()[QLatin1String(key)].toString().remove(QStringLiteral("，或者{leave}")); };
    QCOMPARE(StartSign::waitingLong(Stage::Asked, true), slow("server"));
    QCOMPARE(StartSign::waitingLong(Stage::Server, true), slow("file"));
    QCOMPARE(StartSign::waitingLong(Stage::Reading, false), slow("picture"));
    QCOMPARE(StartSign::waitingLong(Stage::Reading, true), slow("pictureDry"));
    QVERIFY(StartSign::waitingLong(Stage::LocalFile, true).isEmpty());
    // One line from the click to the picture, and the next one at the next start.
    StartSign sign;
    int before = -1;
    for (int i = 0; i < 3; ++i)
    {
      sign.enter(Stage::Asked);
      QTRY_VERIFY_WITH_TIMEOUT(!sign.words().title.isEmpty(), 1000);
      const StartWords first = sign.words();
      QCOMPARE(first.title, WaitWords::opening().at(first.opening));
      QVERIFY(before < 0 || first.opening == (before + 1) % WaitWords::opening().size());
      sign.enter(Stage::Server);
      sign.enter(Stage::Reading);
      QCOMPARE(sign.words(), first);
      before = first.opening;
      sign.end();
    }
    // The next episode has its own line and she who runs with it, and takes no turn of the others.
    sign.enter(Stage::Asked, true);
    QTRY_VERIFY_WITH_TIMEOUT(!sign.words().title.isEmpty(), 1000);
    QCOMPARE(sign.words().title, WaitWords::next());
    QCOMPARE(WaitingFigure::name(sign.words().opening), QStringLiteral("run"));
    sign.end();
    sign.enter(Stage::Asked);
    QTRY_VERIFY_WITH_TIMEOUT(!sign.words().title.isEmpty(), 1000);
    QCOMPARE(sign.words().opening, (before + 1) % int(WaitWords::opening().size()));
  }

  // The numbers of both windows are the same, and she never stands still while somebody waits.
  void theFigure()
  {
    QCOMPARE(int(WaitWords::opening().size()), 6);
    for (int i = 0; i < 6; ++i)
      for (const bool second : {false, true})
      {
        const QImage picture = WaitingFigure::picture(i, second, 300);
        QVERIFY2(picture.size() == QSize(300, 300), qPrintable(WaitingFigure::source(i, second)));
        QCOMPARE(picture.pixelColor(0, 0).alpha(), 0);
      }
    QQmlEngine engine;
    QQmlComponent component(&engine, QUrl::fromLocalFile(QStringLiteral(LOADING_SIGN_QML)));
    std::unique_ptr<QObject> sign(component.create());
    QVERIFY2(sign, qPrintable(component.errorString()));
    auto* figure = sign->findChild<QQuickItem*>("startFigure");
    QVERIFY(figure);
    QObject* parent = figure->parentItem();
    for (const int which : {0, WaitingFigure::Run})
      for (const double movement : {1.0, 0.5, 0.0})
      {
        sign->setProperty("movement", movement);
        QMetaObject::invokeMethod(sign.get(), "tell", Q_ARG(QVariant, QVariantMap({{"title", "x"}, {"opening", which}})));
        WaitingFigure::Pose before;
        int same = 0, changes = 0;
        for (int ms = 0; ms < 6400; ms += 33)
        {
          const WaitingFigure::Pose here = WaitingFigure::pose(ms, which, movement);
          QVariant answer;
          QVERIFY(QMetaObject::invokeMethod(figure, "at", Q_RETURN_ARG(QVariant, answer), Q_ARG(QVariant, ms)));
          const QVariantMap there = answer.value<QJSValue>().toVariant().toMap();
          for (const auto& [name, value] : {std::pair{"width", here.width}, {"height", here.height}, {"lean", here.lean}})
            QVERIFY2(std::abs(there[QLatin1String(name)].toDouble() - value) < 1e-9, name);
          QCOMPARE(there["second"].toBool(), here.second);
          QVERIFY(std::abs(here.width - 1) < 0.14 && std::abs(here.height - 1) < 0.18 && std::abs(here.lean) < 0.02);
          same += ms && here.width == before.width && here.lean == before.lean;
          changes += ms && here.second != before.second;
          before = here;
        }
        QCOMPARE(same > 0, movement == 0);
        QCOMPARE(changes, movement == 0 ? 0 : which == WaitingFigure::Run ? 15 : 8);
      }
    // As large in one window as in the other.
    for (const QSizeF& place : {QSizeF(1920, 1080), QSizeF(1280, 720), QSizeF(640, 300), QSizeF(300, 900), QSizeF(3840, 2160)})
    {
      parent->setProperty("width", place.width());
      sign->setProperty("width", place.width());
      sign->setProperty("height", place.height());
      const double unit = sign->property("unit").toDouble(), side = WaitingFigure::side(place, unit);
      QVERIFY2(std::abs(figure->property("side").toDouble() - side) < 0.01, qPrintable(QString::number(side)));
      QVERIFY(side <= 0.4 * place.height() && side <= 0.6 * place.width());
    }
  }

  void theCurtain()
  {
    StartCurtain curtain;
    Shown shown(&curtain);
    const StartWords line{0, WaitWords::opening().first(), {}, {}};
    curtain.setPlace(QSize(1920, 1080), 1.5);
    curtain.setSeen(true);
    // It goes on where the pages are, up to full black.
    curtain.close(200, 100);
    QVERIFY2(shown.black >= 120 && shown.black < 140, qPrintable(QString::number(shown.black)));
    QTRY_COMPARE_WITH_TIMEOUT(shown.black, 255, 1000);
    QVERIFY(!shown.words && !shown.spinner);
    curtain.setSign(line);
    QTRY_VERIFY_WITH_TIMEOUT(shown.words && shown.spinner, 200);
    QVERIFY(std::is_sorted(shown.course.cbegin(), shown.course.cend()));
    // The sign is gone before the picture is there, and at the end mpv has nothing left.
    shown.course.clear();
    curtain.open(400);
    curtain.setSign({});
    QVERIFY(shown.words && shown.black == 255);
    QTRY_VERIFY_WITH_TIMEOUT(!shown.words && !shown.spinner, 300);
    QVERIFY(shown.black > 100);
    QTRY_VERIFY_WITH_TIMEOUT(shown.nothing() && curtain.gone(), 800);
    QVERIFY(std::is_sorted(shown.course.crbegin(), shown.course.crend()));
    QVERIFY(!curtain.m_step.isActive() && !curtain.m_guard.isActive());

    // A picture that comes before full black: from the darkness there is, in a part of the time.
    curtain.close(400);
    QTest::qWait(120);
    const double dark = curtain.darkness();
    QVERIFY(dark > 0.05 && dark < 0.7);
    curtain.open(400);
    QVERIFY(curtain.m_ms <= 400 * dark + 20);
    QTRY_VERIFY_WITH_TIMEOUT(shown.nothing(), 700);

    // Nothing is due in between: it ends by the clock, also when nobody had the time to draw it.
    curtain.close(0);
    QCOMPARE(shown.black, 255);
    curtain.open(400);
    QThread::msleep(500);
    QTRY_VERIFY_WITH_TIMEOUT(shown.nothing(), 50);
    curtain.close(0);
    curtain.open(400);
    curtain.m_step.stop();
    QTRY_VERIFY_WITH_TIMEOUT(shown.nothing(), 1200);

    // The window gets another size after the words have gone, and before that was drawn: they do not stay over the film.
    curtain.close(0);
    curtain.setSign(line);
    QTRY_VERIFY_WITH_TIMEOUT(shown.words, 200);
    QTest::qWait(StartCurtain::SignMs);
    curtain.open(400);
    QThread::msleep(StartCurtain::SignMs + 50);
    curtain.setPlace(QSize(2560, 1440), 2);
    QVERIFY(!shown.words);
    QTRY_VERIFY_WITH_TIMEOUT(shown.nothing(), 700);
    // The next film is chosen while the picture comes: it has said nothing yet.
    curtain.close(0);
    curtain.setSign(line);
    QTest::qWait(StartCurtain::SignMs + 50);
    curtain.open(400);
    QTest::qWait(50);
    QVERIFY(shown.words);
    curtain.close(400);
    curtain.setSign({});
    QVERIFY(!shown.words && !shown.spinner && shown.black > 0);

    // At once.
    curtain.close(0);
    curtain.setSign({0, line.title, QStringLiteral("2.0 MB/s"), WaitWords::server()});
    curtain.drop();
    QVERIFY(shown.nothing() && curtain.gone());
    curtain.close(0);
    curtain.open(0);
    QVERIFY(shown.nothing() && curtain.gone());
  }

  // mpv takes a picture over an HDR film for one of that film: she would glare, in other colours.
  void theFigureOverAnHdrFilm()
  {
    StartCurtain curtain;
    QHash<QString, QImage> pictures;
    QStringList peaks;
    connect(&curtain, &StartCurtain::draw, this, [&](const QStringList& command, const QImage& picture) {
      if (command.first() == QLatin1String("overlay-add") && !picture.isNull())
        pictures.insert(command.at(1), picture.copy());
      else if (command.first() == QLatin1String("overlay-remove"))
        pictures.remove(command.at(1));
      else if (command.first() == QLatin1String("set"))
        peaks << command.at(2);
    });
    // Her apron, the brightest there is, and the words.
    const auto brightest = [](const QImage& picture) {
      int most = 0;
      for (int y = 0; y < picture.height(); ++y)
        for (int x = 0; x < picture.width(); ++x)
          most = qMax(most, qGreen(picture.pixel(x, y)));
      return most;
    };
    curtain.setPlace(QSize(1920, 1080), 1.5);
    curtain.setSeen(true);
    const auto show = [&](const QString& transfer) {
      curtain.close(0);
      curtain.setSign({0, WaitWords::opening().first(), {}, {}});
      curtain.setTransfer(transfer);
      QTest::qWait(StartCurtain::SignMs + 60);
      return std::pair{brightest(pictures.value(QStringLiteral("63"))), brightest(pictures.value(QStringLiteral("62")))};
    };
    curtain.setImagePeak(QStringLiteral("1000"));
    const auto [bare, words] = show({});
    QVERIFY(bare > 240 && words > 200);
    // The codes that PQ and HLG have for white at 203 nits.
    for (const auto& [transfer, white] : {std::pair{QStringLiteral("pq"), 148}, std::pair{QStringLiteral("hlg"), 191}})
    {
      peaks.clear();
      const auto [figure, line] = show(transfer);
      QVERIFY2(figure <= white && figure > white - 12, qPrintable(QString::number(figure)));
      QVERIFY2(line <= white && line > white - 30, qPrintable(QString::number(line)));
      QCOMPARE(peaks, white == 148 ? QStringList{QStringLiteral("203")} : QStringList());
      // The film is over, and its last picture is still in the window.
      const auto [last, lastLine] = show({});
      QVERIFY2(last <= white && last > white - 12 && lastLine == line, qPrintable(QString::number(last)));
      // The next one has other colours: nothing stands there while they change, and then she is back in them.
      curtain.setComing(QStringLiteral("bt.1886"));
      QVERIFY(!pictures.contains(QStringLiteral("63")) && !pictures.contains(QStringLiteral("62")));
      QTest::qWait(60);
      QVERIFY(pictures.isEmpty());
      // Her two pictures are not equally bright.
      const int back = show(QStringLiteral("bt.1886")).first;
      QVERIFY2(qAbs(back - bare) < 12, qPrintable(QString::number(back)));
      curtain.setComing(QStringLiteral("srgb"));
      QVERIFY(pictures.contains(QStringLiteral("63")));
      curtain.drop();
      QCOMPARE(peaks, white == 148 ? QStringList({QStringLiteral("203"), QStringLiteral("1000")}) : QStringList());
    }
    // As bright as in the pages, on a screen whose white has 416 nits.
    curtain.setImagePeak(QStringLiteral("sdr"));
    curtain.setTransfer(QStringLiteral("pq"), 416);
    peaks.clear();
    curtain.close(0);
    curtain.setSign({0, WaitWords::opening().first(), {}, {}});
    QTest::qWait(StartCurtain::SignMs + 60);
    const int figure = brightest(pictures.value(QStringLiteral("63")));
    QVERIFY2(figure > 155 && figure < 169, qPrintable(QString::number(figure)));
    curtain.setImagePeak(QStringLiteral("416"));
    curtain.drop();
    QCOMPARE(peaks, QStringList({QStringLiteral("416"), QStringLiteral("1000")}));
  }

  // Over the pages. A window that nobody sees draws nothing, and the animation of the render thread never ends there.
  void thePages()
  {
    QQmlEngine engine;
    QQmlComponent component(&engine, QUrl::fromLocalFile(QStringLiteral(LOADING_SIGN_QML)));
    std::unique_ptr<QObject> made(component.create());
    QVERIFY2(made, qPrintable(component.errorString()));
    auto* sign = qobject_cast<QQuickItem*>(made.get());
    QQuickWindow window;
    window.resize(1280, 720);
    sign->setParentItem(window.contentItem());
    sign->setSize(QSizeF(1280, 720));
    const auto* black = sign->findChild<QQuickItem*>("startBlack");
    QVERIFY(black && !black->isVisible() && !sign->isVisible());
    // What takes the keyboard is there by then (onStartWaitsChanged in webview.qml).
    QQmlExpression look(qmlContext(sign), sign, QStringLiteral("startingChanged.connect(function() { if (starting) objectName = visible ? 'there' : 'nowhere' })"));
    look.evaluate();
    QVERIFY2(!look.hasError(), qPrintable(look.error().toString()));
    const auto start = [&](bool on, int ms) { QMetaObject::invokeMethod(sign, "start", Q_ARG(QVariant, on), Q_ARG(QVariant, ms)); };
    const auto cover = [&](bool film, int ms) { QMetaObject::invokeMethod(sign, "cover", Q_ARG(QVariant, film), Q_ARG(QVariant, ms)); };
    start(true, 100);
    QVERIFY(black->isVisible());
    QCOMPARE(sign->objectName(), QStringLiteral("there"));
    QTRY_COMPARE_WITH_TIMEOUT(black->opacity(), 1.0, 700);
    // The film covers the pages: they stay black under it, and come back at its end.
    cover(true, 0);
    start(false, 100);
    QTest::qWait(500);
    QCOMPARE(black->opacity(), 1.0);
    cover(false, 100);
    QTRY_VERIFY_WITH_TIMEOUT(!black->isVisible() && black->opacity() == 0, 700);
    // Without movement there is nothing to wait for; and turned back half way it goes on from there.
    start(true, 0);
    QCOMPARE(black->opacity(), 1.0);
    start(false, 0);
    QVERIFY(!black->isVisible());

    window.show();
    QVERIFY(QTest::qWaitForWindowExposed(&window));
    start(true, 100);
    const auto tell = [&](const QVariantMap& said) { QMetaObject::invokeMethod(sign, "tell", Q_ARG(QVariant, said)); };
    QVariantMap said{{"title", WaitWords::opening().first()}, {"progress", ""}, {"detail", ""}, {"leave", WaitWords::leavePage()}, {"opening", 0}};
    tell(said);
    QTRY_COMPARE_WITH_TIMEOUT(black->opacity(), 1.0, 700);
    // She stands where the spinner was. When she is to stand still, a small one turns beside the line; without her
    // picture it is there as it ever was.
    auto* figure = sign->findChild<QQuickItem*>("startFigure");
    auto* spinner = sign->findChild<QQuickItem*>("startSpinner");
    QTRY_VERIFY_WITH_TIMEOUT(figure->isVisible() && !spinner->isVisible(), 1000);
    const QVariant first = figure->property("pose");
    QTRY_VERIFY_WITH_TIMEOUT(figure->property("pose").value<QJSValue>().property("width").toNumber() != first.value<QJSValue>().property("width").toNumber(), 500);
    sign->setProperty("movement", 0);
    QVERIFY(figure->isVisible() && spinner->isVisible() && spinner->scale() < 0.5 && spinner->x() < 600);
    const QString art = sign->property("art").toString();
    sign->setProperty("art", "qrc:/nowhere/");
    QTRY_VERIFY_WITH_TIMEOUT(!figure->isVisible() && spinner->isVisible() && spinner->scale() == 1, 1000);
    sign->setProperty("art", art);
    sign->setProperty("movement", 1);
    QTRY_VERIFY_WITH_TIMEOUT(figure->isVisible() && !spinner->isVisible(), 1000);
    // The speed and what is waited for come into places that were kept for them.
    const auto lines = sign->findChild<QQuickItem*>("startLines")->childItems();
    const auto places = [&] { QList<QPointF> all; for (const auto* item : lines) all << item->position(); return all; };
    QTRY_VERIFY_WITH_TIMEOUT(places().last().y() > 60, 500);
    const QList<QPointF> kept = places();
    said["progress"] = QStringLiteral("2.0 MB/s");
    said["detail"] = WaitWords::display();
    tell(said);
    QTest::qWait(50);
    QCOMPARE(places(), kept);
    QStringList read;
    for (const auto* item : lines)
      if (const QString text = item->property("text").toString(); !text.isEmpty())
        read << text;
    QCOMPARE(read, QStringList({WaitWords::opening().first(), QStringLiteral("2.0 MB/s"), WaitWords::display(), WaitWords::leavePage()}));
    QFile table(QStringLiteral(WAIT_WORDS_JSON));
    QVERIFY(table.open(QIODevice::ReadOnly));
    const QAccessibleInterface* heard = QAccessible::queryAccessibleInterface(sign);
    QVERIFY(heard);
    QCOMPARE(heard->text(QAccessible::Name), QJsonDocument::fromJson(table.readAll()).object()["openingLabel"].toString());
    QCOMPARE(heard->text(QAccessible::Description), WaitWords::display());
    // What is pressed is not for the page beneath: the ways back lead out, the rest nowhere.
    QSignalSpy leave(sign, SIGNAL(leave()));
    sign->forceActiveFocus();
    for (const Qt::Key key : {Qt::Key_Return, Qt::Key_Escape, Qt::Key_Backspace, Qt::Key_Left})
      QTest::keyClick(&window, key);
    QCOMPARE(int(leave.count()), 2);
    QTest::mouseClick(&window, Qt::LeftButton, {}, {600, 300});
    QTest::mouseClick(&window, Qt::BackButton, {}, {600, 300});
    QCOMPARE(int(leave.count()), 3);
    start(false, 100);
    QTRY_VERIFY_WITH_TIMEOUT(!sign->isVisible(), 700);
  }

  // Into the black, out of it with the picture; the next film in the same window; another quality without.
  void aFilmBeginsInBlack()
  {
    Mpv mpv;
    QVERIFY(mpv.load(file(), named("1")));
    QCOMPARE(int(mpv.pages.size()), 1);
    QVERIFY(mpv.pages[0].first && mpv.player.m_startCurtain->closed());
    QCOMPARE(mpv.pages[0].second, mpv.player.startMs(350));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 700);
    QCOMPARE(int(mpv.pages.size()), 2);
    QVERIFY(mpv.player.m_curtainPictures.isEmpty());
    QVERIFY(!mpv.shown.course.isEmpty());

    mpv.shown.course.clear();
    QVERIFY(mpv.load(file(), named("1")));
    QVERIFY(mpv.player.m_startSign->running() && !mpv.player.m_startBlack);
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_startSign->running(), 3000);
    QVERIFY(mpv.shown.course.isEmpty());
    QCOMPARE(int(mpv.pages.size()), 2);

    QVERIFY(mpv.load(file(), named("2")));
    QVERIFY(mpv.player.m_startCurtain->closed() && mpv.pages.last().first);
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 3000);
    QVERIFY(!mpv.shown.course.isEmpty());

    // Not for what plays behind a page, nor for a song.
    mpv.player.stop();
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    const int told = int(mpv.pages.size());
    QVERIFY(mpv.load(file(), {{"background", true}}));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    mpv.player.stop();
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    // Nor at its end: the page is being read.
    QVERIFY(mpv.load(QUrl::fromLocalFile(other).toString(), {{"background", true}}));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    QCOMPARE(int(mpv.pages.size()), told);
    // A film chosen while that plays starts at the click, and what the page begins and ends meanwhile lets no light in.
    QVERIFY(mpv.load(file(), {{"background", true}}));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    mpv.player.expectPlayback(true);
    QVERIFY(int(mpv.pages.size()) == told + 1 && mpv.pages.last().first);
    QVERIFY(mpv.load(QUrl::fromLocalFile(other).toString(), {{"background", true}}));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    mpv.player.stop();
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    QTest::qWait(50);
    QCOMPARE(int(mpv.pages.size()), told + 1);
    QVERIFY(mpv.load(file(), named("3")));
    QCOMPARE(int(mpv.pages.size()), told + 1);
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 3000);
  }

  // The page asked for it: black from there on, and the way back is open at every moment.
  void theViewerLeaves()
  {
    QTcpServer server;     // takes the call and says nothing
    QVERIFY(server.listen(QHostAddress::LocalHost));
    const QString silent = QStringLiteral("http://127.0.0.1:%1/film.y4m").arg(server.serverPort());
    Mpv mpv;
    QSignalSpy left(&mpv.player, &PlayerComponent::startLeft), canceled(&mpv.player, &PlayerComponent::canceled);
    QVERIFY(!mpv.player.leaveStart());
    mpv.player.expectPlayback(true);
    QCOMPARE(int(mpv.pages.size()), 1);
    QVERIFY(mpv.pages[0].first);
    QVERIFY(mpv.player.leaveStart());
    QCOMPARE(int(left.count()), 1);
    QVERIFY(mpv.over());
    QVERIFY(!mpv.player.leaveStart());

    // Of what comes to nothing the page speaks itself.
    mpv.player.expectPlayback(true);
    mpv.player.expectPlayback(false);
    QVERIFY(mpv.over());
    QCOMPARE(int(left.count()), 1);

    // mpv goes on from the darkness of the page.
    mpv.player.expectPlayback(true);
    QTest::qWait(450);
    QVERIFY(mpv.shown.nothing());
    QVERIFY(mpv.load(silent));
    QCOMPARE(mpv.shown.black, 255);
    QTest::qWait(300);
    QVERIFY(mpv.player.leaveStart());
    QVERIFY(mpv.over());
    QCOMPARE(int(left.count()), 1);
    QTRY_COMPARE_WITH_TIMEOUT(int(canceled.count()), 1, 3000);
    QVERIFY(mpv.over());
  }

  void nothingStaysOfTheBlack()
  {
    Mpv mpv;
    // A film that cannot be read.
    QSignalSpy failed(&mpv.player, &PlayerComponent::error);
    QVERIFY(mpv.load(QUrl::fromLocalFile(profile.filePath("none.y4m")).toString()));
    QVERIFY(mpv.player.m_startBlack);
    QTRY_VERIFY_WITH_TIMEOUT(failed.count() >= 1, 5000);
    QVERIFY(mpv.over());

    // One that ran to its end leaves the pages dark for a moment: the next one may follow at once.
    QVERIFY(mpv.load(QUrl::fromLocalFile(other).toString(), named("3")));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    QVERIFY(mpv.pages.last().first && mpv.player.m_startLinger.isActive());
    mpv.player.expectPlayback(true);
    QVERIFY(!mpv.player.m_startLinger.isActive());
    QVERIFY(mpv.load(QUrl::fromLocalFile(other).toString(), named("4")));
    QCOMPARE(mpv.shown.black, 255);
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 600);

    // The film plays, and nobody said that its picture is there.
    QVERIFY(mpv.load(file(), named("5")));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 3000);
    mpv.player.beginStart(true, StartSign::Stage::Reading);
    mpv.player.m_startSignLoaded = true;
    mpv.player.m_pictureOut = false;
    mpv.player.closeCurtain();
    QVERIFY(!mpv.over());
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 3000);
    // It opened on a film, and not as over one that came to nothing.
    QCOMPARE(mpv.pages.last().second, mpv.player.startMs(400));

    // A film that is stopped before its picture, and one that takes the place of another before that.
    QVERIFY(mpv.load(file(), named("6")));
    mpv.player.stop();
    QVERIFY(mpv.over());
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    QVERIFY(mpv.over());
    QVERIFY(mpv.load(file(), named("7")));
    QVERIFY(mpv.load(file(), named("8")));
    // On the Mac a film waits until the window of the last one is gone.
    QTRY_COMPARE_WITH_TIMEOUT(mpv.player.m_mediaId, QStringLiteral("8"), 3000);
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 3000);
  }

  // Frame generation from the settings goes in while the film stands at its first picture, and that is in the black.
  void frameGenerationComesInTheBlack()
  {
#ifdef Q_OS_WIN
    QFile film(media);
    QVERIFY(film.open(QIODevice::ReadOnly));
    QByteArray content = film.readAll();
    QTcpServer server;     // answers after half a second
    QVERIFY(server.listen(QHostAddress::LocalHost));
    connect(&server, &QTcpServer::newConnection, this, [&] {
      QTcpSocket* socket = server.nextPendingConnection();
      connect(socket, &QTcpSocket::disconnected, socket, &QObject::deleteLater);
      QTimer::singleShot(500, socket, [socket, content] {
        socket->write("HTTP/1.1 200 OK\r\nContent-Type: video/x-yuv4mpeg\r\nContent-Length: " + QByteArray::number(content.size()) + "\r\nConnection: close\r\n\r\n" + content);
      });
    });
    const QString url = QStringLiteral("http://127.0.0.1:%1/film.y4m").arg(server.serverPort());
    Mpv mpv;
    using Start = PlayerComponent::VfgStart;
    int number = 0;
    // As beginInterpolationItem() does where the filter's files are and its setting is on.
    const auto begin = [&] {
      if (!mpv.load(url, named(QByteArray::number(++number).constData())) ||
          !QTest::qWaitFor([&] { return mpv.player.m_startSignLoaded; }, 400)) return false;
      QTest::qWait(150);     // the hook before the file has gone by, the server is still silent
      mpv.player.m_rifeStartup.begin(true, false, mpv.player.m_rifeClock.elapsed());
      mpv.controller->setProperty("pause", true);
      mpv.player.m_vfgStart = Start::Sent;
      mpv.player.m_vfgStartSince = -1;
      mpv.player.m_vfgStartPending = false;
      mpv.player.m_proVfgMode = 1;
      if (!QTest::qWaitFor([&] { return mpv.player.m_pictureOut; }, 4000)) return false;
      QTest::qWait(400);
      return mpv.player.m_startBlack && mpv.shown.black == 255 && mpv.player.m_startWords.detail == WaitWords::engine() && mpv.controller->getProperty("pause").toBool();
    };
    const auto plays = [&] { return mpv.over() && !mpv.player.m_rifeStartup.waiting() && !mpv.controller->getProperty("pause").toBool(); };
    // mpv has taken it in and shows the picture again.
    QVERIFY(begin());
    mpv.player.m_vfgStart = Start::Taken;
    mpv.controller->command(QStringList{"seek", "0", "absolute+exact"});
    QTRY_VERIFY_WITH_TIMEOUT(plays(), 1500);
    // It does not run.
    QVERIFY(begin());
    mpv.player.vfgFailed(QStringLiteral("no"));
    QTRY_VERIFY_WITH_TIMEOUT(plays(), 1500);
    // The viewer does not wait for it.
    QVERIFY(begin());
    QVERIFY(mpv.player.leaveStart());
    QVERIFY(mpv.over());
    QTRY_VERIFY_WITH_TIMEOUT(!mpv.player.m_inPlayback, 3000);
    // Nothing is heard of it.
    QVERIFY(begin());
    QTRY_VERIFY_WITH_TIMEOUT(plays(), 4500);
    // Sound without a picture is not held for it: it plays long before the three seconds are over.
    const auto number32 = [](quint32 value) { QByteArray out(4, 0); qToLittleEndian(value, out.data()); return out; };
    const quint32 bytes = 8000 * 10;
    content = "RIFF" + number32(36 + bytes) + "WAVEfmt " + number32(16) + QByteArray("\x01\x00\x01\x00", 4) + number32(8000) + number32(8000) +
              QByteArray("\x01\x00\x08\x00", 4) + "data" + number32(bytes) + QByteArray(bytes, char(0x80));
    QVERIFY(mpv.player.load(url, {{"autoplay", true}}, named(QByteArray::number(++number).constData()), 1, -1));
    QVERIFY(QTest::qWaitFor([&] { return mpv.player.m_startSignLoaded; }, 400));
    QTest::qWait(150);
    mpv.player.m_rifeStartup.begin(true, false, mpv.player.m_rifeClock.elapsed());
    mpv.controller->setProperty("pause", true);
    mpv.player.m_vfgStart = Start::Awaited;
    mpv.player.m_vfgStartSince = -1;
    mpv.player.m_vfgStartPending = true;
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_nativeVideoReady, 4000);
    // (The player pauses by itself where the sound goes to "null", as it does here.)
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over() && !mpv.player.m_rifeStartup.waiting(), 1500);
    QVERIFY(mpv.player.playsNoPicture());
    // A song says so before it is opened, and mpv gives that back as a boolean.
    QVERIFY(mpv.player.load(url, {{"autoplay", true}}, {{"type", "music"}}, 1, -1));
    QTest::qWait(200);
    QVERIFY(!mpv.player.m_nativeVideoReady && mpv.player.playsNoPicture());
    mpv.controller->setProperty("vid", "auto");
    QVERIFY(!mpv.player.playsNoPicture());
#else
    QSKIP("NVIDIA frame generation is for Windows");
#endif
  }

  // With 动态效果 off everything takes a tenth of a second at most.
  void withoutMovement()
  {
    Mpv mpv;
    mpv.player.setStartLook(1.5, true);
    QCOMPARE(mpv.player.startMs(350), 100);
    QVERIFY(mpv.load(file(), named("1")));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.over(), 3000);
    for (const auto& [black, ms] : std::as_const(mpv.pages))
      QVERIFY(ms <= 100);
    mpv.player.setStartLook(1.5, false);
    SettingsComponent::Get().setValue("appearance", "motion", "off");
    QCOMPARE(mpv.player.startMs(400), 100);
    SettingsComponent::Get().setValue("appearance", "motion", "calm");
    QCOMPARE(mpv.player.startMs(400), StartCurtain::systemKeepsStill() ? 100 : 400);
  }

  // The answer about a subtitle of a film that was replaced says nothing of the one after it.
  void aLateSubtitleOfTheFilmBefore()
  {
    Mpv mpv;
    mpv.player.beginStart(true, StartSign::Stage::Server);
    mpv.player.m_startSignLoaded = false;     // the next film was asked for, and mpv has not begun with it
    bool resumed = false;
    mpv.player.m_preloadedResume = [&] { resumed = true; };
    mpv.player.resumePreloadedHook();
    QVERIFY(resumed);
    QCOMPARE(mpv.player.m_startSign->stage(), StartSign::Stage::Server);
    mpv.player.m_startSignLoaded = true;
    mpv.player.m_preloadedResume = [] {};
    mpv.player.resumePreloadedHook();
    QCOMPARE(mpv.player.m_startSign->stage(), StartSign::Stage::Reading);
    // Nor of one that the viewer has left: nothing would end that start any more.
    mpv.player.m_startSign->end();
    mpv.player.m_preloadedResume = [] {};
    mpv.player.resumePreloadedHook();
    QVERIFY(mpv.over());
  }

  // Several files put in the list at once: each has its own size and name when its turn comes.
  void filesInARowKeepTheirOwn()
  {
#ifdef Q_OS_WIN
    Mpv mpv;
    const auto sized = [](int width, int height) { return QVariantMap{{"localPlayback", true}, {"videoWidth", width}, {"videoHeight", height}}; };
    const QString first = file(), second = QUrl::fromLocalFile(other).toString();
    QVERIFY(mpv.player.loadMedia(first, {{"autoplay", true}}, sized(3840, 2160), {}, {}, QStringLiteral("append-play")));
    QVERIFY(mpv.player.loadMedia(second, {{"autoplay", true}}, sized(1280, 720), {}, {}, QStringLiteral("append-play")));
    QTRY_VERIFY_WITH_TIMEOUT(mpv.player.m_pictureOut, 3000);
    QCOMPARE(mpv.player.m_mediaSize, QSize(3840, 2160));
    QCOMPARE(mpv.player.m_mediaId, first);
    mpv.controller->command(QStringList{"playlist-next"});
    QTRY_COMPARE_WITH_TIMEOUT(mpv.player.m_mediaId, second, 3000);
    QCOMPARE(mpv.player.m_mediaSize, QSize(1280, 720));
#else
    QSKIP("What mpv is to open is kept for every entry on Windows only");
#endif
  }
};

QTEST_MAIN(TestStartBlack)
#include "test_start_black.moc"
