#ifndef TIGEREST_PLAYBACK_SHORTCUTS_H
#define TIGEREST_PLAYBACK_SHORTCUTS_H

#include <QHash>
#include <QList>
#include <QPair>
#include <QSet>
#include <QString>
#include <QStringList>
#include <QVariantList>
#include <QVariantMap>

// Playback keyboard shortcuts: the actions a user can bind, their default keys
// and the forced mpv input section built from the user's choices.
//
// The base bindings (mpv's own, resources/mpv/input.conf, scripts' weak
// bindings) stay as they are. The section "tigerest-shortcuts" is defined with
// the "force" flag and lists every action with its current keys, plus
// "ignore" for each default key the user took away, so it wins over all of
// them. Sections enabled later (an open uosc menu, the stats pages) still win
// over it. A change redefines the whole section.
//
// Keys use mpv's names in one canonical spelling (see normalizeKey), shared
// with native/shortcutEditor.js. The setting shortcuts.bindings holds a JSON
// object {"version":1,"actions":{"<id>":["KEY",...]},
// "seek":{"<id>":{"seconds":3,"exact":true}}} with only what differs from the
// defaults; a listed action owns its keys, so they leave any action that has
// them by default. Versions before 3.2.2 ignore "seek".
namespace PlaybackShortcuts
{
  // How far a seek action jumps: backwards when negative, 0 for every other
  // action. Without "exact" mpv lands on a keyframe near the target.
  struct Seek
  {
    double seconds = 0;
    bool exact = false;
    bool operator==(const Seek& other) const { return seconds == other.seconds && exact == other.exact; }
  };
  constexpr double MinimumSeek = 0.1, MaximumSeek = 3600;

  struct Action
  {
    QString id;
    QString group;
    QString title;
    QString command;
    QStringList defaults;
    // What the Qt host does itself instead of handing the key to mpv
    // (Windows: the video window gives the keyboard to Qt first).
    QString local;
    // The script the command needs: "uosc", "danmaku" or empty.
    QString requires;
    QString help;
    Seek seek;
  };

  struct Features
  {
    bool uosc = true;
    bool danmaku = true;
  };

  const QList<Action>& actions();
  const Action* action(const QString& id);
  // Groups in display order: {id, title}.
  QList<QPair<QString, QString>> groups();

  // mpv's key name in canonical form ("Ctrl+Alt+Meta+Shift+BASE"; a letter
  // typed with Shift is its capital without "Shift"; '#' is SHARP), or an
  // empty string for something that is not a keyboard key.
  QString normalizeKey(const QString& key);
  // Keys the host keeps for itself (Alt+F4 closes the window).
  bool isReserved(const QString& normalizedKey);

  // The user's choices: action id -> keys, valid actions and keys only.
  QHash<QString, QStringList> parseUser(const QString& json);
  // Every action's keys after the user's choices.
  QHash<QString, QStringList> effective(const QString& json);
  // key -> action id for every bound key.
  QHash<QString, QString> keyMap(const QString& json);

  // Every seek action's step after the user's choices.
  QHash<QString, Seek> seekSteps(const QString& json);

  // Contents of the forced input section.
  QString sectionContents(const QString& json, const Features& features);

  // For the settings page and professional mode.
  QVariantMap describe(const QString& json, const Features& features);
}

#endif
