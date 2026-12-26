"""Test ekran görüntülerini tek sayfada toplar: sheet.py <klasör> <önek> <çıktı>"""
import sys
from pathlib import Path
from PIL import Image
fs = sorted(Path(sys.argv[1]).rglob(sys.argv[2] + "*.png"))
if not fs: sys.exit("goruntu yok: " + sys.argv[2])
ims = [Image.open(f).convert("RGB") for f in fs]
ims = [i.resize((int(i.width * 860 / i.height), 860)) for i in ims]
rows = [ims[i:i + 3] for i in range(0, len(ims), 3)]
W = max(sum(i.width + 12 for i in r) for r in rows)
out = Image.new("RGB", (W, 872 * len(rows)), (90, 90, 90))
for y, r in enumerate(rows):
    x = 0
    for i in r:
        out.paste(i, (x, y * 872)); x += i.width + 12
out.save(sys.argv[3]); print([f.name for f in fs])
