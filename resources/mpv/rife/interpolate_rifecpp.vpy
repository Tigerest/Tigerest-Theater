"""Windows mpv bridge for rife.cpp: a VapourSynth plugin that runs RIFE with Vulkan.

The plugin divides each source frame's own duration, shows the frame before a
shot change until the change, and takes a faster level of its model, or leaves
frames out, where the GPU has no time. Rates, sizes and colour tags were
checked by the player before this script.
"""
from fractions import Fraction
import json
import vapoursynth as vs

core = vs.core
options = json.loads(user_data)
factor = Fraction(options['factor'])
core.num_threads = 4
core.max_cache_size = 1024
if not hasattr(core, 'rifecpp'):
    core.std.LoadPlugin(path=options['rife_cpp_path'])
if not hasattr(core, 'tigerest'):
    core.std.LoadPlugin(path=options['plugin_path'])
# realtime: the share of the playing time the GPU may spend on new frames.
output = core.rifecpp.RIFE(video_in, factor_num=factor.numerator, factor_den=factor.denominator,
                           realtime=0.7, status=options['counters_path'])
core.tigerest.Monitor(output, session=int(options['session']), factor=factor.numerator,
                      factor_den=factor.denominator).set_output()
