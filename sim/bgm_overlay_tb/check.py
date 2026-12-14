#!/usr/bin/env python3
"""Check the frames dumped by tb_bgm_overlay against an independent Python model.

usage: check.py DUMP_DIR --scen N [--style STYLE_JSON] [--png OUT_DIR]

Dump format: 4 bytes per RAW pixel of the 320x224 frame: 0 none / 1 outline / 2 glyph,
then R, G, B. For the vertical games the raw frame is turned a quarter;
upright(u, v) = raw(x = 319 - v, y = u) (inverse of VERT_ORIENT = 0).
The model draws the title text with the same font, a 1 px outline (8-neighbourhood),
the row gradient / outline colour, position and margins of bgm_style.json, in the
upright frame, and compares pixel for pixel (flag + colour). Scenario 0 also replays
the whole animation (slide-in, rest, slide-out) frame by frame with the same
quadratic easing and integer arithmetic as the RTL.
"""
import json
import os
import sys

import numpy as np
from PIL import Image

here = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, os.path.join(here, '..', '..', 'tools', 'bgm'))
from font_pressstart2p import FONT_PS2P  # noqa: E402
import gen_bgm_data  # noqa: E402

d = sys.argv[1]
scen = int(sys.argv[sys.argv.index('--scen') + 1]) if '--scen' in sys.argv else 0
png = sys.argv[sys.argv.index('--png') + 1] if '--png' in sys.argv else None
style_path = sys.argv[sys.argv.index('--style') + 1] if '--style' in sys.argv else gen_bgm_data.STYLE_JSON
ST = gen_bgm_data.load_style(style_path)

W, H = 224, 320       # upright frame; 320 x 224 for the horizontal games (scenario 3)
if scen == 3:
    W, H = 320, 224
FONT = [list(r) for r in FONT_PS2P]
FONT[0x7F] = gen_bgm_data.load_icon()
TITLES = {}
for g in json.load(open(os.path.join(here, '..', '..', 'tools', 'bgm', 'bgm_titles.json')))['games']:
    for t in g['tracks']:
        TITLES[(g['game_id'], int(t['cmd'], 0))] = t['title'].split('\n')


def load(n):
    raw = np.frombuffer(open(f'{d}/f{n}.bin', 'rb').read(), dtype=np.uint8).reshape(224, 320, 4)
    if W == 320:                                 # horizontal game: the raw frame is upright
        return raw.copy()
    up = np.zeros((H, W, 4), np.uint8)          # [v][u]
    for v in range(H):
        up[v, :, :] = raw[:, 319 - v, :]
    return up


def width_px(lines):
    return 8 * (2 + max(len(t) for t in lines))


def rest_ofs(lines):
    """u of the first cell's left edge at rest (same formulas as bgm_overlay.sv)."""
    return (W - ST['hmargin'] - width_px(lines)) if ST['from_right'] else (ST['hmargin'] + 1)


def ofs_at(lines, phase, t):
    """Replicates the RTL: displacement = (distance * q) >> 10 with the generated easing table."""
    wp = width_px(lines)
    rest = rest_ofs(lines)
    if phase == 'rest':
        return rest
    if phase == 'in':
        q = gen_bgm_data.q_table(ST['n_in'])[ST['n_in'] - t]
        disp = ((ST['hmargin'] + wp + (1 if ST['from_right'] else 2)) * q) >> 10
        return rest + disp if ST['from_right'] else rest - disp
    q = gen_bgm_data.q_table(ST['n_out'])[t]
    disp = ((W - ST['hmargin']) * q) >> 10
    return rest - disp if ST['from_right'] else rest + disp


def model(lines, ofs):
    """Upright frame (flag, R, G, B) with the block's first cell at u = ofs."""
    nl = len(lines)
    ink = np.zeros((H, W), bool)
    row_of = np.zeros((H, W), np.uint8)
    row0 = (ST['vmargin'] + 1) if ST['top'] else (H - ST['vmargin'] - 1 - 8 * nl)
    for li, text in enumerate(lines):
        cells = [0x7F if li == 0 else 0x20, 0x20] + [ord(c) for c in text]
        for ci, code in enumerate(cells):
            for r in range(8):
                bits = FONT[code][r]
                for c in range(8):
                    if bits >> c & 1:
                        u, v = ofs + ci * 8 + c, row0 + li * 8 + r
                        if 0 <= u < W and 0 <= v < H:
                            ink[v, u] = True
                            row_of[v, u] = r
    pad = np.pad(ink, 1)
    dil = np.zeros_like(ink)
    for dy in range(3):
        for dx in range(3):
            dil |= pad[dy:dy + H, dx:dx + W]
    out = np.zeros((H, W, 4), np.uint8)
    edge = dil & ~ink
    out[edge, 0] = 1
    out[edge, 1:] = ST['edge']
    out[ink, 0] = 2
    grad = np.array(ST['grad'], np.uint8)
    out[ink, 1:] = grad[row_of[ink]]
    return out


def bbox(img):
    ys, xs = np.nonzero(img[:, :, 0])
    return (xs.min(), ys.min(), xs.max(), ys.max()) if len(ys) else None


def render(up, scale=4):
    h, w = up.shape[:2]
    yy, xx = np.mgrid[0:h, 0:w]
    out = np.stack([40 + (xx * 90 // w), 90 + (yy * 60 // h), 150 + ((xx + yy) % 24) * 3], -1).astype(np.uint8)
    m = up[:, :, 0] > 0
    out[m] = up[m][:, 1:]
    return Image.fromarray(out).resize((w * scale, h * scale), Image.NEAREST)


def crop(img):
    return img[:40, :] if ST['top'] else img[-40:, :]


errs = []


def expect(cond, msg):
    print(('ok  : ' if cond else 'FAIL: ') + msg)
    if not cond:
        errs.append(msg)


def margins_ok(img, what):
    bb = bbox(img)
    vm = bb[1] if ST['top'] else H - 1 - bb[3]
    hm = (W - 1 - bb[2]) if ST['from_right'] else bb[0]
    expect(vm == ST['vmargin'] and hm == ST['hmargin'],
           f'{what}: margins vertical {vm} / horizontal {hm} px (expected {ST["vmargin"]} / {ST["hmargin"]})')


nfr = len([f for f in os.listdir(d) if f.endswith('.bin')])
fr = [load(n) for n in range(nfr)]
vis = [n for n in range(nfr) if (fr[n][:, :, 0] != 0).any()]
print('visible frames:', vis[0], '..', vis[-1], f'({len(vis)})')
print('style:', {k: v for k, v in ST.items() if k not in ('grad', 'edge')})

if scen == 0:
    lines = TITLES[(1, 0x21)]
    seq = ([('in', t) for t in range(ST['n_in'])] + [('rest', 0)] * ST['hold'] +
           [('out', t) for t in range(ST['n_out'] + 1)])
    bad = []
    for n in range(nfr):
        i = n - 3                              # the command arrives in frame 3 (t = 0 is drawn off-screen)
        if 0 <= i < len(seq):
            ref = model(lines, ofs_at(lines, *seq[i]))
        else:
            ref = np.zeros((H, W, 4), np.uint8)
        diff = int((ref != fr[n]).any(axis=2).sum())
        if diff:
            bad.append((n, diff))
    expect(not bad, f'all {nfr} frames equal the model (slide-in {ST["n_in"]}, rest {ST["hold"]}, slide-out {ST["n_out"]} frames); mismatches {bad[:6]}')
    rest = [n for n in range(3, nfr) if 0 <= n - 3 < len(seq) and seq[n - 3][0] == 'rest']
    margins_ok(fr[rest[len(rest) // 2]], 'rest')
    print(f'(slide-in {ST["n_in"] * 1000 / 59.92:.0f} ms, rest {ST["hold"] * 1000 / 59.92:.0f} ms, slide-out {ST["n_out"] * 1000 / 59.92:.0f} ms)')
    if png:
        os.makedirs(png, exist_ok=True)
        r = rest[len(rest) // 2]
        render(crop(fr[r]), 8).save(f'{png}/rest_one_line.png')
        for k in (3 + ST['n_in'] // 4, 3 + ST['n_in'] // 2, 3 + 3 * ST['n_in'] // 4):
            render(crop(fr[k]), 4).save(f'{png}/slide_in_{k}.png')
elif scen == 1:
    lines = TITLES[(1, 0x30)]
    expect(vis[-1] == 129, 'still visible at frame 129 (0x30 re-sent at 60 re-armed the timer; 0x05 ignored)')
    ref = model(lines, rest_ofs(lines))
    expect(int((ref != fr[100]).any(axis=2).sum()) == 0, 'frame 100 equals the model of "In The Name of Strikers" (0x21 replaced by 0x30)')
    bb = bbox(fr[100])
    expect(bb[0] >= 0 and bb[2] <= W - 1, f'longest title (25 chars max) stays on screen: u = {bb[0]}..{bb[2]}')
    if png:
        os.makedirs(png, exist_ok=True)
        render(crop(fr[100]), 4).save(f'{png}/longest_s1945.png')
elif scen == 3:
    lines = TITLES[(5, 0x2A)]
    expect(len(lines) == 2, f'Battle K-Road 0x2A is a two-line title {lines}')
    ref = model(lines, rest_ofs(lines))
    expect(int((ref != fr[50]).any(axis=2).sum()) == 0, 'frame 50 equals the model (horizontal game, upright raw frame)')
    margins_ok(fr[50], 'frame 50')
    if png:
        os.makedirs(png, exist_ok=True)
        render(crop(fr[50]), 6).save(f'{png}/horizontal.png')
else:
    lines = TITLES[(2, 0x31)]
    expect(len(lines) == 2, 'Samurai Aces 0x31 is a two-line title')
    ref = model(lines, rest_ofs(lines))
    expect(int((ref != fr[50]).any(axis=2).sum()) == 0, f'frame 50 equals the two-line model {lines}')
    margins_ok(fr[50], 'frame 50')
    if png:
        os.makedirs(png, exist_ok=True)
        render(crop(fr[50]), 8).save(f'{png}/two_lines.png')

if errs:
    sys.exit(1)
print('ALL PASS')
