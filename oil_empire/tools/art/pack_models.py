"""Trims, centres and shrinks the model pictures: pack_models.py <dir> [size]"""
import glob, os, sys
from PIL import Image
size = int(sys.argv[2]) if len(sys.argv) > 2 else 256
out = os.path.join(os.path.dirname(__file__), "../../assets/art")
os.makedirs(out, exist_ok=True)
for f in sorted(glob.glob(sys.argv[1] + "/*.png")):
    im = Image.open(f).convert("RGBA")
    im = im.crop(im.getbbox())
    k = size / max(im.size)
    # premultiplied resize: no dark fringe on the edge
    im = im.convert("RGBa").resize((max(1, round(im.width * k)), max(1, round(im.height * k))), Image.LANCZOS).convert("RGBA")
    c = Image.new("RGBA", (size, size))
    c.paste(im, ((size - im.width) // 2, size - im.height))
    c.save(os.path.join(out, os.path.basename(f)), optimize=True)
