package org.qtproject.qt.android

import android.view.KeyCharacterMap
import android.view.KeyEvent

/** The keys of a keyboard, a remote or a pad for the pages in QtQuickView. Qt takes them from the activity, and
 * only from its own; a view in another activity gets what the screen keyboard writes and nothing else. The way in
 * is not public, so this lies in Qt's package. Qt 6.9.3, as pinned in quick-runtime.lock.json. */
class HardwareKeys {
    private var accent = 0

    /** False for a key that is not for a page: back, volume, playback and the like stay the activity's. */
    fun send(event: KeyEvent, view: QtQuickView): Boolean {
        val code = when (event.keyCode) {
            KeyEvent.KEYCODE_DPAD_CENTER -> KeyEvent.KEYCODE_ENTER // the pages know Enter, not Select
            else -> event.keyCode
        }
        if (code == KeyEvent.KEYCODE_UNKNOWN || KeyEvent.isGamepadButton(code)) return false // Android makes the pad's arrows and Enter itself
        if (event.isSystem && code != KeyEvent.KEYCODE_MENU) return false
        val down = event.action == KeyEvent.ACTION_DOWN
        if (!down && event.action != KeyEvent.ACTION_UP) return false
        // Qt gives keys to the window in use, and an embedded one is in use only from the first touch.
        val window = (0 until view.childCount).firstNotNullOfOrNull { view.getChildAt(it) as? QtWindow } ?: return false
        if (down) QtWindow.windowFocusChanged(true, window.id)
        var letter = event.getUnicodeChar(event.metaState)
        if (letter and KeyCharacterMap.COMBINING_ACCENT != 0) {
            if (down) accent = letter and KeyCharacterMap.COMBINING_ACCENT_MASK
            return true
        }
        if (accent != 0 && letter != 0) {
            KeyEvent.getDeadChar(accent, letter).takeIf { it != 0 }?.let { letter = it }
            if (!down) accent = 0
        }
        if (down) QtInputDelegate.keyDown(code, letter, event.metaState, event.repeatCount > 0)
        else QtInputDelegate.keyUp(code, letter, event.metaState, event.repeatCount > 0)
        return true
    }
}
