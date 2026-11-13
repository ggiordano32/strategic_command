#!/usr/bin/env python3
"""Old / new comparisons from tests/anim_pilot_shot.gd, anim_charge_shot.gd and anim_parade_shot.gd (PIL).

  python3 tools/sprites/preview/anim_sheet.py gifs  OLD_DIR NEW_DIR OUT_PREFIX NAME [--crop x0,y0,x1,y1]
      NAME_0..9.png of both dirs -> OUT_PREFIX_NAME.gif, old above, new below, 0.1 s a frame
  python3 tools/sprites/preview/anim_sheet.py pair  OLD_DIR NEW_DIR OUT.png NAME [--crop ...]
      NAME.png of both dirs side by side (old left, new right)
  python3 tools/sprites/preview/anim_sheet.py sheet OUT.png PAIR.png [PAIR.png ...]
      the pairs stacked into one contact sheet
"""
import sys
from PIL import Image, ImageDraw


def crop_arg(a):
    for i, x in enumerate(a):
        if x == "--crop":
            return tuple(int(v) for v in a[i + 1].split(","))
    return None


def load(d, n, crop):
    im = Image.open("%s/%s.png" % (d, n)).convert("RGB")
    return im.crop(crop) if crop else im


def label(im, text):
    d = ImageDraw.Draw(im)
    d.rectangle((0, 0, 8 + 7 * len(text), 14), fill=(0, 0, 0))
    d.text((4, 1), text, fill=(255, 255, 255))
    return im


def main():
    a = sys.argv[1:]
    mode = a[0]
    crop = crop_arg(a)
    if mode == "gifs":
        old, new, pre, name = a[1:5]
        frames = []
        for k in range(10):
            o = label(load(old, "%s_%d" % (name, k), crop), "OLD " + name)
            n = label(load(new, "%s_%d" % (name, k), crop), "NEW " + name)
            im = Image.new("RGB", (o.width, o.height * 2))
            im.paste(o, (0, 0))
            im.paste(n, (0, o.height))
            frames.append(im.resize((im.width * 3 // 4, im.height * 3 // 4)))
        frames[0].save("%s_%s.gif" % (pre, name), save_all=True, append_images=frames[1:], duration=100, loop=0)
    elif mode == "pair":
        old, new, out, name = a[1:5]
        o = label(load(old, name, crop), "OLD " + name)
        n = label(load(new, name, crop), "NEW " + name)
        im = Image.new("RGB", (o.width * 2, o.height))
        im.paste(o, (0, 0))
        im.paste(n, (o.width, 0))
        im.save(out)
    elif mode == "sheet":
        out = a[1]
        ims = [Image.open(p).convert("RGB") for p in a[2:]]
        w = max(i.width for i in ims)
        sheet = Image.new("RGB", (w, sum(i.height for i in ims)))
        y = 0
        for i in ims:
            sheet.paste(i, (0, y))
            y += i.height
        sheet.save(out)


main()
