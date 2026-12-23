"""Esc in professional mode: the shipped tigerest_pro.lua inside a real libmpv, with the test as the client.

The keys go in as the client sends them (keydown and keyup); a click into the picture gives them to mpv's own
window instead, and mpv looks them up in the same way. Without a video and a window.

Windows: dot-source dev/windows/Enter-TestEnvironment.ps1 before running.
"""
import ctypes
import json
import os
from pathlib import Path
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
CLIENT_MESSAGE, FORMAT_FLAG, FORMAT_NODE = 16, 3, 6


class Event(ctypes.Structure):
    _fields_ = [('id', ctypes.c_int), ('error', ctypes.c_int), ('userdata', ctypes.c_uint64), ('data', ctypes.c_void_p)]


class Message(ctypes.Structure):
    _fields_ = [('count', ctypes.c_int), ('args', ctypes.POINTER(ctypes.c_char_p))]


class ProEscapeTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        dll = Path(os.environ.get('TIGEREST_STATS_MPV_DLL', ROOT / 'build/output/libmpv-2.dll'))
        cls.mpv = api = ctypes.CDLL(str(dll))
        api.mpv_create.restype = ctypes.c_void_p
        api.mpv_set_option_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
        api.mpv_initialize.argtypes = [ctypes.c_void_p]
        api.mpv_command.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_char_p)]
        api.mpv_set_property.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_int, ctypes.c_void_p]
        api.mpv_get_property_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        api.mpv_get_property_string.restype = ctypes.c_void_p
        api.mpv_free.argtypes = [ctypes.c_void_p]
        api.mpv_terminate_destroy.argtypes = [ctypes.c_void_p]
        api.mpv_wait_event.argtypes = [ctypes.c_void_p, ctypes.c_double]
        api.mpv_wait_event.restype = ctypes.POINTER(Event)

    def setUp(self):
        self.handle = self.mpv.mpv_create()
        self.assertTrue(self.handle)
        self.addCleanup(self.mpv.mpv_terminate_destroy, self.handle)
        plugins = ROOT / 'resources/mpv/plugins'
        for key, value in {'config': 'no', 'terminal': 'no', 'vo': 'null', 'ao': 'null', 'idle': 'yes',
                           'load-scripts': 'no', 'load-stats-overlay': 'no', 'input-default-bindings': 'no',
                           'scripts': f'{plugins / "stats.lua"};{plugins / "tigerest_pro.lua"}'}.items():
            self.assertGreaterEqual(self.mpv.mpv_set_option_string(self.handle, key.encode(), value.encode('utf-8')), 0, key)
        self.assertGreaterEqual(self.mpv.mpv_initialize(self.handle), 0)
        self.wait(lambda: self.bound('F2', 'tigerest_pro/toggle'), 'the scripts')
        # As PlayerComponent does; words in place of the real commands.
        self.command('define-section', 'tigerest-shortcuts',
                     'ESC script-message stopped\nq script-message stopped\nF2 script-message tigerest-pro-toggle\n', 'force')
        self.command('enable-section', 'tigerest-shortcuts', 'allow-hide-cursor')

    def command(self, *args):
        array = (ctypes.c_char_p * (len(args) + 1))(*[arg.encode('utf-8') for arg in args], None)
        self.assertGreaterEqual(self.mpv.mpv_command(self.handle, array), 0, args)

    def prop(self, name):
        ptr = self.mpv.mpv_get_property_string(self.handle, name.encode())
        if not ptr:
            return None
        try:
            return json.loads(ctypes.string_at(ptr).decode('utf-8'))
        finally:
            self.mpv.mpv_free(ptr)

    def bound(self, key, command):
        return any(one['key'] == key and one['cmd'].endswith(command) for one in self.prop('input-bindings') or [])

    def wait(self, check, what):
        deadline = time.monotonic() + 5
        while not check():
            self.assertLess(time.monotonic(), deadline, 'waited for ' + what)
            time.sleep(.01)

    def heard(self, seconds=.25):
        """What reached the client, until nothing came for that long."""
        words = []
        while True:
            event = self.mpv.mpv_wait_event(self.handle, seconds).contents
            if event.id == 0:
                return words
            if event.id == CLIENT_MESSAGE:
                message = ctypes.cast(event.data, ctypes.POINTER(Message)).contents
                words.append(message.args[0].decode('utf-8'))

    def mode(self, on):
        flag = ctypes.c_int(on)
        self.assertGreaterEqual(self.mpv.mpv_set_property(
            self.handle, b'user-data/tigerest/pro/active', FORMAT_FLAG, ctypes.byref(flag)), 0)

    def enter(self):
        self.mode(True)
        self.wait(lambda: self.bound('ESC', 'tigerest_pro/escape'), 'the key')
        self.heard(.05)

    def press(self, key):
        self.command('keydown', key)
        self.command('keyup', key)
        return self.heard()

    def test_the_first_leaves_the_mode_and_the_next_stops(self):
        self.assertEqual(self.press('ESC'), ['stopped'], 'outside the mode Esc stops playback')
        self.enter()
        self.assertEqual(self.press('ESC'), ['tigerest-pro-escape'])
        self.mode(False)
        self.wait(lambda: not self.bound('ESC', 'tigerest_pro/escape'), 'the key given back')
        self.assertEqual(self.press('ESC'), ['stopped'])

    def test_other_keys_keep_their_work(self):
        self.enter()
        self.assertEqual(self.press('q'), ['stopped'])
        self.assertEqual(self.press('F2'), ['tigerest-pro-toggle'])

    def test_a_key_held_down_is_one_press_and_counts_when_let_go(self):
        # Out of the mode the client's window has the keyboard, and the repeats of a key still down stop playback there.
        self.enter()
        self.command('keydown', 'ESC')
        self.assertEqual(self.heard(.8), [])
        self.command('keyup', 'ESC')
        self.assertEqual(self.heard(), ['tigerest-pro-escape'])

    def test_new_shortcuts_leave_it_the_key(self):
        self.enter()
        self.command('define-section', 'tigerest-shortcuts', 'ESC script-message mine\n', 'force')
        self.assertEqual(self.press('ESC'), ['tigerest-pro-escape'])

    def test_a_stats_page_closes_first(self):
        self.enter()
        self.command('script-binding', 'stats/display-stats-toggle')
        self.wait(lambda: self.bound('ESC', 'stats/__forced_ESC'), 'the stats page')
        self.assertEqual(self.press('ESC'), [])
        self.assertFalse(self.bound('ESC', 'stats/__forced_ESC'))
        self.assertEqual(self.press('ESC'), ['tigerest-pro-escape'])

    def test_a_menu_closes_first_opened_before_the_mode_or_in_it(self):
        def menu(on):
            if on:
                self.command('define-section', 'menu', 'ESC script-message menu-escape\n', 'force')
                self.command('enable-section', 'menu')
                self.command('set', 'user-data/uosc/menu/type', 'menu')
            else:
                self.command('disable-section', 'menu')
                # As uosc clears it: an empty node. Nobody is told of a property that is deleted.
                self.assertGreaterEqual(self.mpv.mpv_set_property(
                    self.handle, b'user-data/uosc/menu/type', FORMAT_NODE, ctypes.byref((ctypes.c_uint64 * 2)())), 0)
        menu(True)
        self.mode(True)
        self.assertEqual(self.press('ESC'), ['menu-escape'])
        menu(False)
        self.wait(lambda: self.bound('ESC', 'tigerest_pro/escape'), 'the key')
        self.assertEqual(self.press('ESC'), ['tigerest-pro-escape'])
        menu(True)
        self.assertEqual(self.press('ESC'), ['menu-escape'])
        menu(False)
        self.assertEqual(self.press('ESC'), ['tigerest-pro-escape'])
        # Left again while the menu is still open: nothing stays behind.
        self.mode(False)
        menu(True)
        self.wait(lambda: not self.bound('ESC', 'tigerest_pro/escape'), 'the key given back')
        self.mode(True)
        self.heard()
        self.mode(False)
        self.heard()
        menu(False)
        self.heard()
        self.assertEqual(self.press('ESC'), ['stopped'])


if __name__ == '__main__':
    unittest.main()
