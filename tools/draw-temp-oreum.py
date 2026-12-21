# 빠진 오름 8곳의 임시 그림을 코드로 그려요 (AI 이미지가 아니에요). 실행: python tools/draw-temp-oreum.py
import math, random, pathlib
from PIL import Image, ImageDraw, ImageFilter
OUT = pathlib.Path(__file__).resolve().parent.parent / "docs" / "app" / "images"
N = 464; S = 3; W = N * S          # 3배로 그려서 줄여요
def P(x, y): return (x * S, y * S)
def lerp(a, b, t): return tuple(int(a[i] + (b[i] - a[i]) * t) for i in range(3))

def sky(d, horizon=270, warm=(70, 52, 64)):
    top, mid = (8, 16, 44), (30, 44, 88)
    for y in range(W):
        t = y / (horizon * S)
        c = lerp(top, mid, min(t, 1)) if t <= 1 else mid
        if t > 0.72 and t <= 1.0: c = lerp(c, warm, (t - 0.72) / 0.28 * 0.8)
        d.line([(0, y), (W, y)], fill=c)

def stars(img):
    g = Image.new("RGBA", (W, W), (0, 0, 0, 0)); gd = ImageDraw.Draw(g)
    cx, cy = P(232, 85)
    for r, a in ((46, 40), (30, 70), (18, 110)):
        gd.ellipse([cx - r * S, cy - r * S, cx + r * S, cy + r * S], fill=(255, 214, 110, a))
    g = g.filter(ImageFilter.GaussianBlur(10 * S / 3)); img.alpha_composite(g)
    d = ImageDraw.Draw(img)
    pts = []
    for i in range(10):
        r = 17 if i % 2 == 0 else 7.5
        a = -math.pi / 2 + i * math.pi / 5
        pts.append((cx + r * S * math.cos(a), cy + r * S * math.sin(a)))
    d.polygon(pts, fill=(255, 226, 120))
    rnd = random.Random(3)
    for _ in range(22):
        x, y = rnd.randint(8, N - 8), rnd.randint(8, 190)
        if abs(x - 232) < 40 and abs(y - 85) < 40: continue
        d.ellipse([x * S - 2, y * S - 2, x * S + 2, y * S + 2], fill=(220, 228, 255))

def curve(pts, steps=40):               # 부드러운 곡선 (catmull-rom)
    out = []
    p = [pts[0]] + pts + [pts[-1]]
    for i in range(1, len(p) - 2):
        for s in range(steps):
            t = s / steps
            x = 0.5 * ((2 * p[i][0]) + (-p[i-1][0] + p[i+1][0]) * t + (2*p[i-1][0] - 5*p[i][0] + 4*p[i+1][0] - p[i+2][0]) * t*t + (-p[i-1][0] + 3*p[i][0] - 3*p[i+1][0] + p[i+2][0]) * t**3)
            y = 0.5 * ((2 * p[i][1]) + (-p[i-1][1] + p[i+1][1]) * t + (2*p[i-1][1] - 5*p[i][1] + 4*p[i+1][1] - p[i+2][1]) * t*t + (-p[i-1][1] + 3*p[i][1] - 3*p[i+1][1] + p[i+2][1]) * t**3)
            out.append((x, y))
    out.append(pts[-1]); return out

def hill(img, pts, top=(60, 98, 62), bot=(26, 50, 38), base=464, lines=True, seed=1):
    ridge = curve(pts)
    poly = [P(x, y) for x, y in ridge] + [P(N, base), P(0, base)]
    layer = Image.new("RGBA", (W, W), (0, 0, 0, 0)); ld = ImageDraw.Draw(layer)
    ys = [y for _, y in ridge]; y0, y1 = min(ys), base
    mask = Image.new("L", (W, W), 0); ImageDraw.Draw(mask).polygon(poly, fill=255)
    grad = Image.new("RGBA", (W, W))
    gd = ImageDraw.Draw(grad)
    for y in range(int(y0 * S), W):
        t = min(1, (y - y0 * S) / max(1, (y1 - y0) * S))
        gd.line([(0, y), (W, y)], fill=lerp(top, bot, t) + (255,))
    layer.paste(grad, (0, 0), mask)
    if lines:
        rnd = random.Random(seed); ld = ImageDraw.Draw(layer)
        for _ in range(60):
            x = rnd.randint(0, N); 
            near = min(ridge, key=lambda p: abs(p[0] - x))
            lo, hi = int(near[1]) + 6, min(base, int(near[1]) + 120)
            if hi < lo: continue
            y = rnd.randint(lo, hi)
            L = rnd.randint(6, 16)
            ld.line([P(x, y), P(x + L, y + rnd.randint(-2, 3))], fill=lerp(top, bot, 0.8) + (140,), width=S)
    img.alpha_composite(layer)
    return ridge

def silhouette(img, pts, color, base=464):
    ridge = curve(pts)
    d = ImageDraw.Draw(img)
    d.polygon([P(x, y) for x, y in ridge] + [P(N, base), P(0, base)], fill=color)
    return ridge

def path(img, pts, w0=9, w1=3, col=(196, 168, 124)):
    r = curve(pts, 30); d = ImageDraw.Draw(img); n = len(r)
    for i in range(n - 1):
        w = (w0 + (w1 - w0) * i / n) * S
        d.line([P(*r[i]), P(*r[i + 1])], fill=col, width=int(w))
    for i in range(0, n - 1, 6):
        w = (w0 + (w1 - w0) * i / n) * S
        d.line([P(r[i][0] - 1, r[i][1]), P(r[i + 1][0] - 1, r[i + 1][1])], fill=(222, 196, 150), width=max(1, int(w / 3)))

def tree(d, x, y, h, kind="pine", col=(22, 48, 34)):
    if kind == "pine":
        for k in range(3):
            w = h * (0.32 - k * 0.06); yy = y - h * (0.18 + k * 0.28)
            d.polygon([P(x - w, yy + h * 0.3), P(x + w, yy + h * 0.3), P(x, yy - h * 0.1)], fill=col)
        d.rectangle([P(x - 1, y - h * 0.1), P(x + 1, y + 2)], fill=(40, 30, 28))
    else:
        r = h * 0.4
        d.ellipse([P(x - r, y - h), P(x + r, y - h + 2 * r)], fill=col)
        d.ellipse([P(x - r * 0.6, y - h * 0.8), P(x + r * 1.1, y - h * 0.8 + 1.7 * r)], fill=lerp(col, (60, 100, 60), 0.25))

def sea(img, y0, y1=464, x0=0, x1=N):
    d = ImageDraw.Draw(img)
    for y in range(int(y0 * S), int(y1 * S)):
        t = (y - y0 * S) / max(1, (y1 - y0) * S)
        d.line([P(x0, y / S), P(x1, y / S)], fill=lerp((44, 70, 120), (22, 38, 78), t))
    rnd = random.Random(5)
    for _ in range(24):
        x = rnd.randint(x0, x1 - 20); y = rnd.randint(int(y0) + 3, int(y1) - 3)
        d.line([P(x, y), P(x + rnd.randint(8, 22), y)], fill=(120, 150, 200), width=S)

def island(img, cx, cy, w, h):
    d = ImageDraw.Draw(img)
    d.polygon([P(cx - w, cy), P(cx - w * .5, cy - h), P(cx + w * .3, cy - h * .9), P(cx + w, cy)], fill=(30, 46, 76))

def grass_front(img, seed=2, edge=(18, 40, 30)):
    rnd = random.Random(seed); d = ImageDraw.Draw(img)
    d.polygon([P(0, 464), P(0, 420), P(120, 408), P(250, 424), P(380, 410), P(464, 422), P(464, 464)], fill=edge)
    for _ in range(70):
        x = rnd.randint(0, N); y = rnd.randint(418, 460); h = rnd.randint(10, 26)
        d.line([P(x, y), P(x + rnd.randint(-4, 4), y - h)], fill=lerp(edge, (84, 128, 84), rnd.random() * .7), width=S)
    for _ in range(14):
        x = rnd.randint(10, N - 10); y = rnd.randint(432, 458)
        d.ellipse([P(x - 1.5, y - 1.5), P(x + 1.5, y + 1.5)], fill=(236, 214, 120))

def lantern(img, x=134, y=392):
    d = ImageDraw.Draw(img); d.rectangle([P(x, y - 30), P(x + 3, y + 8)], fill=(90, 60, 38))
    d.rectangle([P(x - 4, y - 38), P(x + 8, y - 28)], fill=(255, 214, 120))

def finish(img, name):
    img = img.convert("RGB").filter(ImageFilter.GaussianBlur(0.6 * S / 3)).resize((N, N), Image.LANCZOS)
    img.save(OUT / name); return img

def base_scene(horizon=270, warm=(78, 56, 60)):
    img = Image.new("RGBA", (W, W)); d = ImageDraw.Draw(img); sky(d, horizon, warm); stars(img); return img

def saebyeol():
    im = base_scene(warm=(120, 74, 56))
    silhouette(im, [(0, 250), (90, 236), (190, 246), (300, 232), (464, 250)], (28, 40, 74))
    hill(im, [(0, 262), (120, 220), (250, 190), (380, 216), (464, 250)], top=(122, 128, 78), bot=(40, 62, 44), seed=4)
    d = ImageDraw.Draw(im); rnd = random.Random(8)
    for _ in range(170):                    # 억새
        x = rnd.randint(0, N); y = rnd.randint(214, 410); h = rnd.randint(7, 15)
        if y < 235 and abs(x - 250) > 150: continue
        d.line([P(x, y), P(x + rnd.randint(-3, 3), y - h)], fill=lerp((190, 190, 150), (232, 226, 188), rnd.random()), width=S)
    path(im, [(110, 460), (180, 380), (250, 300), (270, 240), (262, 205)], 14, 3)
    grass_front(im, 3); return finish(im, "oreum-saebyeol.png")

def geumoreum():
    im = base_scene(warm=(84, 60, 70))
    sea(im, 238, 262, 280, N); island(im, 410, 240, 26, 12)
    silhouette(im, [(0, 252), (110, 238), (210, 250), (330, 236), (464, 250)], (28, 40, 74))
    hill(im, [(0, 330), (70, 262), (150, 222), (232, 210), (320, 224), (400, 268), (464, 330)], seed=6)
    d = ImageDraw.Draw(im)
    d.ellipse([P(190, 204), P(274, 224)], fill=(24, 42, 64)); d.ellipse([P(196, 207), P(268, 220)], fill=(52, 86, 128))
    d.ellipse([P(222, 209), P(236, 216)], fill=(255, 226, 150))   # 연못에 비친 별빛
    path(im, [(150, 460), (190, 380), (170, 320), (210, 262), (236, 228)], 12, 3)
    grass_front(im, 7); return finish(im, "oreum-geumoreum.png")

def nokkome():
    im = base_scene(horizon=250)
    silhouette(im, [(0, 232), (100, 190), (210, 150), (320, 178), (420, 214), (464, 232)], (34, 48, 86))   # 한라산 윤곽
    hill(im, [(0, 400), (90, 300), (170, 226), (232, 186), (300, 230), (380, 300), (464, 400)], top=(48, 84, 56), bot=(18, 38, 30), seed=9)
    d = ImageDraw.Draw(im); rnd = random.Random(11)
    for _ in range(80):
        x = rnd.randint(30, 430); y = rnd.randint(230, 420)
        edge = 186 + abs(x - 232) * 0.9
        if y < edge - 8: continue
        tree(d, x, y, rnd.randint(18, 34), "pine", lerp((16, 40, 30), (30, 66, 44), rnd.random()))
    path(im, [(210, 460), (200, 400), (236, 340), (226, 280), (238, 224)], 10, 2)
    for k in range(7):                       # 나무 계단
        y = 232 + k * 11; d.line([P(228 - k * 0.5, y), P(246 + k * 0.5, y)], fill=(150, 112, 74), width=S)
    grass_front(im, 12); return finish(im, "oreum-nokkome.png")

def jeoji():
    im = base_scene(warm=(60, 56, 70))
    silhouette(im, [(0, 256), (120, 244), (250, 252), (370, 240), (464, 254)], (26, 38, 70))
    hill(im, [(0, 320), (90, 268), (180, 238), (260, 232), (340, 244), (420, 280), (464, 320)], top=(44, 88, 56), bot=(20, 44, 34), seed=13)
    d = ImageDraw.Draw(im); rnd = random.Random(14)
    for _ in range(90):
        x = rnd.randint(0, N); y = rnd.randint(246, 420)
        edge = 228 + abs(x - 230) * 0.38
        if y < edge: continue
        tree(d, x, y, rnd.randint(24, 46), "round", lerp((20, 52, 36), (36, 84, 52), rnd.random()))
    d.arc([P(200, 224), P(268, 244)], 180, 360, fill=(30, 60, 42), width=S * 2)
    path(im, [(150, 460), (200, 400), (176, 340), (226, 290), (240, 250)], 12, 3, (178, 158, 122))
    grass_front(im, 15); return finish(im, "oreum-jeoji.png")

def gogeunsan():
    im = base_scene(warm=(84, 62, 74))
    silhouette(im, [(0, 200), (60, 160), (140, 140), (220, 170), (300, 236), (464, 250)], (34, 48, 86))   # 한라산
    sea(im, 244, 276, 250, N); island(im, 330, 246, 22, 10); island(im, 410, 247, 16, 7)
    hill(im, [(0, 340), (70, 280), (150, 240), (232, 228), (310, 240), (390, 284), (464, 340)], seed=16)
    d = ImageDraw.Draw(im)
    d.arc([P(188, 220), P(280, 244)], 180, 360, fill=(30, 56, 40), width=S * 2)
    path(im, [(120, 460), (180, 390), (160, 330), (210, 280), (236, 240)], 12, 3)
    for k in range(6): d.line([P(204 + k * 6, 300 - k * 12), P(216 + k * 6, 300 - k * 12)], fill=(222, 196, 150), width=S)
    grass_front(im, 17); lantern(im, 92, 404); return finish(im, "oreum-gogeunsan.png")

def gunsan():
    im = base_scene(warm=(130, 84, 80))
    sea(im, 262, 300, 0, N); island(im, 90, 264, 28, 12); island(im, 360, 266, 22, 9); island(im, 420, 266, 14, 6)
    hill(im, [(0, 400), (110, 330), (190, 250), (236, 190), (284, 246), (360, 330), (464, 400)], top=(58, 100, 60), bot=(24, 48, 36), base=464, seed=18)
    d = ImageDraw.Draw(im)
    rd = [(120, 440), (210, 404), (150, 372), (270, 340), (190, 304), (276, 270), (222, 236), (240, 200)]
    path(im, rd, 10, 2)
    d.rectangle([P(228, 190), P(236, 196)], fill=(70, 60, 56))
    grass_front(im, 19); return finish(im, "oreum-gunsan.png")

def mulyeongari():
    im = base_scene(warm=(56, 60, 76))
    silhouette(im, [(0, 252), (110, 236), (230, 250), (350, 238), (464, 252)], (26, 38, 70))
    hill(im, [(0, 360), (80, 290), (160, 238), (232, 222), (310, 238), (390, 290), (464, 360)], top=(36, 78, 52), bot=(16, 38, 30), seed=20)
    d = ImageDraw.Draw(im); rnd = random.Random(21)
    for _ in range(70):
        x = rnd.randint(0, N); y = rnd.randint(240, 420)
        edge = 224 + abs(x - 232) * 0.78
        if y < edge: continue
        tree(d, x, y, rnd.randint(20, 40), "pine" if rnd.random() < .6 else "round", lerp((14, 40, 30), (28, 68, 46), rnd.random()))
    d.ellipse([P(196, 214), P(270, 232)], fill=(22, 44, 56)); d.ellipse([P(203, 217), P(263, 229)], fill=(70, 124, 132))   # 습지
    d.ellipse([P(222, 219), P(238, 226)], fill=(214, 230, 200))
    mist = Image.new("RGBA", (W, W), (0, 0, 0, 0)); md = ImageDraw.Draw(mist)
    for y, a in ((300, 70), (350, 90), (396, 80)):
        md.ellipse([P(-40, y - 16), P(N + 40, y + 16)], fill=(190, 205, 230, a))
    im.alpha_composite(mist.filter(ImageFilter.GaussianBlur(14 * S / 3)))
    d = ImageDraw.Draw(im)
    for k in range(6): d.line([P(224 - k, 330 - k * 12), P(240 + k, 330 - k * 12)], fill=(150, 112, 74), width=S)
    grass_front(im, 22, (14, 34, 28)); return finish(im, "oreum-mulyeongari.png")

def songaksan():
    im = base_scene(warm=(86, 64, 76))
    sea(im, 236, 464, 0, N)
    d = ImageDraw.Draw(im)
    d.polygon([P(70, 238), P(100, 196), P(140, 168), P(176, 170), P(204, 200), P(230, 238)], fill=(34, 50, 84))   # 산방산 느낌의 바위산
    d.polygon([P(140, 168), P(176, 170), P(204, 200), P(160, 210)], fill=(44, 62, 98))
    island(im, 350, 240, 26, 12); island(im, 404, 240, 14, 7); island(im, 300, 240, 10, 5)
    hill(im, [(180, 464), (230, 360), (300, 300), (360, 272), (420, 284), (464, 310), (464, 464)], top=(62, 100, 60), bot=(22, 46, 36), base=464, seed=23)
    path(im, [(210, 464), (270, 400), (360, 376), (440, 350), (464, 336)], 11, 3)
    d = ImageDraw.Draw(im); rnd = random.Random(24)
    for _ in range(14):
        x = rnd.randint(250, 440); y = rnd.randint(300, 400); tree(d, x, y, rnd.randint(14, 24), "round", (24, 56, 38))
    d.polygon([P(0, 464), P(0, 430), P(120, 420), P(230, 440), P(260, 464)], fill=(18, 40, 30))
    grass_front(im, 25); return finish(im, "oreum-songaksan.png")

if __name__ == "__main__":
    ims = [f() for f in (saebyeol, geumoreum, nokkome, jeoji, gogeunsan, gunsan, mulyeongari, songaksan)]
    sheet = Image.new("RGB", (N * 4, N * 2))
    for i, im in enumerate(ims): sheet.paste(im, ((i % 4) * N, (i // 4) * N))
    sheet.resize((N * 2, N)).save(pathlib.Path(__file__).resolve().parent / "_preview-temp-oreum.png")
    print("done", len(ims))
