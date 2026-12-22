"""링크 미리보기 그림(1200x630)과 탭 아이콘 만들기. Pillow와 Windows의 Noto Sans KR 글꼴이 필요해요.
실행: python tools/make_share_images.py
결과: docs/img/og.png, icon-32.png, icon-180.png, icon.svg"""
import math, os, random
from PIL import Image, ImageDraw, ImageFilter, ImageFont

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "docs", "img")
FONT = "C:/Windows/Fonts/NotoSansKR-VF.ttf"
K = 2                                     # 크게 그린 뒤 줄여서 선명하게
STAR = [(50, 14), (61.2, 38.6), (88, 41.6), (68.1, 59.9), (73.5, 86.4), (50, 73), (26.5, 86.4), (31.9, 59.9), (12, 41.6), (38.8, 38.6)]
GOLD, INK = (255, 211, 107), (59, 44, 6)

def star(d, cx, cy, size, face=True):
    """반짝이: 앱의 그림(#bj, 100x100)과 같은 모양"""
    s = size / 100
    p = lambda x, y: (cx + (x - 50) * s, cy + (y - 51) * s)
    pts = [p(*q) for q in STAR]; r = 4.5 * s
    d.polygon(pts, fill=GOLD)
    for a, b in zip(pts, pts[1:] + pts[:1]):
        d.line([a, b], fill=GOLD, width=max(1, round(2 * r)))
        d.ellipse([a[0] - r, a[1] - r, a[0] + r, a[1] + r], fill=GOLD)
    if not face: return
    def dot(x, y, q, c): a = p(x, y); d.ellipse([a[0] - q * s, a[1] - q * s, a[0] + q * s, a[1] + q * s], fill=c)
    for x in (42, 58): dot(x, 53, 3.6, INK)
    for x in (36, 64): dot(x, 61, 3.4, (255, 173, 117))
    for i in range(41):                   # 입: 44,61 → 50,67 → 56,61 곡선
        t = i / 40; dot((1-t)**2*44 + 2*t*(1-t)*50 + t*t*56, (1-t)**2*61 + 2*t*(1-t)*67 + t*t*61, 1.5, INK)

def og():
    W, H = 1200 * K, 630 * K
    im = Image.new("RGB", (W, H)); d = ImageDraw.Draw(im)
    for y in range(H):
        t = (y / H) ** 1.6
        d.line([(0, y), (W, y)], fill=tuple(round(a + (b - a) * t) for a, b in zip((12, 21, 48), (52, 68, 124))))
    rnd = random.Random(7)
    for _ in range(70):
        x, y, r = rnd.uniform(0, W), rnd.uniform(0, H * .41), rnd.uniform(.7, 1.8) * K
        d.ellipse([x - r, y - r, x + r, y + r], fill=rnd.choice([(150, 164, 210), (205, 214, 245), (110, 124, 175)]))
    # 별자리: 가운데 별이 반짝이
    P = [(170, 235), (345, 120), (600, 150), (850, 105), (1035, 225)]
    P = [(x * K, y * K) for x, y in P]
    d.line(P, fill=(142, 152, 196), width=3 * K, joint="curve")
    glow = Image.new("RGB", (W, H)); g = ImageDraw.Draw(glow)
    for i, (x, y) in enumerate(P):
        r = (95 if i == 2 else 30) * K; g.ellipse([x - r, y - r, x + r, y + r], fill=(105, 82, 34))
    glow = glow.filter(ImageFilter.GaussianBlur(26 * K))
    from PIL import ImageChops
    im = ImageChops.add(im, glow); d = ImageDraw.Draw(im)
    for i, (x, y) in enumerate(P): star(d, x, y, (170 if i == 2 else 46) * K, face=i == 2)
    # 오름: 낮고 둥근 능선
    def hill(cx, rx, top, color):
        pts = [(x, (top + 190 * (1 - math.exp(-(((x / K) - cx) / rx * 1.7) ** 2))) * K) for x in range(0, W + 1, 4)]
        d.polygon([(0, H)] + pts + [(W, H)], fill=color)
    hill(230, 520, 468, (36, 52, 104)); hill(960, 560, 490, (27, 41, 86)); hill(560, 760, 566, (13, 21, 47))
    def text(y, s, size, weight, color):
        f = ImageFont.truetype(FONT, size * K); f.set_variation_by_axes([weight]); d.text((W / 2, y * K), s, font=f, fill=color, anchor="mm")
    text(326, "오름 별자리", 112, 800, (255, 255, 255))
    text(430, "아이와 오른 제주 오름이 별자리가 돼요", 40, 500, (232, 237, 252))
    im.resize((1200, 630), Image.LANCZOS).save(os.path.join(OUT, "og.png"), optimize=True)

def icons():
    for size, round_ in ((32, True), (180, False)):    # 180은 휴대폰이 스스로 모서리를 둥글게 잘라요
        S = 1024; im = Image.new("RGBA", (S, S), (0, 0, 0, 0)); d = ImageDraw.Draw(im)
        d.rounded_rectangle([0, 0, S - 1, S - 1], radius=230 if round_ else 0, fill=(12, 21, 48, 255))
        star(d, S / 2, S / 2, S * (1.0 if round_ else .84), face=True)
        (im if round_ else im.convert("RGB")).resize((size, size), Image.LANCZOS).save(os.path.join(OUT, "icon-%d.png" % size), optimize=True)
    pts = " L".join("%g %g" % q for q in STAR)
    open(os.path.join(OUT, "icon.svg"), "w", encoding="utf-8", newline="\n").write(
        '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100"><rect width="100" height="100" rx="22" fill="#0c1530"/><g transform="translate(0 -1)">'
        '<path d="M%sZ" fill="#ffd36b" stroke="#ffd36b" stroke-width="9" stroke-linejoin="round"/><circle cx="42" cy="53" r="3.6" fill="#3b2c06"/><circle cx="58" cy="53" r="3.6" fill="#3b2c06"/>'
        '<circle cx="36" cy="61" r="3.4" fill="#ff9e7a" opacity=".7"/><circle cx="64" cy="61" r="3.4" fill="#ff9e7a" opacity=".7"/><path d="M44 61 Q50 67 56 61" fill="none" stroke="#3b2c06" stroke-width="3" stroke-linecap="round"/></g></svg>\n' % pts)

og(); icons(); print("그림 완성")
