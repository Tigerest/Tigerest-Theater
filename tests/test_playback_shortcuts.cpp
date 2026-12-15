#include <QtTest/QtTest>

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>

#include "../src/player/PlaybackShortcuts.h"

class TestPlaybackShortcuts : public QObject
{
  Q_OBJECT

private slots:
  void normalizesLikeTheEditor();
  void catalogDefaultsAreCanonicalAndUnique();
  void defaultsMapEveryKey();
  void listedActionTakesItsKeys();
  void removedDefaultKeyIsIgnored();
  void reservedAndInvalidKeysAreDropped();
  void unreadableSettingMeansDefaults();
  void unavailableScriptsAreLeftOut();
  void shiftedLetterIsBoundInBothSpellings();
  void describeReportsChoices();
  void seekStepsFollowTheUser();
  void badSeekStepsKeepTheDefault();
  void customFileKeysComeLastAndWin();
  void customFileLeavesOutWhatItCannotBind();
  void customTemplateBindsNothing();
};

namespace
{
QStringList sectionLines(const QString& json, const PlaybackShortcuts::Features& features = {},
                         const QList<PlaybackShortcuts::CustomBinding>& custom = {})
{
  return PlaybackShortcuts::sectionContents(json, features, custom).split('\n', Qt::SkipEmptyParts);
}

QStringList linesFor(const QStringList& lines, const QString& key)
{
  QStringList result;
  for (const QString& line : lines)
    if (line.startsWith(key + ' '))
      result << line;
  return result;
}

QString user(const QJsonObject& actions)
{
  return QString::fromUtf8(QJsonDocument(QJsonObject{{"version", 1}, {"actions", actions}}).toJson(QJsonDocument::Compact));
}
}

void TestPlaybackShortcuts::normalizesLikeTheEditor()
{
  QFile file(QStringLiteral(SOURCE_ROOT "/tests/fixtures/shortcut_keys.json"));
  QVERIFY(file.open(QIODevice::ReadOnly));
  const QJsonArray cases = QJsonDocument::fromJson(file.readAll()).object().value("cases").toArray();
  QVERIFY(cases.size() > 30);
  for (const QJsonValue& entry : cases)
  {
    const QJsonArray pair = entry.toArray();
    QCOMPARE(PlaybackShortcuts::normalizeKey(pair.at(0).toString()), pair.at(1).toString());
  }
}

void TestPlaybackShortcuts::catalogDefaultsAreCanonicalAndUnique()
{
  QSet<QString> ids, keys, groups;
  for (const auto& group : PlaybackShortcuts::groups())
    groups.insert(group.first);
  for (const PlaybackShortcuts::Action& action : PlaybackShortcuts::actions())
  {
    QVERIFY2(!ids.contains(action.id), qPrintable(action.id));
    ids.insert(action.id);
    QVERIFY2(groups.contains(action.group), qPrintable(action.id));
    QVERIFY(!action.title.isEmpty());
    QVERIFY(!action.command.isEmpty());
    for (const QString& key : action.defaults)
    {
      QCOMPARE(PlaybackShortcuts::normalizeKey(key), key);
      QVERIFY2(!keys.contains(key), qPrintable(key));
      QVERIFY(!PlaybackShortcuts::isReserved(key));
      keys.insert(key);
    }
  }
  QVERIFY(PlaybackShortcuts::action(QStringLiteral("pause")));
  QVERIFY(!PlaybackShortcuts::action(QStringLiteral("no-such-action")));
}

void TestPlaybackShortcuts::defaultsMapEveryKey()
{
  const QHash<QString, QString> map = PlaybackShortcuts::keyMap(QString());
  QCOMPARE(map.value("SPACE"), QStringLiteral("pause"));
  QCOMPARE(map.value("p"), QStringLiteral("pause"));
  QCOMPARE(map.value("ESC"), QStringLiteral("stop"));
  QCOMPARE(map.value("F11"), QStringLiteral("fullscreen"));
  QCOMPARE(map.value("Ctrl+j"), QStringLiteral("stats"));
  QCOMPARE(map.value("Ctrl+J"), QStringLiteral("stats-frames"));
  QCOMPARE(map.value("Alt+2"), QStringLiteral("quality-liveaction"));
  QCOMPARE(map.value("SHARP"), QStringLiteral("audio-next"));
  QVERIFY(!map.contains("Alt+F4"));

  const QStringList lines = sectionLines(QString());
  QCOMPARE(lines.first(), QStringLiteral("# Tigerest Theater playback shortcuts"));
  QVERIFY(lines.contains("SPACE cycle pause"));
  QVERIFY(lines.contains("RIGHT seek 5"));
  QVERIFY(lines.contains("Alt+1 script-message tigerest-apply-profile tigerest-default"));
  QVERIFY(lines.contains("F2 script-message tigerest-pro-toggle"));
  for (const QString& line : lines)
    QVERIFY2(!line.endsWith(" ignore"), qPrintable(line));
}

void TestPlaybackShortcuts::listedActionTakesItsKeys()
{
  const QString json = user({{"mute", QJsonArray{"space", "m"}}});
  const QHash<QString, QStringList> bound = PlaybackShortcuts::effective(json);
  QCOMPARE(bound.value("mute"), QStringList({"SPACE", "m"}));
  QCOMPARE(bound.value("pause"), QStringList({"p"}));
  QCOMPARE(PlaybackShortcuts::keyMap(json).value("SPACE"), QStringLiteral("mute"));

  const QStringList lines = sectionLines(json);
  QVERIFY(lines.contains("SPACE cycle mute"));
  QVERIFY(lines.contains("p cycle pause"));
  QVERIFY(!lines.contains("SPACE cycle pause"));
  QVERIFY(!lines.contains("SPACE ignore"));

  // Two listed actions with the same key: the first in the catalog keeps it.
  const QString twice = user({{"mute", QJsonArray{"k"}}, {"pause", QJsonArray{"k"}}});
  QCOMPARE(PlaybackShortcuts::keyMap(twice).value("k"), QStringLiteral("pause"));
  QVERIFY(PlaybackShortcuts::effective(twice).value("mute").isEmpty());
}

void TestPlaybackShortcuts::removedDefaultKeyIsIgnored()
{
  const QString json = user({{"pause", QJsonArray{"p"}}, {"stop", QJsonArray()}});
  const QStringList lines = sectionLines(json);
  QVERIFY(lines.contains("SPACE ignore"));
  QVERIFY(lines.contains("ESC ignore"));
  QVERIFY(lines.contains("q ignore"));
  QVERIFY(!lines.contains("ESC stop"));
  QVERIFY(!PlaybackShortcuts::keyMap(json).contains("SPACE"));
  QVERIFY(!PlaybackShortcuts::keyMap(json).contains("ESC"));

  // Nothing bound at all still leaves a section mpv keeps.
  QJsonObject none;
  for (const PlaybackShortcuts::Action& action : PlaybackShortcuts::actions())
    none.insert(action.id, QJsonArray());
  const QStringList empty = sectionLines(user(none));
  QCOMPARE(empty.first(), QStringLiteral("# Tigerest Theater playback shortcuts"));
  QVERIFY(empty.contains("F11 ignore"));
  for (const QString& line : empty.mid(1))
    QVERIFY2(line.endsWith(" ignore"), qPrintable(line));
}

void TestPlaybackShortcuts::reservedAndInvalidKeysAreDropped()
{
  const QString json = user({{"mute", QJsonArray{"Alt+F4", "not a key", "MBTN_LEFT", 5, "m", "M", "m"}},
                             {"unknown-action", QJsonArray{"k"}}});
  const QHash<QString, QStringList> chosen = PlaybackShortcuts::parseUser(json);
  QCOMPARE(chosen.value("mute"), QStringList({"m", "M"}));
  QVERIFY(!chosen.contains("unknown-action"));
  QVERIFY(!PlaybackShortcuts::keyMap(json).contains("k"));
  QVERIFY(!PlaybackShortcuts::sectionContents(json, {}).contains(QStringLiteral("Alt+F4")));
}

void TestPlaybackShortcuts::unreadableSettingMeansDefaults()
{
  const QHash<QString, QString> defaults = PlaybackShortcuts::keyMap(QString());
  QVERIFY(PlaybackShortcuts::keyMap(QStringLiteral("{broken")) == defaults);
  QVERIFY(PlaybackShortcuts::keyMap(QStringLiteral("[1,2]")) == defaults);
  QVERIFY(PlaybackShortcuts::keyMap(QStringLiteral("{\"actions\":{\"pause\":\"SPACE\"}}")) == defaults);
}

void TestPlaybackShortcuts::unavailableScriptsAreLeftOut()
{
  PlaybackShortcuts::Features features;
  features.uosc = false;
  features.danmaku = false;
  const QString section = PlaybackShortcuts::sectionContents(QString(), features);
  QVERIFY(!section.contains("uosc/"));
  QVERIFY(!section.contains("uosc_danmaku/"));
  QVERIFY(!section.contains("tigerest-pro-toggle"));
  // Their keys are neither bound nor ignored: whatever else binds them stays.
  QVERIFY(!section.contains("\nj "));
  QVERIFY(section.contains("SPACE cycle pause"));

  const QVariantList actions = PlaybackShortcuts::describe(QString(), features).value("actions").toList();
  for (const QVariant& value : actions)
  {
    const QVariantMap action = value.toMap();
    const bool needsScript = !action.value("requires").toString().isEmpty();
    QCOMPARE(action.value("available").toBool(), !needsScript);
  }
}

void TestPlaybackShortcuts::shiftedLetterIsBoundInBothSpellings()
{
  const QStringList lines = sectionLines(QString());
  QVERIFY(lines.contains("Ctrl+J script-binding stats/display-page-2"));
  QVERIFY(lines.contains("Ctrl+Shift+j script-binding stats/display-page-2"));
  QVERIFY(lines.contains("Ctrl+j script-binding stats/display-stats-toggle"));
  // A capital without another modifier is one key in mpv.
  QVERIFY(lines.contains("S screenshot video"));
  QVERIFY(!lines.contains("Shift+s screenshot video"));
}

void TestPlaybackShortcuts::describeReportsChoices()
{
  const QString json = user({{"mute", QJsonArray{"SPACE"}}});
  const QVariantMap state = PlaybackShortcuts::describe(json, {});
  QCOMPARE(state.value("groups").toList().size(), PlaybackShortcuts::groups().size());
  QCOMPARE(state.value("reserved").toStringList(), QStringList({"Alt+F4"}));
  const QVariantList actions = state.value("actions").toList();
  QCOMPARE(actions.size(), PlaybackShortcuts::actions().size());
  bool sawMute = false, sawPause = false;
  for (const QVariant& value : actions)
  {
    const QVariantMap action = value.toMap();
    if (action.value("id") == "mute")
    {
      sawMute = true;
      QVERIFY(action.value("custom").toBool());
      QCOMPARE(action.value("keys").toStringList(), QStringList({"SPACE"}));
      QCOMPARE(action.value("defaults").toStringList(), QStringList({"m"}));
    }
    if (action.value("id") == "pause")
    {
      sawPause = true;
      QVERIFY(!action.value("custom").toBool());
      QCOMPARE(action.value("keys").toStringList(), QStringList({"p"}));
      QCOMPARE(action.value("title").toString(), QStringLiteral("暂停 / 继续"));
    }
  }
  QVERIFY(sawMute && sawPause);
}

void TestPlaybackShortcuts::seekStepsFollowTheUser()
{
  // The defaults are the commands the player always had.
  const QStringList defaults = sectionLines(QString());
  for (const char* line : {"LEFT seek -5", "RIGHT seek 5", "Shift+LEFT no-osd seek -1 exact", "Shift+RIGHT no-osd seek 1 exact"})
    QVERIFY2(defaults.contains(QString::fromLatin1(line)), line);

  const QString json = QStringLiteral(R"({"version":1,"actions":{"seek-forward-long":["k"]},"seek":{
    "seek-forward":{"seconds":2,"exact":false},"seek-back":{"seconds":3,"exact":true},
    "seek-back-exact":{"seconds":0.5},"seek-forward-long":{"seconds":85.04,"exact":true},"mute":{"seconds":4}}})");
  const QStringList lines = sectionLines(json);
  QVERIFY(lines.contains("RIGHT seek 2"));
  QVERIFY(lines.contains("LEFT seek -3 exact"));
  QVERIFY(lines.contains("Shift+LEFT no-osd seek -0.5 exact"));
  QVERIFY(lines.contains("Shift+RIGHT no-osd seek 1 exact"));
  QVERIFY(lines.contains("k seek 85 exact"));
  QVERIFY(lines.contains("m cycle mute"));
  // Only the step changed, so the keys are still the defaults.
  QVERIFY(!PlaybackShortcuts::parseUser(json).contains("seek-forward"));

  int seen = 0;
  for (const QVariant& value : PlaybackShortcuts::describe(json, {}).value("actions").toList())
  {
    const QVariantMap action = value.toMap(), seek = action.value("seek").toMap();
    QCOMPARE(action.contains("seek"), action.value("id").toString().startsWith("seek-"));
    if (action.value("id") == "seek-back")
    {
      ++seen;
      QCOMPARE(action.value("title").toString(), QStringLiteral("后退 3 秒（精确）"));
      QCOMPARE(action.value("command").toString(), QStringLiteral("seek -3 exact"));
      QVERIFY(action.value("custom").toBool());
      QVERIFY(seek.value("back").toBool() && seek.value("exact").toBool() && !seek.value("defaultExact").toBool());
      QCOMPARE(seek.value("seconds").toDouble(), 3.0);
      QCOMPARE(seek.value("defaultSeconds").toDouble(), 5.0);
    }
    if (action.value("id") == "seek-forward-exact")
    {
      ++seen;
      QCOMPARE(action.value("title").toString(), QStringLiteral("前进 1 秒（精确）"));
      QVERIFY(!action.value("custom").toBool());
    }
  }
  QCOMPARE(seen, 2);
}

void TestPlaybackShortcuts::badSeekStepsKeepTheDefault()
{
  for (const char* step : {"0", "-4", "0.04", "3601", "1e300", "\"7\"", "null", "[3]"})
  {
    const QString json = QStringLiteral(R"({"version":1,"seek":{"seek-forward":{"seconds":%1,"exact":"yes"}}})").arg(step);
    QVERIFY2(sectionLines(json).contains("RIGHT seek 5"), step);
  }
  QVERIFY(sectionLines(QStringLiteral(R"({"version":1,"seek":{"seek-forward":7}})")).contains("RIGHT seek 5"));
  QVERIFY(sectionLines(QStringLiteral(R"({"version":1,"seek":[]})")).contains("RIGHT seek 5"));
  QVERIFY(sectionLines(QStringLiteral(R"({"version":1,"seek":{"seek-forward":{"seconds":3600}}})")).contains("RIGHT seek 3600"));
  QVERIFY(sectionLines(QStringLiteral(R"({"version":1,"seek":{"seek-forward":{"exact":true}}})")).contains("RIGHT seek 5 exact"));
}

// input-custom.conf: the user's own lines, any mpv command; they replace the
// actions' bindings for their keys and come last in the section.
void TestPlaybackShortcuts::customFileKeysComeLastAndWin()
{
  const PlaybackShortcuts::CustomFile custom = PlaybackShortcuts::parseCustom(
      QString(QChar(0xFEFF)) + QStringLiteral("# my keys\r\n"
                                             "1 set window-scale 1.0\r\n"
                                             "  Ctrl+D   cycle deband  \r\n"
                                             "p show-text hi\r\n"
                                             "SPACE no-osd set window-scale 0.5\r\n"));
  QCOMPARE(custom.problems.size(), 0);
  QCOMPARE(custom.bindings.size(), 4);
  QCOMPARE(custom.bindings[0].key, QStringLiteral("1"));
  QCOMPARE(custom.bindings[0].line, 2);
  QCOMPARE(custom.bindings[0].written, QStringLiteral("set window-scale 1.0"));
  // mpv cannot resize the client's window: the host does.
  QCOMPARE(custom.bindings[0].command, QStringLiteral("script-message tigerest-window-scale 1.0"));
  QCOMPARE(custom.bindings[1].key, QStringLiteral("Ctrl+D"));
  QCOMPARE(custom.bindings[1].command, QStringLiteral("cycle deband"));
  QCOMPARE(custom.bindings[3].command, QStringLiteral("script-message tigerest-window-scale 0.5 no-osd"));

  const QStringList plain = sectionLines(QString());
  const QStringList lines = sectionLines(QString(), {}, custom.bindings);
  // p and SPACE pause by default; here they run the user's commands only.
  QVERIFY(!linesFor(plain, "p").isEmpty());
  QCOMPARE(linesFor(lines, "p"), QStringList({"p show-text hi"}));
  QCOMPARE(linesFor(lines, "SPACE"), QStringList({"SPACE script-message tigerest-window-scale 0.5 no-osd"}));
  QCOMPARE(linesFor(lines, "1"), QStringList({"1 script-message tigerest-window-scale 1.0"}));
  // Both spellings of a shifted letter, as for the actions.
  QCOMPARE(linesFor(lines, "Ctrl+D"), QStringList({"Ctrl+D cycle deband"}));
  QCOMPARE(linesFor(lines, "Ctrl+Shift+d"), QStringList({"Ctrl+Shift+d cycle deband"}));
  QCOMPARE(lines.last(), QStringLiteral("SPACE script-message tigerest-window-scale 0.5 no-osd"));
  // The other keys keep their actions.
  for (const QString& line : plain)
    if (!line.startsWith("p ") && !line.startsWith("SPACE ") && !line.startsWith("1 ") && !line.startsWith("Ctrl+"))
      QVERIFY2(lines.contains(line), qPrintable(line));

  const QVariantMap state = PlaybackShortcuts::describe(QString(), {}, custom);
  const QVariantList listed = state.value("customBindings").toList();
  QCOMPARE(listed.size(), 4);
  QCOMPARE(listed[0].toMap().value("key").toString(), QStringLiteral("1"));
  QCOMPARE(listed[0].toMap().value("command").toString(), QStringLiteral("set window-scale 1.0"));
  QCOMPARE(listed[0].toMap().value("line").toInt(), 2);
  QVERIFY(state.value("customProblems").toList().isEmpty());
}

void TestPlaybackShortcuts::customFileLeavesOutWhatItCannotBind()
{
  const PlaybackShortcuts::CustomFile custom = PlaybackShortcuts::parseCustom(QStringLiteral(
      "{default} x quit\n"
      "MBTN_LEFT cycle pause\n"
      "Alt+F4 quit\n"
      "x\n"
      "2 set window-scale 0\n"
      "a show-text one\n"
      "A show-text two\n"
      "a show-text three\n"
      "# 3 quit\n"
      "\n"));
  QList<int> problemLines;
  for (const QVariant& problem : custom.problems)
  {
    problemLines << problem.toMap().value("line").toInt();
    QVERIFY(!problem.toMap().value("reason").toString().isEmpty());
  }
  QCOMPARE(problemLines, QList<int>({1, 2, 3, 4, 5}));
  // A later line for the same key wins, as in mpv's input.conf.
  QCOMPARE(custom.bindings.size(), 2);
  QCOMPARE(custom.bindings[0].key, QStringLiteral("a"));
  QCOMPARE(custom.bindings[0].command, QStringLiteral("show-text three"));
  QCOMPARE(custom.bindings[0].line, 8);
  QCOMPARE(custom.bindings[1].key, QStringLiteral("A"));
  const QStringList lines = sectionLines(QString(), {}, custom.bindings);
  QVERIFY(linesFor(lines, "Alt+F4").isEmpty());
  QVERIFY(linesFor(lines, "MBTN_LEFT").isEmpty());
}

void TestPlaybackShortcuts::customTemplateBindsNothing()
{
  const QString text = PlaybackShortcuts::customTemplate();
  QVERIFY(text.contains("set window-scale"));
  const PlaybackShortcuts::CustomFile custom = PlaybackShortcuts::parseCustom(text);
  QVERIFY(custom.bindings.isEmpty());
  QVERIFY(custom.problems.isEmpty());
  QCOMPARE(PlaybackShortcuts::sectionContents(QString(), {}, custom.bindings),
           PlaybackShortcuts::sectionContents(QString(), {}));
  // Every example line works once the # is taken away.
  QString uncommented;
  for (const QString& line : text.split('\n'))
    if (line.startsWith(QStringLiteral("# ")) && line.size() > 2 && line.at(2).isLetterOrNumber() && line.at(2).unicode() < 128)
      uncommented += line.mid(2) + '\n';
  const PlaybackShortcuts::CustomFile examples = PlaybackShortcuts::parseCustom(uncommented);
  QCOMPARE(examples.problems.size(), 0);
  QCOMPARE(examples.bindings.size(), 4);
}

QTEST_GUILESS_MAIN(TestPlaybackShortcuts)
#include "test_playback_shortcuts.moc"
