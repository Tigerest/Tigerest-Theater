"""What interpolate_rifecpp.vpy asks of VapourSynth, with a stand-in for it: no GPU and no rife.cpp needed."""
import json
from pathlib import Path
import sys
import types
import unittest

SCRIPT = Path(__file__).resolve().parents[1]/'resources/mpv/rife/interpolate_rifecpp.vpy'


class Core:
    def __init__(self):
        self.calls = []
        self.std = types.SimpleNamespace(LoadPlugin=self.load)

    def load(self, path):
        self.calls.append(('load', path))
        name, function = {'rifecpp.dll': ('rifecpp', 'RIFE'), 'tigerest-rife-vs.dll': ('tigerest', 'Monitor')}[path.split('/')[-1]]
        setattr(self, name, types.SimpleNamespace(**{function: lambda clip, **options: self.make(function, clip, options)}))

    def make(self, function, clip, options):
        self.calls.append((function, clip, options))
        return types.SimpleNamespace(name=function, set_output=lambda: self.calls.append(('output', function)))


class RifeCppScriptTests(unittest.TestCase):
    def run_script(self, core, factor, clip=types.SimpleNamespace(width=1920, height=1080)):
        module = types.ModuleType('vapoursynth')
        module.core = core
        known = sys.modules.get('vapoursynth')
        sys.modules['vapoursynth'] = module
        try:
            exec(compile(SCRIPT.read_text(encoding='utf-8'), str(SCRIPT), 'exec'),
                 {'video_in': clip, 'user_data': json.dumps({'factor': factor, 'session': 7, 'plugin_path': 'app/tigerest-rife-vs.dll',
                  'rife_cpp_path': '扩展/rifecpp.dll', 'counters_path': 'counters.json'})})
        finally:
            if known is None:
                del sys.modules['vapoursynth']
            else:
                sys.modules['vapoursynth'] = known

    def test_half_step_factors_reach_plugin_and_monitor(self):
        for factor, num, den in ((2, 2, 1), (2.5, 5, 2), (15, 15, 1)):
            with self.subTest(factor=factor):
                core = Core()
                self.run_script(core, factor)
                self.assertEqual(core.calls[:2], [('load', '扩展/rifecpp.dll'), ('load', 'app/tigerest-rife-vs.dll')])
                name, clip, options = core.calls[2]
                self.assertEqual((name, clip.height, options['factor_num'], options['factor_den']), ('RIFE', 1080, num, den))
                self.assertEqual(options['level'], 'quality')
                self.assertEqual(options['gpu_id'], 0)  # A failed GPU check must never start CPU inference.
                self.assertEqual(options['status'], 'counters.json')
                self.assertTrue(0 < options['realtime'] < 1)
                self.assertEqual(core.calls[3][1].name, 'RIFE')
                self.assertEqual(core.calls[3][2], {'session': 7, 'factor': num, 'factor_den': den})
                self.assertEqual(core.calls[4], ('output', 'Monitor'))

    def test_4k_leaves_the_gpu_time_to_draw(self):
        for width, height, level in ((3840, 2160, 'max-480/3'), (3840, 1600, 'max-480/3'), (2560, 1440, 'quality')):
            with self.subTest(width=width, height=height):
                core = Core()
                self.run_script(core, 2.5, types.SimpleNamespace(width=width, height=height))
                self.assertEqual(core.calls[2][2]['level'], level)

    def test_loaded_plugins_are_not_loaded_again(self):
        core = Core()
        self.run_script(core, 2)
        self.run_script(core, 2)
        self.assertEqual(sum(call[0] == 'load' for call in core.calls), 2)


if __name__ == '__main__':
    unittest.main()
