import math
import numpy as np
from PIL import Image, ImageDraw, ImageFilter, ImageChops

K = 2
S = 1024 * K
def sc(v): return int(round(v * K))

def vgrad(top, bottom):
    t = np.linspace(0, 1, S, dtype=np.float32)[:, None, None]
    a = np.array(top, np.float32) + (np.array(bottom, np.float32) - np.array(top, np.float32)) * t
    return Image.fromarray(np.repeat(a, S, axis=1).clip(0, 255).astype(np.uint8), 'RGBA')

def rrect(box, r):
    m = Image.new('L', (S, S), 0)
    ImageDraw.Draw(m).rounded_rectangle([sc(v) for v in box], radius=sc(r), fill=255)
    return m

def solid(rgb, alpha_mask):
    return Image.merge('RGBA', (*[Image.new('L', (S, S), c) for c in rgb], alpha_mask))

canvas = Image.new('RGBA', (S, S), (0, 0, 0, 0))
BASE = (100, 100, 924, 924)
base = rrect(BASE, 185)

# drop shadow
sh = base.filter(ImageFilter.GaussianBlur(sc(18))).point(lambda v: int(v * .6))
canvas.paste(Image.new('RGBA', (S, S), (0, 0, 0, 255)), (0, sc(14)), sh)

# graphite body with a faint warm glow at the top
body = vgrad((60, 58, 62, 255), (16, 15, 17, 255))
glow = Image.new('L', (S, S), 0)
ImageDraw.Draw(glow).ellipse([sc(200), sc(40), sc(824), sc(560)], fill=40)
glow = glow.filter(ImageFilter.GaussianBlur(sc(130)))
body = Image.composite(Image.new('RGBA', (S, S), (224, 36, 63, 255)), body, glow)
layer = Image.new('RGBA', (S, S), (0, 0, 0, 0)); layer.paste(body, (0, 0), base)
canvas = Image.alpha_composite(canvas, layer)

# rim highlight
rim = ImageChops.subtract(base, rrect((103, 105, 921, 921), 182))
rim = ImageChops.multiply(rim, vgrad((0, 0, 0, 120), (0, 0, 0, 0)).getchannel('A'))
canvas = Image.alpha_composite(canvas, solid((255, 255, 255), rim))

# recessed dial face
CX, CY, R = 512, 540, 300
face = Image.new('L', (S, S), 0)
ImageDraw.Draw(face).ellipse([sc(CX - R), sc(CY - R), sc(CX + R), sc(CY + R)], fill=255)
inner_shadow = Image.new('RGBA', (S, S), (0, 0, 0, 0))
inner_shadow.paste(Image.new('RGBA', (S, S), (0, 0, 0, 150)), (0, sc(-6)), face.filter(ImageFilter.GaussianBlur(sc(8))))
canvas = Image.alpha_composite(canvas, inner_shadow)
dial = Image.new('RGBA', (S, S), (0, 0, 0, 0))
dial.paste(vgrad((10, 10, 12, 255), (30, 29, 32, 255)), (0, 0), face)
canvas = Image.alpha_composite(canvas, dial)

# gauge track and crimson arc (270° sweep, filled to ~92% = "full moxie")
START, SWEEP, FILL = 135, 270, 0.92
RA, WIDTH = 236, 58
def arc_mask(a0, a1, width, r=RA):
    m = Image.new('L', (S, S), 0)
    ImageDraw.Draw(m).arc([sc(CX - r), sc(CY - r), sc(CX + r), sc(CY + r)], a0, a1, fill=255, width=sc(width))
    return m
track = arc_mask(START, START + SWEEP, WIDTH)
canvas = Image.alpha_composite(canvas, solid((58, 56, 60), track))

def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))
stops = [(0.0, (96, 10, 24)), (0.6, (200, 22, 50)), (1.0, (238, 58, 84))]
def color_at(t):
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1: return lerp(c0, c1, (t - t0) / (t1 - t0))
    return stops[-1][1]
arc_layer = Image.new('RGBA', (S, S), (0, 0, 0, 0))
steps = 220
for i in range(steps):
    t = i / steps
    a0 = START + SWEEP * FILL * t
    a1 = START + SWEEP * FILL * (i + 1.6) / steps
    seg = arc_mask(a0, min(a1, START + SWEEP * FILL), WIDTH)
    arc_layer = Image.alpha_composite(arc_layer, solid(color_at(t), seg))
# rounded caps
for ang, t in [(START, 0.0), (START + SWEEP * FILL, 1.0)]:
    x = CX + RA * math.cos(math.radians(ang)); y = CY + RA * math.sin(math.radians(ang))
    cap = Image.new('L', (S, S), 0)
    ImageDraw.Draw(cap).ellipse([sc(x - WIDTH / 2), sc(y - WIDTH / 2), sc(x + WIDTH / 2), sc(y + WIDTH / 2)], fill=255)
    arc_layer = Image.alpha_composite(arc_layer, solid(color_at(t), cap))
# glow behind the arc
halo = arc_layer.getchannel('A').filter(ImageFilter.GaussianBlur(sc(24))).point(lambda v: int(v * .45))
canvas = Image.alpha_composite(canvas, solid((240, 50, 80), halo))
canvas = Image.alpha_composite(canvas, arc_layer)
# soft top sheen on the arc
sheen = ImageChops.multiply(arc_layer.getchannel('A'), vgrad((0, 0, 0, 40), (0, 0, 0, 0)).getchannel('A'))
canvas = Image.alpha_composite(canvas, solid((255, 255, 255), sheen))

# glowing ember at the tip
tip_ang = math.radians(START + SWEEP * FILL)
tx, ty = CX + RA * math.cos(tip_ang), CY + RA * math.sin(tip_ang)
ember = Image.new('L', (S, S), 0)
ImageDraw.Draw(ember).ellipse([sc(tx - 46), sc(ty - 46), sc(tx + 46), sc(ty + 46)], fill=255)
canvas = Image.alpha_composite(canvas, solid((255, 90, 110), ember.filter(ImageFilter.GaussianBlur(sc(26))).point(lambda v: int(v * .8))))
dot = Image.new('L', (S, S), 0)
ImageDraw.Draw(dot).ellipse([sc(tx - 16), sc(ty - 16), sc(tx + 16), sc(ty + 16)], fill=255)
canvas = Image.alpha_composite(canvas, solid((255, 236, 240), dot))

# ticks inside the arc
ticks = Image.new('L', (S, S), 0)
d = ImageDraw.Draw(ticks)
for i in range(11):
    ang = math.radians(START + SWEEP * i / 10)
    r0, r1 = 170, 186 if i % 5 else 194
    d.line([(sc(CX + r0 * math.cos(ang)), sc(CY + r0 * math.sin(ang))),
            (sc(CX + r1 * math.cos(ang)), sc(CY + r1 * math.sin(ang)))], fill=170, width=sc(6))
canvas = Image.alpha_composite(canvas, solid((235, 230, 235), ticks))

# needle pointing to the ember, with a hub
needle = Image.new('L', (S, S), 0)
nx, ny = CX + 150 * math.cos(tip_ang), CY + 150 * math.sin(tip_ang)
perp = tip_ang + math.pi / 2
bw = 13
ImageDraw.Draw(needle).polygon([
    (sc(CX + bw * math.cos(perp)), sc(CY + bw * math.sin(perp))),
    (sc(nx), sc(ny)),
    (sc(CX - bw * math.cos(perp)), sc(CY - bw * math.sin(perp)))], fill=255)
nshadow = needle.filter(ImageFilter.GaussianBlur(sc(8))).point(lambda v: int(v * .6))
canvas.paste(Image.new('RGBA', (S, S), (0, 0, 0, 255)), (sc(4), sc(8)), nshadow)
canvas = Image.alpha_composite(canvas, solid((245, 242, 245), needle))
hub = Image.new('L', (S, S), 0)
ImageDraw.Draw(hub).ellipse([sc(CX - 34), sc(CY - 34), sc(CX + 34), sc(CY + 34)], fill=255)
canvas = Image.alpha_composite(canvas, Image.composite(vgrad((240, 64, 90, 255), (140, 18, 36, 255)), Image.new('RGBA', (S, S), (0, 0, 0, 0)), hub))
hub_hi = Image.new('L', (S, S), 0)
ImageDraw.Draw(hub_hi).ellipse([sc(CX - 14), sc(CY - 22), sc(CX + 8), sc(CY - 6)], fill=120)
canvas = Image.alpha_composite(canvas, solid((255, 255, 255), hub_hi.filter(ImageFilter.GaussianBlur(sc(4)))))

# subtle glass reflection over the dial
refl = Image.new('L', (S, S), 0)
ImageDraw.Draw(refl).ellipse([sc(CX - R + 30), sc(CY - R + 10), sc(CX + R - 30), sc(CY + 40)], fill=255)
refl = ImageChops.multiply(ImageChops.multiply(refl.filter(ImageFilter.GaussianBlur(sc(40))), face), vgrad((0, 0, 0, 22), (0, 0, 0, 0)).getchannel('A'))
canvas = Image.alpha_composite(canvas, solid((255, 255, 255), refl))

icon = canvas.resize((1024, 1024), Image.LANCZOS)
icon.save('AppIcon-1024.png')
icon.save('AppIcon.icns', format='ICNS')
icon.resize((128, 128), Image.LANCZOS).save('preview-128.png')
print('ok')
