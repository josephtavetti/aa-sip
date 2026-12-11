import sys, subprocess
from PIL import Image, ImageDraw, ImageFont
import numpy as np
SRC = sys.argv[1]; OUT = sys.argv[2]
WORD = sys.argv[3] if len(sys.argv) > 3 else 'TALK'   # word under the AVETTI mark
SLUG = WORD.lower()
src = Image.open(SRC).convert('RGBA'); W, H = src.size
a = np.asarray(src)
dark = tuple(int(x) for x in a[1050, 400][:3]); blue = tuple(int(x) for x in a[50, 1500][:3])
font_path = subprocess.run(['fc-match','-f','%{file}','Montserrat:bold'],capture_output=True,text=True).stdout

def font(size):
    f = ImageFont.truetype(font_path, size)
    try: f.set_variation_by_name('Bold')
    except Exception as e: print("variation:", e)
    return f

target_h = 1185 - 935
size = 200
while True:
    f = font(size); l,t,r,b = f.getbbox(WORD)
    if b - t >= target_h: break
    size += 2
f = font(size); l,t,r,b = f.getbbox(WORD)
tracking = 40
widths = [f.getbbox(ch)[2]-f.getbbox(ch)[0] for ch in WORD]
text_w = sum(widths) + tracking*2
x0 = W//2 - text_w//2; gap = 146

def draw_word(d, x, ytop, color):
    for ch, w in zip(WORD, widths):
        cl,ct,cr,cb = f.getbbox(ch)
        d.text((x-cl, ytop-t), ch, font=f, fill=color+(255,)); x += w + tracking

def top_mark(color_dark):
    top = src.crop((0,0,W,800))
    if color_dark != dark:
        ta = np.asarray(top).copy()
        m = (ta[:,:,3] > 0) & (ta[:,:,2] < 100)
        ta[m,0:3] = color_dark; top = Image.fromarray(ta)
    return top

def logo(color_dark):
    out = Image.new('RGBA', (W,H), (0,0,0,0))
    out.alpha_composite(top_mark(color_dark), (0,0))
    d = ImageDraw.Draw(out)
    d.rectangle([3, 1016, x0-gap, 1100], fill=color_dark+(255,))
    d.rectangle([x0+text_w+gap, 1014, W-2, 1098], fill=color_dark+(255,))
    draw_word(d, x0, 935, color_dark)
    return out

L = logo(dark); L.save(f'{OUT}/avetti_{SLUG}_logo.png')
Lw = logo((255,255,255)); Lw.save(f'{OUT}/avetti_{SLUG}_logo_white.png')

# --- square app icon: white rounded tile, AV≡TI mark + WORD -------------
S = 1024
icon = Image.new('RGBA', (S,S), (255,255,255,255))
mark = top_mark(dark).crop((0,0,W,775))
mw = int(S*0.80); mh = int(mark.height*mw/mark.width)
mark = mark.resize((mw, mh), Image.LANCZOS)
fs = font(10); sz = 10
while True:
    fs = font(sz); bb = fs.getbbox(WORD)
    if bb[3]-bb[1] >= mh*0.62: break
    sz += 2
bb = fs.getbbox(WORD)
gap_y = int(mh*0.30); total = mh + gap_y + (bb[3]-bb[1])
y = (S - total)//2
icon.alpha_composite(mark, ((S-mw)//2, y))
d = ImageDraw.Draw(icon)
sw = bb[2]-bb[0]
d.text(((S-sw)//2 - bb[0], y+mh+gap_y-bb[1]), WORD, font=fs, fill=blue+(255,))
icon.save(f'{OUT}/app_icon_1024.png')                   # square, full-bleed
# Android adaptive foreground: content inside the central 66% safe zone
fg = Image.new('RGBA', (S,S), (0,0,0,0))
inner = icon.resize((int(S*0.66), int(S*0.66)), Image.LANCZOS)
fg.alpha_composite(inner, ((S-inner.width)//2, (S-inner.height)//2))
fg.save(f'{OUT}/app_icon_foreground.png')

for name, bg, img in [('preview_light',(255,255,255,255),L),('preview_dark',(18,18,24,255),Lw)]:
    pv = Image.new('RGBA', (W+300,H+300), bg); pv.alpha_composite(img,(150,150))
    pv.convert('RGB').resize(((W+300)//3,(H+300)//3), Image.LANCZOS).save(f'{OUT}/{name}.png')
# icon preview: rounded at a few sizes on grey
pv = Image.new('RGB', (1000, 380), (230,230,235))
x = 30
for s in (300, 180, 96, 48):
    ic = icon.resize((s,s), Image.LANCZOS)
    mask = Image.new('L', (s,s), 0); ImageDraw.Draw(mask).rounded_rectangle([0,0,s-1,s-1], radius=int(s*0.22), fill=255)
    pv.paste(ic, (x, 40), mask); x += s + 40
pv.save(f'{OUT}/preview_icon.png')
print("ok size", size, "text", x0, x0+text_w)
