"""Makes 妹抖酱's moving pictures for the phone and the television: python wait_figures.py [bbq oven ...]

From the pairs in native/home-art/wait to app/src/main/res/raw/wait_*.webp, one breath each (1.6 s, 48 pictures): the feet
stay, she is wider and lower by 3 % and then narrower and higher, her head leans a quarter of a breath behind, and the two
pictures of a pair change where she is widest and where she is highest; she who runs changes twice as often. Android plays
them on its drawing thread (WaitFigure.kt), which goes on while the main thread waits for the player. Needs Pillow.
"""
import math, pathlib, sys
from PIL import Image

root = pathlib.Path(__file__).resolve().parents[2]
SOURCE, FEET = 448, 448 * .975          # the pairs, and where the feet stand in them
SIZE, GROUND, PICTURES, BREATH = 480, 474, 48, 1600

def moving(name):
    pair = [Image.open(root / f'native/home-art/wait/{name}-{which}.png').convert('RGBa') for which in 'ab']
    for index in range(PICTURES):
        turn = index / PICTURES; swing = .030 * math.sin(2 * math.pi * turn)
        wide, high, lean = 1 + swing, 1 - swing, .018 * math.sin(2 * math.pi * turn - math.pi / 2)
        back = (1 / wide, lean / wide, (-SIZE / 2 - lean * GROUND) / wide + SOURCE / 2, 0, 1 / high, -GROUND / high + FEET)
        yield pair[index * (4 if name == 'run' else 2) // PICTURES % 2].transform((SIZE, SIZE), Image.AFFINE, back, Image.BICUBIC).convert('RGBA')

for name in sys.argv[1:] or ['bbq', 'oven', 'carry', 'curtain', 'run', 'popcorn']:
    first, *others = moving(name); file = root / f'android/app/src/main/res/raw/wait_{name}.webp'
    times = [round((i + 1) * BREATH / PICTURES) - round(i * BREATH / PICTURES) for i in range(PICTURES)]
    first.save(file, save_all=True, append_images=others, duration=times, loop=0, quality=55, alpha_quality=40, method=6)
    print(name, file.stat().st_size // 1024, 'KB')
