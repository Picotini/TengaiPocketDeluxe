#!/usr/bin/env python3
"""Render / check the frames dumped by tb_bgm_overlay.

usage: check.py DUMP_DIR [--scen N] [--png OUT_DIR] [--horizontal]

Each dump is 320*224 bytes (0 none, 1 box, 2 ink) in RAW core orientation. For the
vertical games the raw frame is turned a quarter: upright(u, v) = raw(x = 319 - v, y = u)
(the inverse of the mapping the overlay uses, VERT_ORIENT = 0), so the check also
proves the text reads upright once the scaler (rotation 270) has turned the picture.
"""
import sys, os
import numpy as np
from PIL import Image

d = sys.argv[1]
scen = int(sys.argv[sys.argv.index('--scen') + 1]) if '--scen' in sys.argv else 0
png = sys.argv[sys.argv.index('--png') + 1] if '--png' in sys.argv else None
horiz = '--horizontal' in sys.argv

def load(n):
    raw = np.frombuffer(open(f'{d}/f{n}.bin', 'rb').read(), dtype=np.uint8).reshape(224, 320)
    if horiz:
        return raw
    up = np.zeros((320, 224), np.uint8)       # [v][u]
    for v in range(320):
        up[v, :] = raw[:, 319 - v]            # u = y, x = 319 - v
    return up

def bbox(img):
    ys, xs = np.nonzero(img)
    if len(ys) == 0:
        return None
    return xs.min(), ys.min(), xs.max(), ys.max()

def render(img, scale=4):
    pal = {0: (40, 90, 140), 1: (10, 22, 35), 2: (255, 255, 255)}
    out = np.zeros(img.shape + (3,), np.uint8)
    for k, c in pal.items():
        out[img == k] = c
    return Image.fromarray(out).resize((img.shape[1] * scale, img.shape[0] * scale), Image.NEAREST)

nfr = len([f for f in os.listdir(d) if f.endswith('.bin')])
fr = [load(n) for n in range(nfr)]
vis = [n for n in range(nfr) if (fr[n] != 0).any()]
print('visible frames:', vis[0], '..', vis[-1], f'({len(vis)})')

errs = []
H, W = fr[0].shape
def expect(cond, msg):
    if not cond:
        errs.append(msg); print('FAIL:', msg)
    else:
        print('ok  :', msg)

if scen == 0:
    # slide-in: first visible frame right after the command
    left = {n: bbox(fr[n] != 0) for n in vis}
    rest = [n for n in vis if left[n][0] == 2]
    print('rest frames:', rest[0], '..', rest[-1], f'({len(rest)})')
    expect(len(rest) in range(238, 244), f'rest lasts {len(rest)} frames (~4 s at 59.9 Hz = 240)')
    sl = [left[n][2] for n in vis if n < rest[0]]   # right edge: the left edge is clipped at 0 while entering
    expect(sl == sorted(sl) and sl[0] < 80, f'slide-in monotonic, {len(sl)} frames, speed decreasing')
    steps = [int(v) for v in np.diff(sl + [145])]
    expect(all(steps[i] >= steps[i + 1] for i in range(len(steps) - 1)), f'slide-in decelerates: steps {list(steps)}')
    so = [left[n][0] for n in vis if n > rest[-1]]
    st = [int(v) for v in np.diff([2] + so)]
    expect(all(st[i] <= st[i + 1] for i in range(len(st) - 1)) and len(so) < 20, f'slide-out accelerates in {len(so)} frames: steps {list(st)}')
    r = rest[len(rest) // 2]
    bb = bbox(fr[r] != 0)
    print('box bbox at rest (u0,v0,u1,v1):', bb)
    expect(bb[0] == 2, f'left margin = {bb[0]} px (expected 2)')
    expect(H - 1 - bb[3] == 2, f'bottom margin = {H - 1 - bb[3]} px (expected 2)')
    expect(bb[3] - bb[1] + 1 == 16, 'block is 16 px high (2 lines)')
    expect(bb[2] - bb[0] + 1 == 18 * 8, f'block width {bb[2]-bb[0]+1} px = 18 chars (prefix 4 + "Masaki Izutani"... / "Rising Sun")')
    if png:
        os.makedirs(png, exist_ok=True)
        render(fr[r]).save(f'{png}/rest.png')
        render(fr[r][H - 40:, :], 8).save(f'{png}/rest_zoom.png')
        for k in (rest[0] - 14, rest[0] - 8, rest[0] - 3):
            render(fr[k][H - 40:, :], 4).save(f'{png}/slide_in_{k}.png')
        render(fr[rest[-1] + 5][H - 40:, :], 4).save(f'{png}/slide_out.png')
else:
    # 0x21 at frame 3 (rest ...), 0x30 at frame 20 replaces it, 0x30 again at frame 60 (same: only re-arms), 0x05 ignored
    wide = {n: bbox(fr[n] != 0) for n in vis}
    w20 = [wide[n][2] - wide[n][0] + 1 for n in vis if 70 <= n <= 100]
    expect(set(w20) == {27 * 8}, f'frames 70-100 show "In The Name of Strikers" block ({set(w20)} px = 27 chars)')
    expect(vis[-1] == 129, 'still visible at frame 129 (0x30 re-sent at 60 re-armed the rest timer; 0x05 ignored)')
    expect(wide[100][0] == 2, 'at rest at frame 100 (no restart slide)')
    if png:
        os.makedirs(png, exist_ok=True)
        render(fr[80][H - 40:, :], 4).save(f'{png}/in_the_name.png')

if errs:
    sys.exit(1)
print('ALL PASS')
