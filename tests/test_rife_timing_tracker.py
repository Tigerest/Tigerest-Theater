"""Exercise the graph's timing tracker without loading Python/VS/GPU DLLs."""
import ast
from fractions import Fraction
from pathlib import Path
from threading import Event, RLock, Thread, local
import unittest


class TimingTrackerTests(unittest.TestCase):
    def test_concurrent_duplicate_source_duration_is_counted_once(self):
        path = Path(__file__).resolve().parents[1] / 'resources/mpv/rife/trt_pipeline.py'
        source = ast.parse(path.read_text(encoding='utf-8'))
        tracker = next(node for node in source.body if isinstance(node, ast.ClassDef) and node.name == 'CfrTiming')
        namespace = {'RLock': RLock}
        exec(compile(ast.Module(body=[tracker], type_ignores=[]), str(path), 'exec'), namespace)
        timing = namespace['CfrTiming'](Fraction(30))
        entered, release = Event(), Event()
        calls = local()
        results = []
        class PausedDuration(Fraction):
            def __sub__(self, value):
                calls.n = getattr(calls, 'n', 0) + 1
                if calls.n == 2:
                    entered.set()
                    release.wait(3)
                return super().__sub__(value)
        duration = PausedDuration(34, 1000)
        first = Thread(target=lambda: results.append(timing.accept(0, duration)))
        second = Thread(target=lambda: results.append(timing.accept(0, duration)))
        first.start()
        try:
            self.assertTrue(entered.wait(2))
            second.start()
            # The first callback is paused after taking the pending item.
            # A second callback must wait until that complete update finishes.
            second.join(.1)
        finally:
            release.set()
            first.join(3)
            if second.ident:
                second.join(3)
        self.assertFalse(first.is_alive() or second.is_alive())
        self.assertEqual(results, [True, True])
        self.assertEqual(timing.next, 1)
        self.assertEqual(timing.count, 1)
        self.assertAlmostEqual(timing.error, float(duration - Fraction(1, 30)))


class StallTests(unittest.TestCase):
    """A stall leaves holes in the source; it is not a variable frame rate. The
    RIFE and VFG scripts are loaded by different hosts and carry one rule each."""

    SCRIPTS = ('resources/mpv/rife/trt_pipeline.py', 'resources/mpv/vfg/interpolate_vfg.vpy')
    DUE = Fraction(1001, 24000)
    MEASURED = Fraction(41708, 1000000)

    def trackers(self):
        for script in self.SCRIPTS:
            path = Path(__file__).resolve().parents[1] / script
            source = ast.parse(path.read_text(encoding='utf-8'))
            tracker = next(node for node in source.body if isinstance(node, ast.ClassDef) and node.name == 'CfrTiming')
            namespace = {'RLock': RLock}
            exec(compile(ast.Module(body=[tracker], type_ignores=[]), str(path), 'exec'), namespace)
            with self.subTest(script=script):
                yield namespace['CfrTiming']

    def test_generation_goes_on_after_a_stall(self):
        for tracker in self.trackers():
            timing = tracker(1 / self.DUE)
            for index in range(10):
                self.assertIs(timing.accept(index, self.MEASURED), True)
            for _ in range(5):      # every output frame of the source frame asks
                self.assertEqual(timing.accept(10, Fraction(249, 1000)), 'gap')
            self.assertEqual(timing.accept(11, None), 'untimed')
            for index in range(12, 400):
                self.assertIs(timing.accept(index, self.MEASURED), True)
            self.assertEqual(timing.accept(10, Fraction(249, 1000)), 'gap')
            self.assertTrue(timing.accepted)

    def test_a_variable_rate_is_still_turned_away(self):
        for tracker in self.trackers():
            timing = tracker(1 / self.DUE)
            self.assertIs(timing.accept(0, self.MEASURED), True)
            self.assertIs(timing.accept(1, Fraction(1, 30)), False)
            self.assertIs(timing.accept(2, self.MEASURED), False)

    def test_frequent_holes_end_it(self):
        for tracker in self.trackers():
            timing = tracker(1 / self.DUE)
            answers = [timing.accept(index, Fraction(125, 1000) if index % 20 == 19 else self.MEASURED) for index in range(120)]
            self.assertEqual(answers.count('gap'), 4)
            self.assertIs(answers[99], False)
            self.assertIs(answers[-1], False)


if __name__ == '__main__':
    unittest.main()
