"""The shipped uosc inside a real libmpv, with the test as the client: what a stop leaves behind, and
where mpv's own messages stand while a page has made the video small. Without a window.

Windows: dot-source dev/windows/Enter-TestEnvironment.ps1 before running.
"""
import ctypes
import json
import os
from pathlib import Path
import time
import unittest

ROOT = Path(__file__).resolve().parents[1]
IDLE = 11
MENU = 'user-data/uosc/menu/type'
PAGE = 'user-data/tigerest/stage/page'
VIDEO = 'av://lavfi:color=c=blue:s=320x180:r=24:d=60'


class UoscPlaybackTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        dll = Path(os.environ.get('TIGEREST_STATS_MPV_DLL', ROOT / 'build/output/libmpv-2.dll'))
        cls.mpv = api = ctypes.CDLL(str(dll))
        api.mpv_create.restype = ctypes.c_void_p
        api.mpv_set_option_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p, ctypes.c_char_p]
        api.mpv_initialize.argtypes = [ctypes.c_void_p]
        api.mpv_command.argtypes = [ctypes.c_void_p, ctypes.POINTER(ctypes.c_char_p)]
        api.mpv_get_property_string.argtypes = [ctypes.c_void_p, ctypes.c_char_p]
        api.mpv_get_property_string.restype = ctypes.c_void_p
        api.mpv_free.argtypes = [ctypes.c_void_p]
        api.mpv_terminate_destroy.argtypes = [ctypes.c_void_p]
        api.mpv_wait_event.argtypes = [ctypes.c_void_p, ctypes.c_double]
        api.mpv_wait_event.restype = ctypes.POINTER(ctypes.c_int)

    def setUp(self):
        self.handle = self.mpv.mpv_create()
        self.assertTrue(self.handle)
        self.addCleanup(self.mpv.mpv_terminate_destroy, self.handle)
        for key, value in {'config': 'no', 'terminal': 'no', 'vo': 'null', 'ao': 'null', 'idle': 'yes', 'osc': 'no',
                           'load-scripts': 'no', 'load-stats-overlay': 'no', 'input-default-bindings': 'no',
                           'scripts': str(ROOT / 'tests/fixtures/tigerest_uosc_probe.lua')}.items():
            self.assertGreaterEqual(self.mpv.mpv_set_option_string(self.handle, key.encode(), value.encode('utf-8')), 0, key)
        self.assertGreaterEqual(self.mpv.mpv_initialize(self.handle), 0)
        self.play()

    def command(self, *args):
        array = (ctypes.c_char_p * (len(args) + 1))(*[arg.encode('utf-8') for arg in args], None)
        self.assertGreaterEqual(self.mpv.mpv_command(self.handle, array), 0, args)

    def prop(self, name):
        ptr = self.mpv.mpv_get_property_string(self.handle, name.encode())
        if not ptr:
            return None
        try:
            text = ctypes.string_at(ptr).decode('utf-8')
            return json.loads(text) if name.startswith(('user-data/', 'input-bindings')) else text
        finally:
            self.mpv.mpv_free(ptr)

    def wait(self, check, what):
        deadline = time.monotonic() + 8
        while not check():
            self.assertLess(time.monotonic(), deadline, 'waited for ' + what)
            time.sleep(.01)

    def play(self, mode='append-play'):
        self.command('loadfile', VIDEO, mode)
        self.wait(lambda: float(self.prop('playback-time') or 0) > .2, 'the video')

    def stop(self):
        """As the client: the next item is loaded once mpv has said that it is idle."""
        while self.mpv.mpv_wait_event(self.handle, 0)[0]:
            pass
        self.command('stop')
        self.wait(lambda: self.mpv.mpv_wait_event(self.handle, 0)[0] == IDLE, 'the end of playback')

    def bindings(self):
        return [one for one in self.prop('input-bindings') if '/menu-' in one['cmd'] and one['priority'] >= 0]

    def open_menu(self, **more):
        self.command('script-message', 'open-menu', json.dumps(dict(type='test', items=[
            {'title': 'one', 'value': '1'}, {'title': 'more', 'id': 'more', 'items': [{'title': 'two', 'value': '2'}]}], **more)),
            *(['more'] if not more else []))
        self.wait(lambda: self.prop(MENU) == 'test' and self.bindings(), 'the menu')

    def test_a_menu_does_not_outlive_its_playback(self):
        for menu in ({}, {'search_style': 'palette', 'on_search': 'callback', 'callback': ['nobody', 'x']}):
            with self.subTest(menu=menu):
                ime = self.prop('input-ime')
                self.open_menu(**menu)
                self.stop()
                self.play()
                time.sleep(.1)
                self.assertIsNone(self.prop(MENU))
                self.assertEqual(self.bindings(), [])
                self.assertEqual(self.prop(PAGE) or '', '')
                self.assertEqual(self.prop('input-ime'), ime)

    def test_nor_does_one_that_opened_after_the_stop(self):
        self.stop()
        self.open_menu()
        self.play()
        time.sleep(.1)
        self.assertIsNone(self.prop(MENU))

    def test_a_menu_stays_when_the_same_episode_is_loaded_again(self):
        # Another quality or codec: the file is replaced, without a stop.
        self.open_menu()
        self.wait(lambda: self.prop(PAGE) == 'menu', 'the menu as a page')
        self.play('replace')
        time.sleep(.1)
        self.assertEqual(self.prop(MENU), 'test')
        self.assertTrue(self.bindings())
        self.assertEqual(self.prop(PAGE), 'menu')
        self.command('script-message', 'close-menu', 'test')
        self.wait(lambda: not self.prop(PAGE), 'the end of the page')
        self.assertIsNone(self.prop(MENU))

    MESSAGES = ('osd-align-x', 'osd-align-y', 'osd-margin-x', 'osd-margin-y', 'osd-scale',
                'osd-bar-align-x', 'osd-bar-align-y', 'osd-bar-w', 'osd-bar-h')

    def test_messages_of_mpv_stand_in_the_small_video(self):
        home = {name: self.prop(name) for name in self.MESSAGES}
        self.command('script-binding', 'tigerest_uosc_probe/settings')
        self.wait(lambda: self.prop(PAGE) == 'set', 'the settings')
        self.wait(lambda: float(self.prop('osd-scale')) < .65, 'the small video')
        left, top, right, bottom = self.prop('user-data/tigerest/stage/rect')['clip']

        def inside():
            x, y = float(self.prop('osd-margin-x')) / 1280, float(self.prop('osd-margin-y')) / 720
            self.assertTrue(left < x < left + .02 and top < y < top + .03, (x, y, left, top))
            self.assertAlmostEqual(float(self.prop('osd-scale')), .64, delta=.01)
        inside()
        for along, size, start, end in (('x', 'w', left, right), ('y', 'h', top, bottom)):
            # Set after the scale, one by one.
            def inside_too():
                part = float(self.prop('osd-bar-' + size)) / 100
                begin = (float(self.prop('osd-bar-align-' + along)) + 1) / 2 * (1 - part)
                return start < begin and begin + part < end
            self.wait(inside_too, 'the bar in the small video, along ' + along)
        # uosc itself moves the margins when its bar comes and goes. That is where they go back to.
        self.command('set', 'osd-margin-y', '99')
        self.wait(lambda: self.prop('osd-margin-y') != '99', 'the place in the video again')
        inside()
        # It writes both, also the one that is what it was before the page.
        self.command('set', 'osd-margin-x', home['osd-margin-x'])
        self.wait(lambda: self.prop('osd-margin-x') != home['osd-margin-x'], 'the place in the video once more')
        inside()
        # Or one that is what the page had before the video changed its shape.
        before = self.prop('osd-margin-x')
        self.command('set', 'video-aspect-override', '4:3')
        self.wait(lambda: self.prop('osd-margin-x') != before, 'the place in the narrower video')
        place = self.prop('osd-margin-x')
        self.command('set', 'osd-margin-x', before)
        self.wait(lambda: self.prop('osd-margin-x') == place, 'the place in the narrower video again')
        self.command('script-binding', 'tigerest_uosc_probe/settings')
        self.wait(lambda: self.prop(PAGE) == '', 'the end of the page')
        self.wait(lambda: self.prop('osd-margin-y') == '99', 'the margin')
        self.assertEqual({name: self.prop(name) for name in self.MESSAGES}, dict(home, **{'osd-margin-y': '99'}))

    def test_an_upright_video_leaves_room_at_the_end_of_an_episode(self):
        def clip():
            return self.prop('user-data/tigerest/stage/rect').get('clip')
        self.command('script-message', 'tigerest-test-page', 'next')
        self.wait(lambda: clip() and self.prop('scale') != 'bilinear', 'the page')
        for shape in ('4:3', '9:16'):
            before = clip()
            self.command('set', 'video-aspect-override', shape)
            self.wait(lambda: clip() != before, 'the video in its new shape')
            left, _, right, bottom = clip()
            if shape == '4:3':
                self.assertAlmostEqual(right - left, .25, places=4)
            # The card with the count ends at 903 of 1080, and so does the one under the video.
            self.assertLess(bottom * 1080, 903 - 190, shape)

    def test_the_scalers_come_back_after_a_move(self):
        # On the way they are plain ones. Without a cscale of its own the video would keep that one.
        home = {name: self.prop(name) for name in ('scale', 'dscale', 'cscale')}
        self.assertEqual(home['cscale'], '')
        for page in ('set', ''):
            self.command('script-binding', 'tigerest_uosc_probe/settings')
            self.wait(lambda: {self.prop(name) for name in home} == {'bilinear'}, 'the way')
            self.wait(lambda: self.prop(PAGE) == page and self.prop('scale') == home['scale'], 'the end of it')
            time.sleep(.1)
            self.assertEqual({name: self.prop(name) for name in home}, home)


if __name__ == '__main__':
    unittest.main()
