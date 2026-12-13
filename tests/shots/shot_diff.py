"""Compares two screenshots: python3 tests/shots/shot_diff.py a.png b.png [threshold] [cells]
Prints how many pixels differ by more than the threshold (default 40 of 255 in any channel summed to grey)
and, with a 4th argument, the 40-pixel squares holding more than 25 of them."""
import sys
from PIL import Image, ImageChops
a = Image.open(sys.argv[1]).convert('RGB')
b = Image.open(sys.argv[2]).convert('RGB')
thr = int(sys.argv[3]) if len(sys.argv) > 3 else 40
d = ImageChops.difference(a, b).convert('L').point(lambda v: 255 if v > thr else 0)
n = sum(1 for v in d.getdata() if v)
print(sys.argv[1].split('/')[-1], sys.argv[2].split('/')[-1], 'differing px', n, 'bbox', d.getbbox())
if n and len(sys.argv) > 4:
    w, h = d.size
    px = d.load()
    cells = {}
    for y in range(h):
        for x in range(w):
            if px[x, y]:
                cells[(x // 40, y // 40)] = cells.get((x // 40, y // 40), 0) + 1
    print('  squares:', sorted([(k[0] * 40, k[1] * 40, v) for k, v in cells.items() if v > 25]))
