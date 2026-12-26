"""Uygulama ikonunu üretir: alev içinde onay işareti."""
from PIL import Image, ImageDraw
S = 2048
img = Image.new("RGB", (S, S))
d = ImageDraw.Draw(img)
for y in range(S):
    t = y / S
    d.line([(0, y), (S, y)], fill=(int(38 - 14 * t), int(30 - 12 * t), int(36 - 12 * t)))

def bez(p0, p1, p2, p3, n=80):
    for i in range(n + 1):
        t = i / n; u = 1 - t
        yield tuple(u**3*a + 3*u*u*t*b + 3*u*t*t*c + t**3*e for a, b, c, e in zip(p0, p1, p2, p3))

segs = [((1090, 230), (1130, 560), (1560, 760), (1560, 1230)), ((1560, 1230), (1560, 1590), (1320, 1810), (1024, 1810)),
        ((1024, 1810), (720, 1810), (488, 1590), (488, 1250)), ((488, 1250), (488, 1010), (600, 850), (720, 720)),
        ((720, 720), (730, 860), (780, 930), (860, 960)), ((860, 960), (830, 660), (920, 400), (1090, 230))]
poly = [p for s in segs for p in bez(*s)]
mask = Image.new("L", (S, S)); ImageDraw.Draw(mask).polygon(poly, fill=255)
grad = Image.new("RGB", (S, S)); g = ImageDraw.Draw(grad)
for y in range(S):
    t = min(1, max(0, (y - 230) / 1580))
    g.line([(0, y), (S, y)], fill=(int(232 + 20 * t), int(68 + 108 * t), int(38 + 24 * t)))
img.paste(grad, (0, 0), mask)
pts = [(770, 1330), (965, 1520), (1300, 1120)]
d.line(pts, fill="white", width=130, joint="curve")
for x, y in pts:
    d.ellipse([x - 65, y - 65, x + 65, y + 65], fill="white")
img.resize((1024, 1024), Image.LANCZOS).save("FireCheck/Assets.xcassets/AppIcon.appiconset/icon-1024.png")
