"""Prepared TensorRT RIFE graph. Playback never compiles or downloads an engine."""
from array import array
from fractions import Fraction
from math import exp, isfinite
from pathlib import Path
from threading import RLock
import vapoursynth as vs


class CfrTiming:
    """Accepts source durations that stay on a constant frame rate (as interpolate_vfg.vpy).

    A stall is not a variable frame rate. While playback stalls (the video
    window is resized, the clock changes, the GPU is busy for a moment) mpv
    discards source frames: the frame before the hole then carries the hole's
    length (249 ms where 41.7 was due, 2026-11-17), and the one after it may
    come without a duration at all. accept() answers GAP for the long frame and
    UNTIMED for one without a duration, and counts on from the next. Frames
    next to each other are one stall; a fifth within 240 source frames, or a
    duration off the rate by less than a frame, ends it for good.
    """

    GAP = 'gap'
    UNTIMED = 'untimed'
    SPAN = 240
    STALLS = 4

    def __init__(self, fps):
        self.lock = RLock()
        self.expected = 1 / fps
        self.next = 0
        self.pending = {}
        self.error = 0.
        self.count = 0
        self.accepted = True
        self.holes = {}

    def accept(self, index, duration):
        """duration is None where mpv gave the frame none."""
        with self.lock:
            if not self.accepted:
                return False
            # Every output frame of a source frame asks, in any order.
            if index in self.holes:
                return self.holes[index]
            if duration is None or abs(float(duration - self.expected)) > 1.1e-3:
                if duration is not None and float(duration) < float(self.expected) * 1.9:
                    self.accepted = False
                    return False
                self.holes = {at: verdict for at, verdict in self.holes.items() if abs(index - at) < self.SPAN}
                self.holes[index] = self.UNTIMED if duration is None else self.GAP
                frames = sorted(self.holes)
                stalls = 1 + sum(1 for before, after in zip(frames, frames[1:]) if after - before > 3)
                if stalls > self.STALLS:
                    self.accepted = False
                    return False
                self.next = max(self.next, index + 1)
                self.pending = {key: value for key, value in self.pending.items() if key >= self.next}
                self.error, self.count = 0., 0
                return self.holes[index]
            if index < self.next:
                return True
            if index > self.next + 120:
                self.next = index
                self.pending.clear()
                self.error, self.count = 0., 0
            self.pending[index] = duration
            # Concurrent callbacks may revisit frames or arrive out of order.
            # Accumulate each contiguous source duration once.
            while self.next in self.pending:
                self.error += float(self.pending.pop(self.next) - self.expected)
                self.next += 1
                self.count += 1
                self.accepted = abs(self.error) <= 1.1e-3 + self.count * 1e-6
                if not self.accepted:
                    return False
                if self.count == 120:
                    self.error, self.count = 0., 0
            return self.accepted


# Scene cuts are judged on the picture an SDR grade of the same frames would
# show. PQ and HLG code values squeeze differences: on an anime episode's HDR10
# twin all 19 cuts of 2.5 minutes read below 0.25. For those transfers each RGB
# value becomes display light over 203 nits (BT.2408 HDR reference white),
# clipped to 1, then the 1/2.4 power; the 19 cuts then read as in SDR. The Core
# ML and VFG plugins use the same mapping (InterpolationCutSignal.h).
CUT_TRANSFERS = (16, 18)


def cut_signal(value, transfer):
    if transfer not in CUT_TRANSFERS:
        return value
    v = min(max(value, 0.), 1.)
    if transfer == 16:
        p = v ** (1 / 78.84375)
        nits = (max(p - 0.8359375, 0.) / (18.8515625 - 18.6875 * p)) ** (1 / 0.1593017578125) * 10000
    else:
        scene = v * v / 3 if v <= 0.5 else (exp((v - 0.55991073) / 0.17883277) + 0.28466892) / 12
        nits = scene ** 1.2 * 1000
    return min(nits / 203, 1.) ** (1 / 2.4)


def pixel_range(props):
    if '_Range' in props:
        return props['_Range']
    legacy = props.get('_ColorRange', -1)
    return 1 - legacy if legacy in (0, 1) else -1


def rife_inputs(clip):
    """Immutable coordinate planes without upstream's Python per-pixel loop."""
    core = vs.core
    blank = core.std.BlankClip(clip, format=vs.GRAYS, length=1, keep=True)

    def coordinate(horizontal):
        stored = []
        def fill(n, f):
            if stored:
                return stored[0]
            output = f.copy()
            stride = output.get_stride(0)
            target = memoryview(output[0]).cast('B')
            if horizontal:
                row = array('f', (2*x/(clip.width-1)-1 for x in range(clip.width))).tobytes()
                for y in range(clip.height):
                    target[y*stride:y*stride+len(row)] = row
            else:
                for y in range(clip.height):
                    row = array('f', [2*y/(clip.height-1)-1]) * clip.width
                    target[y*stride:y*stride+clip.width*4] = row.tobytes()
            stored.append(output)
            return output
        return core.std.ModifyFrame(blank, clips=blank, selector=fill).std.Loop(times=clip.num_frames)

    return [coordinate(True), coordinate(False),
            core.std.BlankClip(clip, format=vs.GRAYS, color=2/(clip.width-1), keep=True),
            core.std.BlankClip(clip, format=vs.GRAYS, color=2/(clip.height-1), keep=True)]


def build_rife_filter(source, options):
    core = vs.core
    if source.format is None or not 2 <= source.width <= 3840 or not 2 <= source.height <= 2160:
        raise ValueError('RIFE requires a constant video format up to 3840x2160')
    fps = Fraction(int(options['fps_num']), int(options['fps_den']))
    if not 0 < fps <= Fraction(60001, 1000):
        raise ValueError('Unsupported RIFE frame rate')
    factor = options.get('factor', 2)
    if (type(factor) not in (int, float) or not 1.5 <= factor <= 15
            or not isfinite(factor) or factor * 2 != int(factor * 2)):
        raise ValueError('RIFE requires a finite half-step factor from 1.5 to 15')
    factor = Fraction(factor)
    factor_num, factor_den = factor.numerator, factor.denominator
    implementation = options.get('implementation', 1)
    if type(implementation) is not int or implementation not in (1, 2):
        raise ValueError('Unsupported RIFE model implementation')
    alignment = options.get('alignment', 1 if implementation == 2 else 128)
    if not ((implementation == 1 and alignment in (32, 64, 128)) or (implementation == 2 and alignment == 1)):
        raise ValueError('Unsupported RIFE model alignment')
    streams = options.get('num_streams', 1)
    if type(streams) is not int or not 1 <= streams <= 4:
        raise ValueError('Unsupported RIFE inference stream count')
    engine = Path(options['engine_path'])
    if not engine.is_file() or engine.stat().st_size < 1024:
        raise ValueError('A complete prepared RIFE engine is required')
    streaming = bool(options.get('streaming', True))
    timing = CfrTiming(fps)
    frame_count = (source.num_frames * factor_num + factor_den - 1) // factor_den

    def sample(clip):
        # Interleaving by the numerator first would exceed VS's signed frame
        # limit for mpv's virtual input at factors above 8x. Sample a block of
        # one/two source frames directly, before constructing any inference.
        if factor_den == 1:
            return core.std.Interleave([clip] * factor_num, modify_duration=False)
        paired = clip + clip[-1:] if clip.num_frames % 2 else clip
        phases = [core.std.SelectEvery(paired, cycle=2, offsets=i, modify_duration=False)
                  for i in range(2)]
        return core.std.Interleave([phases[i * factor_den // factor_num]
            for i in range(factor_num)], modify_duration=False)[:frame_count]

    original = sample(source)
    output_fps = fps * factor
    template = core.std.BlankClip(source, length=original.num_frames,
                                  fpsnum=output_fps.numerator, fpsden=output_fps.denominator, keep=True)
    neighbour = source[1:] + source[-1:] if source.num_frames > 1 else source
    next_props = sample(neighbour)
    disabled = None
    bypasses = {}
    generated = None
    statistics = {}
    conversions = {}
    graph_lock = RLock()

    def length(props):
        num, den = props.get('_DurationNum', 0), props.get('_DurationDen', 0)
        return Fraction(num, den) if num > 0 and den > 0 else None

    def is_last(n, props):
        return (props.get('_TigerestLastFrame') == 1 if streaming
                else n * factor_den // factor_num == source.num_frames - 1)

    def stamp(clip, synthesized, reason=''):
        clip = core.std.RemoveFrameProps(clip, props=['_TigerestRifeTimeMs'])
        clip = core.std.SetFrameProps(clip, _TigerestRifeSynthesized=synthesized,
                                     _TigerestRifeTimingAvailable=0, _TigerestRifeReason=reason)
        normalize = reason in ('', 'cut', 'eof')

        def duration(n, f):
            output = f[0].copy()
            props = f[1].props
            phase = n * factor_den % factor_num
            span = min(factor_den, factor_num - phase)
            if not is_last(n, props) and len(f) == 2:
                span = factor_den
            if normalize:
                value = Fraction(span, factor_num) / fps
            else:
                # A frame mpv gave no duration has only the frame rate to go by.
                own = length(props) or (1 / fps if reason == CfrTiming.UNTIMED else None)
                if own is None:
                    return output
                value = own * span / factor_num
                if len(f) == 3:
                    value += (length(f[2].props) or 1 / fps) * (factor_den - span) / factor_num
            output.props['_DurationNum'] = value.numerator
            output.props['_DurationDen'] = value.denominator
            return output

        current = core.std.ModifyFrame(template, clips=[clip, original], selector=duration)
        if normalize or factor_den == 1:
            return current
        crossing = core.std.ModifyFrame(template, clips=[clip, original, next_props], selector=duration)

        def choose_duration(n, f):
            # A fractional slot can span two source durations during bypass.
            # Keep this lookahead lazy, especially for a streaming EOF frame.
            can_look_ahead = (f.props.get('_TigerestLastFrame') == 0 if streaming
                              else not is_last(n, f.props))
            if n * factor_den % factor_num + factor_den > factor_num and can_look_ahead:
                return crossing
            return current

        return core.std.FrameEval(template, eval=choose_duration, prop_src=original)

    def bypass(reason=''):
        if reason not in bypasses:
            bypasses[reason] = stamp(original, 0, reason)
        return bypasses[reason]

    def eligibility(index, props):
        if props.get('_TigerestColorKnown', 1) == 0:
            return 'unknown-color'
        transfer = props.get('_Transfer', -1)
        # HDR10 (PQ, 16) and HLG (18) with BT.2020 (9) are interpolated as
        # decoded, on the PQ/HLG signal, like SDR's gamma signal; only the cut
        # test maps them (cut_signal). Dolby Vision is turned away by the
        # player before this script.
        matrices = (0,) if source.format.color_family == vs.RGB else (1, 5, 6, 9)
        if (props.get('_Matrix', -1) not in matrices or pixel_range(props) not in (0, 1)
                or transfer not in (1, 6, 13, 16, 18) or props.get('_Primaries', -1) not in (1, 5, 6, 9)
                or props.get('_ChromaLocation', 0) not in range(6)):
            return 'unknown-color'
        if props.get('_FieldBased', -1) != 0:
            return 'interlaced'
        verdict = timing.accept(index, length(props))
        if verdict in (CfrTiming.GAP, CfrTiming.UNTIMED):
            return verdict
        if not verdict:
            return 'vfr'
        if streaming and props.get('_TigerestLastFrame', -1) not in (0, 1):
            return 'runtime-eof-missing'
        return ''

    def into_gap(clip):
        # The slot of a fractional factor that ends in the frame before a hole has its share of the hole.
        def duration(n, f):
            output = f[0].copy()
            span = factor_num - n * factor_den % factor_num
            value = (length(f[1].props) or 1 / fps) * span / factor_num
            value += (length(f[2].props) or 1 / fps) * (factor_den - span) / factor_num
            output.props['_DurationNum'] = value.numerator
            output.props['_DurationDen'] = value.denominator
            return output

        return core.std.ModifyFrame(template, clips=[clip, original, next_props], selector=duration)

    def disable(reason):
        nonlocal disabled
        disabled = reason
        return bypass(reason)

    # Nodes are constructed after metadata qualification. They remain lazy:
    # scene statistics cannot request a neighbour until the EOF check succeeds.
    rgb = core.resize.Bicubic(source, format=vs.RGBH if implementation == 2 else vs.RGBS, range=1)

    def scene_stats(transfer):
        key = transfer if transfer in CUT_TRANSFERS else 0
        with graph_lock:
            if key not in statistics:
                left = rgb
                if key:
                    # Every fourth pixel of every fourth row, point-sampled (the
                    # mean of a sample, as the plugins measure), through a 16-bit
                    # table. A full-size copy for the statistic held 1080p HDR10
                    # playback at 0.6x real time; an Expr with the formula cost
                    # 49 ms a frame.
                    sampled = core.resize.Point(source, width=max(source.width // 4, 1),
                                                height=max(source.height // 4, 1), format=vs.RGB48, range=1)
                    left = core.std.Lut(sampled, lut=[round(cut_signal(code / 65535, key) * 65535)
                                                      for code in range(65536)])
                right = left[1:] + left[-1:] if source.num_frames > 1 else left
                statistics[key] = [sample(stat) for stat in
                                   (core.std.PlaneStats(left, right, plane=p) for p in range(3))]
            return statistics[key]

    def prediction(matrix, color_range, chroma):
        # VS evaluates multiple output frames concurrently. Native model
        # creation releases the GIL, so the lazy graph needs its own lock.
        with graph_lock:
            return prediction_locked(matrix, color_range, chroma)

    def prediction_locked(matrix, color_range, chroma):
        nonlocal generated
        if generated is None:
            width = ((source.width + alignment - 1) // alignment) * alignment
            height = ((source.height + alignment - 1) // alignment) * alignment
            padded = rgb
            if width != source.width or height != source.height:
                padded = core.std.AddBorders(rgb, right=width-source.width, bottom=height-source.height,
                                              color=[0., 0., 0.])
            next_padded = padded[1:] + padded[-1:] if source.num_frames > 1 else padded
            left = sample(padded)
            right = sample(next_padded)
            # One inference context covers all timepoints. Original slots and
            # EOF slots are never requested from this node by FrameEval.
            timepoints = core.std.Interleave([core.std.BlankClip(padded, length=1,
                format=vs.GRAYH if implementation == 2 else vs.GRAYS,
                color=(i * factor_den % factor_num) / factor_num, keep=True) for i in range(factor_num)])
            timepoints = core.std.Loop(timepoints,
                times=(source.num_frames + factor_den - 1) // factor_den)[:frame_count]
            inputs = [left, right, timepoints]
            if implementation == 1:
                inputs += rife_inputs(left)
            generated = core.trt.Model(inputs,
                                      engine_path=str(engine), device_id=int(options.get('device_id', 0)),
                                      use_cuda_graph=True, num_streams=streams)
            if width != source.width or height != source.height:
                generated = core.std.CropAbs(generated, width=source.width, height=source.height)
        key = (matrix, color_range, chroma)
        if key not in conversions:
            converted = core.resize.Bicubic(generated, format=source.format.id, matrix=matrix,
                                            range=color_range, chromaloc=chroma, dither_type='ordered')
            conversions[key] = stamp(converted, 1)
        return conversions[key]

    def choose(n, f):
        if disabled:
            return bypass(disabled)
        props = f.props
        index, phase = divmod(n * factor_den, factor_num)
        reason = eligibility(index, props)
        if reason in (CfrTiming.GAP, CfrTiming.UNTIMED):
            # Source frames went missing around this one: repeat it for as
            # long as it stands and generate again from the next.
            return bypass(reason)
        if reason:
            return disable(reason)
        if phase == 0:
            return bypass()
        if is_last(n, props):
            return bypass('eof')
        matrix, color_range = props['_Matrix'], pixel_range(props)
        chroma = props.get('_ChromaLocation', 0)

        def check_neighbour(n, f):
            reason = eligibility(n * factor_den // factor_num + 1, f.props)
            # A gap begins with the neighbour, not before it.
            if reason and reason not in (CfrTiming.GAP, CfrTiming.UNTIMED):
                return disable(reason)

            def check_cut(n, f):
                if sum(frame.props['PlaneStatsDiff'] for frame in f) / 3 >= 0.25:
                    return bypass('cut')
                return prediction(matrix, color_range, chroma)

            output = core.std.FrameEval(template, eval=check_cut, prop_src=scene_stats(props.get('_Transfer', -1)))
            return into_gap(output) if reason == CfrTiming.GAP and phase + factor_den > factor_num else output

        return core.std.FrameEval(template, eval=check_neighbour, prop_src=next_props)

    output = core.std.FrameEval(template, eval=choose, prop_src=original)
    if options.get('monitor', True):
        if not hasattr(core, 'tigerest'):
            core.std.LoadPlugin(path=options['plugin_path'])
        output = core.tigerest.Monitor(output, session=int(options.get('session', 0)),
                                      factor=factor_num, factor_den=factor_den)
    return output
