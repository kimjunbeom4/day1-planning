"""앱 아이콘 만들기 (순수 파이썬, 따로 설치할 것 없음).
밤하늘 + 별자리 + 오름 실루엣. 실행: python android/tools/make_icons.py
결과: android/icons/mipmap-*/ic_launcher.png, ic_launcher_round.png, android/icons/play-store-512.png"""
import math, os, struct, zlib
S = 1024  # 그리는 크기 (나중에 줄여서 선명하게)

def png(path, w, h, rgba):
    raw = b"".join(b"\x00" + bytes(rgba[y*w*4:(y+1)*w*4]) for y in range(h))
    def ch(t, d): c = struct.pack(">I", len(d)) + t + d; return c + struct.pack(">I", zlib.crc32(t + d) & 0xffffffff)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    open(path, "wb").write(b"\x89PNG\r\n\x1a\n" + ch(b"IHDR", struct.pack(">IIBBBBB", w, h, 8, 6, 0, 0, 0)) + ch(b"IDAT", zlib.compress(raw, 9)) + ch(b"IEND", b""))

def lerp(a, b, t): return a + (b - a) * t
buf = [0.0] * (S * S * 3)
def px(x, y, c, a):
    if 0 <= x < S and 0 <= y < S and a > 0:
        i = (y * S + x) * 3
        for k in range(3): buf[i+k] = buf[i+k] * (1 - a) + c[k] * a

# 하늘 (위 #0c1530 → 아래 #26325e)
for y in range(S):
    t = y / S
    c = (lerp(12, 40, t*t), lerp(21, 56, t*t), lerp(48, 108, t*t))
    for x in range(S):
        i = (y * S + x) * 3; buf[i], buf[i+1], buf[i+2] = c

GOLD = (255, 211, 107)
def glow(cx, cy, r, c, strength):
    R = int(r * 3)
    for y in range(int(cy) - R, int(cy) + R + 1):
        for x in range(int(cx) - R, int(cx) + R + 1):
            d = math.hypot(x - cx, y - cy)
            if d < R:
                a = max(0.0, 1 - d / R) ** 2 * strength
                px(x, y, c, a)
def disc(cx, cy, r, c):
    for y in range(int(cy - r) - 1, int(cy + r) + 2):
        for x in range(int(cx - r) - 1, int(cx + r) + 2):
            d = math.hypot(x - cx, y - cy)
            px(x, y, c, min(1.0, max(0.0, r - d + 0.5)))
def seg(x1, y1, x2, y2, w, c, alpha):
    dx, dy = x2 - x1, y2 - y1; L2 = dx*dx + dy*dy
    for y in range(int(min(y1, y2) - w) - 1, int(max(y1, y2) + w) + 2):
        for x in range(int(min(x1, x2) - w) - 1, int(max(x1, x2) + w) + 2):
            t = max(0.0, min(1.0, ((x - x1) * dx + (y - y1) * dy) / L2))
            d = math.hypot(x - (x1 + t * dx), y - (y1 + t * dy))
            px(x, y, c, min(1.0, max(0.0, w / 2 - d + 0.5)) * alpha)

# 별자리 (가운데 안쪽에 두어 둥근 아이콘에서도 안 잘려요)
P = [(250, 330), (400, 215), (560, 290), (690, 190), (790, 345)]
for a, b in zip(P, P[1:]): seg(a[0], a[1], b[0], b[1], 7, (207, 217, 247), 0.55)
for (x, y), r in zip(P, (20, 26, 22, 30, 24)):
    glow(x, y, r, GOLD, 0.55); disc(x, y, r * 0.8, GOLD)
# 작은 별
for x, y, r in ((170, 190, 7), (880, 250, 8), (505, 140, 6), (110, 430, 6), (905, 430, 6), (330, 120, 5)):
    disc(x, y, r, (240, 244, 255))
# 오름 (낮고 둥근 능선) 두 겹
def hill(cx, rx, top, color):
    for x in range(S):
        u = (x - cx) / rx
        y0 = int(top + 230 * (1 - math.exp(-(u * 1.7) ** 2)))
        for y in range(y0, S): px(x, y, color, 1.0)
hill(300, 700, 580, (28, 44, 92))
hill(780, 600, 660, (10, 16, 36))

def out(size, round_=False):
    # 상자 평균으로 줄이기
    f = S / size; rgba = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            x0, x1, y0, y1 = int(x * f), int((x + 1) * f), int(y * f), int((y + 1) * f)
            n = (x1 - x0) * (y1 - y0); r = g = b = 0
            for yy in range(y0, y1):
                base = (yy * S + x0) * 3
                for xx in range(x1 - x0):
                    j = base + xx * 3; r += buf[j]; g += buf[j+1]; b += buf[j+2]
            i = (y * size + x) * 4; a = 255
            if round_:
                d = math.hypot(x + .5 - size / 2, y + .5 - size / 2); a = int(255 * min(1.0, max(0.0, size / 2 - d + .5)))
            rgba[i:i+4] = bytes((int(r / n), int(g / n), int(b / n), a))
    return rgba
here = os.path.join(os.path.dirname(__file__), "..", "icons")
for name, size in (("mdpi", 48), ("hdpi", 72), ("xhdpi", 96), ("xxhdpi", 144), ("xxxhdpi", 192)):
    png(os.path.join(here, "mipmap-" + name, "ic_launcher.png"), size, size, out(size))
    png(os.path.join(here, "mipmap-" + name, "ic_launcher_round.png"), size, size, out(size, True))
png(os.path.join(here, "play-store-512.png"), 512, 512, out(512))
print("아이콘 완성")
