#include "PlaybackShortcuts.h"

#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QVariantMap>
#include <cmath>

namespace PlaybackShortcuts
{

namespace
{
QStringList keys(std::initializer_list<const char*> list)
{
  QStringList result;
  for (const char* key : list)
    result << QString::fromLatin1(key);
  return result;
}

// "5", "2.5": steps are kept to a tenth of a second.
QString secondsText(double seconds)
{
  QString text = QString::number(std::abs(seconds), 'f', 1);
  return text.endsWith(QStringLiteral(".0")) ? text.chopped(2) : text;
}

// The wording and the command of a seek action follow its step; the editor
// (seekTitle in native/shortcutEditor.js) words it the same way.
QString titleOf(const Action& entry, const Seek& seek)
{
  if (!entry.seek.seconds)
    return entry.title;
  return QStringLiteral("%1 %2 秒%3").arg(seek.seconds < 0 ? QStringLiteral("后退") : QStringLiteral("前进"),
                                         secondsText(seek.seconds), seek.exact ? QStringLiteral("（精确）") : QString());
}

QString commandOf(const Action& entry, const Seek& seek)
{
  if (!entry.seek.seconds)
    return entry.command;
  return entry.command + (seek.seconds < 0 ? QStringLiteral(" -") : QStringLiteral(" ")) + secondsText(seek.seconds) +
         (seek.exact ? QStringLiteral(" exact") : QString());
}

QList<Action> buildActions()
{
  const QString uosc = QStringLiteral("uosc"), danmaku = QStringLiteral("danmaku");
  QList<Action> list;
  auto add = [&list](const char* id, const char* group, const QString& title, const char* command,
                     const QStringList& defaults, const char* local = "", const QString& requires = QString(),
                     const QString& help = QString()) {
    list << Action{QString::fromLatin1(id), QString::fromLatin1(group), title, QString::fromLatin1(command),
                   defaults, QString::fromLatin1(local), requires, help, Seek{}};
  };
  auto addSeek = [&list](const char* id, double seconds, bool exact, const char* command, const QStringList& defaults,
                         const QString& help = QString()) {
    Action entry{QString::fromLatin1(id), QStringLiteral("seek"), QString(), QString::fromLatin1(command),
                 defaults, QString(), QString(), help, Seek{seconds, exact}};
    entry.title = titleOf(entry, entry.seek);
    list << entry;
  };

  add("pause", "playback", QStringLiteral("暂停 / 继续"), "cycle pause", keys({"SPACE", "p"}), "pause", QString(),
      QStringLiteral("双击画面也可以暂停 / 继续。"));
  add("stop", "playback", QStringLiteral("停止并返回媒体库"), "stop", keys({"ESC", "q", "Q"}), "stop", QString(),
      QStringLiteral("播放器菜单打开时，Esc 先关闭菜单；专业模式里，Esc 先退出专业模式。"));
  add("fullscreen", "playback", QStringLiteral("全屏 / 退出全屏"), "cycle fullscreen", keys({"F11"}), "fullscreen");
  add("prev-episode", "playback", QStringLiteral("上一集"), "script-binding uosc/prev", keys({"<"}), "", uosc,
      QStringLiteral("按 Emby 播放队列切换。"));
  add("next-episode", "playback", QStringLiteral("下一集"), "script-binding uosc/next", keys({">"}), "", uosc,
      QStringLiteral("按 Emby 播放队列切换。"));

  addSeek("seek-back", -5, false, "seek", keys({"LEFT"}));
  addSeek("seek-forward", 5, false, "seek", keys({"RIGHT"}));
  addSeek("seek-back-exact", -1, true, "no-osd seek", keys({"Shift+LEFT"}));
  addSeek("seek-forward-exact", 1, true, "no-osd seek", keys({"Shift+RIGHT"}));
  addSeek("seek-back-long", -90, false, "seek", {});
  addSeek("seek-forward-long", 90, false, "seek", {}, QStringLiteral("可以用来跳过片头。"));
  add("chapter-prev", "seek", QStringLiteral("上一章节"), "add chapter -1", keys({"PGDWN"}));
  add("chapter-next", "seek", QStringLiteral("下一章节"), "add chapter 1", keys({"PGUP"}));

  add("frame-back", "speed", QStringLiteral("上一帧"), "frame-back-step", keys({"d", "D", ","}));
  add("frame-forward", "speed", QStringLiteral("下一帧"), "frame-step", keys({"f", "F", "."}));
  add("speed-down", "speed", QStringLiteral("减速 0.1 倍"), "add speed -0.1", keys({"x", "X"}));
  add("speed-up", "speed", QStringLiteral("加速 0.1 倍"), "add speed 0.1", keys({"c", "C"}));
  add("speed-reset", "speed", QStringLiteral("恢复 1 倍速"), "set speed 1.0", keys({"z", "Z"}));

  add("volume-up", "audio", QStringLiteral("音量 +5"), "add volume 5", keys({"UP"}), "", QString(),
      QStringLiteral("鼠标滚轮也可以调音量。"));
  add("volume-down", "audio", QStringLiteral("音量 -5"), "add volume -5", keys({"DOWN"}));
  add("mute", "audio", QStringLiteral("静音"), "cycle mute", keys({"m"}));
  add("audio-next", "audio", QStringLiteral("切换音轨"), "cycle audio", keys({"SHARP"}));

  add("sub-visibility", "subtitle", QStringLiteral("显示 / 隐藏字幕"), "cycle sub-visibility", keys({"v"}));
  add("sub-next", "subtitle", QStringLiteral("切换字幕"), "cycle sub", {});
  add("sub-delay-earlier", "subtitle", QStringLiteral("字幕提前 0.1 秒"), "add sub-delay -0.1", {});
  add("sub-delay-later", "subtitle", QStringLiteral("字幕推后 0.1 秒"), "add sub-delay 0.1", {});
  add("danmaku-toggle", "subtitle", QStringLiteral("开关弹幕"), "script-binding uosc_danmaku/show_danmaku_keyboard",
      keys({"j"}), "", danmaku);
  add("danmaku-search", "subtitle", QStringLiteral("搜索弹幕"), "script-binding uosc_danmaku/open_search_danmaku_menu",
      keys({"Ctrl+d"}), "", danmaku);

  add("quality-default", "picture", QStringLiteral("切换到默认画质"),
      "script-message tigerest-apply-profile tigerest-default", keys({"Alt+1"}), "quality");
  add("quality-liveaction", "picture", QStringLiteral("切换到真人画质"),
      "script-message tigerest-apply-profile tigerest-liveaction", keys({"Alt+2"}), "quality");
  add("quality-aggressive", "picture", QStringLiteral("切换到激进测试画质"),
      "script-message tigerest-apply-profile tigerest-aggressive-test", keys({"Alt+3"}), "quality");
  add("brightness-up", "picture", QStringLiteral("画面调亮"), "no-osd add brightness 2", {}, "", QString(),
      QStringLiteral("画面左边的滑杆也可以调亮度，右键单击滑杆恢复。"));
  add("brightness-down", "picture", QStringLiteral("画面调暗"), "no-osd add brightness -2", {});
  add("deband", "picture", QStringLiteral("开关去色带"), "cycle deband", keys({"Alt+d"}));
  add("interpolation", "picture", QStringLiteral("开关 mpv 时间插帧"), "cycle interpolation", keys({"Alt+i"}));
  add("screenshot", "picture", QStringLiteral("截图（含字幕）"), "screenshot", keys({"s"}));
  add("screenshot-video", "picture", QStringLiteral("截图（只有画面）"), "screenshot video", keys({"S"}));

  add("pro-mode", "interface", QStringLiteral("专业模式"), "script-message tigerest-pro-toggle", keys({"F2"}), "", uosc);
  add("stats", "interface", QStringLiteral("播放统计"), "script-binding stats/display-stats-toggle", keys({"Ctrl+j"}),
      "stats", QString(), QStringLiteral("统计显示时按 2 看帧处理页。"));
  add("stats-frames", "interface", QStringLiteral("帧处理统计"), "script-binding stats/display-page-2",
      keys({"Ctrl+J"}), "stats-frames");
  add("menu", "interface", QStringLiteral("打开播放器菜单"), "script-binding uosc/menu", {}, "", uosc,
      QStringLiteral("右键单击画面也会打开。"));
  return list;
}

// Named keys mpv accepts, in their canonical spelling; aliases map to them.
const QHash<QString, QString>& namedKeys()
{
  static const QHash<QString, QString> names = [] {
    QHash<QString, QString> map;
    for (const char* name : {"SPACE", "LEFT", "RIGHT", "UP", "DOWN", "ENTER", "KP_ENTER", "ESC", "BS", "TAB",
                             "HOME", "END", "PGUP", "PGDWN", "DEL", "INS", "SHARP", "PLAY", "PAUSE", "PLAYPAUSE",
                             "STOP", "NEXT", "PREV", "FORWARD", "REWIND", "MUTE", "VOLUME_UP", "VOLUME_DOWN",
                             "KP0", "KP1", "KP2", "KP3", "KP4", "KP5", "KP6", "KP7", "KP8", "KP9", "KP_DEC"})
      map.insert(QString::fromLatin1(name), QString::fromLatin1(name));
    for (int i = 1; i <= 24; ++i)
      map.insert(QStringLiteral("F%1").arg(i), QStringLiteral("F%1").arg(i));
    const QList<QPair<const char*, const char*>> aliases = {
        {"ESCAPE", "ESC"}, {"BACKSPACE", "BS"}, {"RETURN", "ENTER"}, {"PAGEUP", "PGUP"}, {"PGDN", "PGDWN"},
        {"PAGEDOWN", "PGDWN"}, {"DELETE", "DEL"}, {"INSERT", "INS"}, {"KP_ENTER", "KP_ENTER"}};
    for (const auto& alias : aliases)
      map.insert(QString::fromLatin1(alias.first), QString::fromLatin1(alias.second));
    return map;
  }();
  return names;
}

const QSet<QString> modifierNames = {QStringLiteral("CTRL"), QStringLiteral("ALT"), QStringLiteral("META"),
                                     QStringLiteral("SHIFT")};
}

const QList<Action>& actions()
{
  static const QList<Action> list = buildActions();
  return list;
}

const Action* action(const QString& id)
{
  for (const Action& entry : actions())
    if (entry.id == id)
      return &entry;
  return nullptr;
}

QList<QPair<QString, QString>> groups()
{
  return {{QStringLiteral("playback"), QStringLiteral("播放")},
          {QStringLiteral("seek"), QStringLiteral("跳转")},
          {QStringLiteral("speed"), QStringLiteral("逐帧与倍速")},
          {QStringLiteral("audio"), QStringLiteral("声音")},
          {QStringLiteral("subtitle"), QStringLiteral("字幕与弹幕")},
          {QStringLiteral("picture"), QStringLiteral("画质与截图")},
          {QStringLiteral("interface"), QStringLiteral("界面")}};
}

QString normalizeKey(const QString& input)
{
  const QString text = input.trimmed();
  if (text.isEmpty() || text.size() > 40)
    return QString();
  for (const QChar c : text)
    if (c.isSpace() || c.category() == QChar::Other_Control)
      return QString();

  QString base, modifierPart;
  if (text == QStringLiteral("+"))
    base = text;
  else if (text.endsWith(QStringLiteral("++")))
  {
    base = QStringLiteral("+");
    modifierPart = text.left(text.size() - 2);
  }
  else
  {
    const qsizetype split = text.lastIndexOf('+');
    if (split < 0)
      base = text;
    else
    {
      base = text.mid(split + 1);
      modifierPart = text.left(split);
    }
  }
  if (base.isEmpty())
    return QString();

  bool ctrl = false, alt = false, meta = false, shift = false;
  if (!modifierPart.isEmpty())
  {
    for (const QString& part : modifierPart.split('+'))
    {
      const QString name = part.toUpper();
      if (!modifierNames.contains(name))
        return QString();
      ctrl |= name == QStringLiteral("CTRL");
      alt |= name == QStringLiteral("ALT");
      meta |= name == QStringLiteral("META");
      shift |= name == QStringLiteral("SHIFT");
    }
  }

  if (base.size() == 1)
  {
    const QChar c = base.front();
    if (c == '#')
    {
      base = QStringLiteral("SHARP");
      shift = false;  // '#' is typed with Shift on most layouts
    }
    else if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z'))
    {
      if (shift)
        base = c.toUpper();
      shift = false;
    }
    else if (c.isPrint())
      shift = false;  // the character already says whether Shift was held
    else
      return QString();
  }
  else
  {
    const QString upper = base.toUpper();
    const auto named = namedKeys().constFind(upper);
    if (named == namedKeys().constEnd())
      return QString();
    base = named.value();
    if (base == QStringLiteral("SHARP"))
      shift = false;
  }

  QStringList parts;
  if (ctrl) parts << QStringLiteral("Ctrl");
  if (alt) parts << QStringLiteral("Alt");
  if (meta) parts << QStringLiteral("Meta");
  if (shift) parts << QStringLiteral("Shift");
  parts << base;
  return parts.join('+');
}

bool isReserved(const QString& key)
{
  return key == QStringLiteral("Alt+F4");
}

QHash<QString, QStringList> parseUser(const QString& json)
{
  QHash<QString, QStringList> result;
  if (json.trimmed().isEmpty())
    return result;
  const QJsonObject root = QJsonDocument::fromJson(json.toUtf8()).object();
  const QJsonObject chosen = root.value(QStringLiteral("actions")).toObject();
  for (const Action& entry : actions())
  {
    const auto value = chosen.constFind(entry.id);
    if (value == chosen.constEnd() || !value->isArray())
      continue;
    QStringList list;
    for (const QJsonValue& item : value->toArray())
    {
      const QString key = normalizeKey(item.toString());
      if (!key.isEmpty() && !isReserved(key) && !list.contains(key))
        list << key;
    }
    result.insert(entry.id, list);
  }
  return result;
}

QHash<QString, QStringList> effective(const QString& json)
{
  const QHash<QString, QStringList> user = parseUser(json);
  QHash<QString, QStringList> result;
  QSet<QString> claimed;
  // Listed actions first, in catalog order: the first one to list a key keeps it.
  for (const Action& entry : actions())
  {
    if (!user.contains(entry.id))
      continue;
    QStringList list;
    for (const QString& key : user.value(entry.id))
      if (!claimed.contains(key))
      {
        list << key;
        claimed.insert(key);
      }
    result.insert(entry.id, list);
  }
  for (const Action& entry : actions())
  {
    if (user.contains(entry.id))
      continue;
    QStringList list;
    for (const QString& key : entry.defaults)
    {
      const QString normalized = normalizeKey(key);
      if (!claimed.contains(normalized))
      {
        list << normalized;
        claimed.insert(normalized);
      }
    }
    result.insert(entry.id, list);
  }
  return result;
}

QHash<QString, Seek> seekSteps(const QString& json)
{
  const QJsonObject chosen = QJsonDocument::fromJson(json.toUtf8()).object().value(QStringLiteral("seek")).toObject();
  QHash<QString, Seek> result;
  for (const Action& entry : actions())
  {
    if (!entry.seek.seconds)
      continue;
    Seek seek = entry.seek;
    const QJsonObject step = chosen.value(entry.id).toObject();
    const double seconds = std::round(step.value(QStringLiteral("seconds")).toDouble() * 10) / 10;
    if (seconds >= MinimumSeek && seconds <= MaximumSeek)
      seek.seconds = entry.seek.seconds < 0 ? -seconds : seconds;
    seek.exact = step.value(QStringLiteral("exact")).toBool(entry.seek.exact);
    result.insert(entry.id, seek);
  }
  return result;
}

QHash<QString, QString> keyMap(const QString& json)
{
  const QHash<QString, QStringList> bound = effective(json);
  QHash<QString, QString> result;
  for (const Action& entry : actions())
    for (const QString& key : bound.value(entry.id))
      result.insert(key, entry.id);
  return result;
}

namespace
{
bool available(const Action& entry, const Features& features)
{
  if (entry.requires == QStringLiteral("uosc"))
    return features.uosc;
  if (entry.requires == QStringLiteral("danmaku"))
    return features.danmaku;
  return true;
}

// input.conf spells a letter with Shift and another modifier both ways
// depending on the platform's key events; bind both spellings.
QStringList spellings(const QString& key)
{
  QStringList result{key};
  const qsizetype split = key.lastIndexOf('+');
  if (split > 0 && key.size() == split + 2)
  {
    const QChar c = key.back();
    if (c >= 'A' && c <= 'Z')
      result << key.left(split) + QStringLiteral("+Shift+") + c.toLower();
  }
  return result;
}
}

CustomFile parseCustom(const QString& input)
{
  static const QRegularExpression space(QStringLiteral("\\s"));
  static const QRegularExpression windowScale(
      QStringLiteral("^(no-osd\\s+)?set\\s+window-scale\\s+([0-9]*\\.?[0-9]+)$"));
  CustomFile result;
  QString text = input;
  if (text.startsWith(QChar(0xFEFF)))
    text.remove(0, 1);
  const QStringList lines = text.split('\n');
  QHash<QString, qsizetype> position;
  for (qsizetype i = 0; i < lines.size(); ++i)
  {
    const QString line = lines.at(i).trimmed();
    if (line.isEmpty() || line.startsWith('#'))
      continue;
    const int number = int(i + 1);
    const auto leave = [&](const QString& reason) {
      result.problems << QVariantMap{{QStringLiteral("line"), number}, {QStringLiteral("text"), line},
                                     {QStringLiteral("reason"), reason}};
    };
    const qsizetype gap = line.indexOf(space);
    const QString written = gap < 0 ? line : line.left(gap);
    const QString command = gap < 0 ? QString() : line.mid(gap).trimmed();
    if (written.startsWith('{'))
    {
      leave(QStringLiteral("不支持 {section} 写法"));
      continue;
    }
    const QString key = normalizeKey(written);
    if (key.isEmpty())
    {
      leave(QStringLiteral("认不出按键「%1」，这里只能用键盘按键").arg(written));
      continue;
    }
    if (isReserved(key))
    {
      leave(QStringLiteral("%1 留给关闭窗口").arg(key));
      continue;
    }
    if (command.isEmpty())
    {
      leave(QStringLiteral("按键后面缺少命令"));
      continue;
    }
    CustomBinding binding{key, command, command, number};
    const QRegularExpressionMatch scale = windowScale.match(command);
    if (scale.hasMatch())
    {
      // mpv's own range for the option.
      const double factor = scale.captured(2).toDouble();
      if (!(factor >= 0.001 && factor <= 100))
      {
        leave(QStringLiteral("window-scale 要在 0.001 到 100 之间"));
        continue;
      }
      binding.command = QStringLiteral("script-message tigerest-window-scale ") + scale.captured(2) +
                        (scale.captured(1).isEmpty() ? QString() : QStringLiteral(" no-osd"));
    }
    // A later line for the same key wins, as in mpv's input.conf.
    if (position.contains(key))
      result.bindings[position.value(key)] = binding;
    else
    {
      position.insert(key, result.bindings.size());
      result.bindings << binding;
    }
  }
  return result;
}

QString customTemplate()
{
  return QStringLiteral(
      "# 大河影院的自定义快捷键，写法和 mpv 的 input.conf 一样：一行一个，按键 + 空格 + mpv 命令。\n"
      "# 保存后立即生效，不用重启。这里的按键优先于「设置 → 快捷键」和内置的快捷键。\n"
      "# 只能用键盘按键（可以带 Ctrl、Alt、Shift；Mac 的 ⌘ 写成 Meta），Alt+F4 留给关闭窗口。\n"
      "# 去掉行首的 # 就能启用下面的例子：\n"
      "#\n"
      "# 1 set window-scale 1.0\n"
      "# 2 set window-scale 2.0\n"
      "# Ctrl+d cycle deband\n"
      "# F5 cycle-values video-aspect-override 16:9 4:3 -1\n"
      "#\n"
      "# 其中 set window-scale 把窗口缩放成视频大小的倍数：最大化时先还原，全屏时等退出全屏后生效。\n");
}

QString sectionContents(const QString& json, const Features& features, const QList<CustomBinding>& custom)
{
  const QHash<QString, QStringList> bound = effective(json);
  const QHash<QString, Seek> steps = seekSteps(json);
  QSet<QString> customKeys;
  for (const CustomBinding& binding : custom)
    customKeys.insert(binding.key);
  QSet<QString> boundKeys;
  for (const QStringList& list : bound)
    for (const QString& key : list)
      boundKeys.insert(key);

  // define-section removes a section given an empty string; this line keeps
  // it (and its place among the enabled sections) when nothing is bound.
  QStringList lines{QStringLiteral("# Tigerest Theater playback shortcuts")};
  for (const Action& entry : actions())
  {
    if (!available(entry, features))
      continue;
    for (const QString& key : bound.value(entry.id))
      if (!customKeys.contains(key))
        for (const QString& spelling : spellings(key))
          lines << spelling + ' ' + commandOf(entry, steps.value(entry.id));
  }
  // A default key the user took away does nothing, rather than falling back
  // to whatever mpv or a script binds to it.
  QSet<QString> released;
  for (const Action& entry : actions())
    for (const QString& key : entry.defaults)
    {
      const QString normalized = normalizeKey(key);
      if (!boundKeys.contains(normalized) && !customKeys.contains(normalized) && !released.contains(normalized))
      {
        released.insert(normalized);
        for (const QString& spelling : spellings(normalized))
          lines << spelling + QStringLiteral(" ignore");
      }
    }
  if (!custom.isEmpty())
    lines << QStringLiteral("# input-custom.conf");
  for (const CustomBinding& binding : custom)
    for (const QString& spelling : spellings(binding.key))
      lines << spelling + ' ' + binding.command;
  return lines.join('\n') + '\n';
}

QVariantMap describe(const QString& json, const Features& features, const CustomFile& custom)
{
  const QHash<QString, QStringList> bound = effective(json);
  const QHash<QString, QStringList> user = parseUser(json);
  const QHash<QString, Seek> steps = seekSteps(json);
  QVariantList list;
  for (const Action& entry : actions())
  {
    QStringList defaults;
    for (const QString& key : entry.defaults)
      defaults << normalizeKey(key);
    const Seek seek = steps.value(entry.id);
    QVariantMap item{{QStringLiteral("id"), entry.id},
                     {QStringLiteral("group"), entry.group},
                     {QStringLiteral("title"), titleOf(entry, seek)},
                     {QStringLiteral("help"), entry.help},
                     {QStringLiteral("command"), commandOf(entry, seek)},
                     {QStringLiteral("defaults"), defaults},
                     {QStringLiteral("keys"), bound.value(entry.id)},
                     {QStringLiteral("custom"), user.contains(entry.id) || !(seek == entry.seek)},
                     {QStringLiteral("requires"), entry.requires},
                     {QStringLiteral("available"), available(entry, features)}};
    if (entry.seek.seconds)
      item.insert(QStringLiteral("seek"), QVariantMap{{QStringLiteral("back"), entry.seek.seconds < 0},
                                                      {QStringLiteral("seconds"), std::abs(seek.seconds)},
                                                      {QStringLiteral("exact"), seek.exact},
                                                      {QStringLiteral("defaultSeconds"), std::abs(entry.seek.seconds)},
                                                      {QStringLiteral("defaultExact"), entry.seek.exact},
                                                      {QStringLiteral("minimum"), MinimumSeek},
                                                      {QStringLiteral("maximum"), MaximumSeek}});
    list << item;
  }
  QVariantList groupList;
  for (const auto& group : groups())
    groupList << QVariantMap{{QStringLiteral("id"), group.first}, {QStringLiteral("title"), group.second}};
  QVariantList customList;
  for (const CustomBinding& binding : custom.bindings)
    customList << QVariantMap{{QStringLiteral("key"), binding.key},
                              {QStringLiteral("command"), binding.written},
                              {QStringLiteral("line"), binding.line}};
  return {{QStringLiteral("actions"), list},
          {QStringLiteral("groups"), groupList},
          {QStringLiteral("reserved"), QStringList{QStringLiteral("Alt+F4")}},
          {QStringLiteral("customBindings"), customList},
          {QStringLiteral("customProblems"), custom.problems}};
}

}
