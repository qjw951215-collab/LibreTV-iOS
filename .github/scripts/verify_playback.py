"""Validate the known SMPTE test clip in all three simulator captures.

simctl sometimes returns the *physical* portrait display buffer while the UI is
landscape. Require the known ordered color-bar sequence on the correct axis;
only then normalize the saved landscape screenshot for the gallery.
"""
import argparse
from pathlib import Path
from PIL import Image

SEQUENCE = ["RG", "GB", "G", "RB", "R", "B"]

def color(pixel):
    high, low = max(pixel), min(pixel)
    if high < 100 or high - low < 65:
        return None
    return "".join(name for component, name in zip(pixel, "RGB") if component >= high * .7)

def ordered(values, sequence):
    i = 0
    for value in values:
        if value == sequence[i]:
            i += 1
            if i == len(sequence):
                return True
    return False

def evidence(image, axis, reverse=False):
    sample = image.convert("RGB")
    sample.thumbnail((160, 160))
    w, h = sample.size
    sequence = SEQUENCE[::-1] if reverse else SEQUENCE
    passes = 0
    for fraction in (.40, .45, .50, .55, .60):
        pixels = ([sample.getpixel((x, int(h*fraction))) for x in range(w)]
                  if axis == "x" else
                  [sample.getpixel((int(w*fraction), y)) for y in range(h)])
        values = [color(p) for p in pixels]
        passes += ordered(values, sequence)
    return passes

def valid_video(image):
    sample = image.convert("RGB").resize((64,64))
    return sum(color(p) is not None for p in sample.getdata()) > 64*64/15

def verify(folder):
    for filename in ("portrait.png", "landscape.png", "returned.png"):
        path = folder / filename
        with Image.open(path) as raw:
            image = raw.convert("RGB")
        print(filename, image.size, "horizontal evidence", evidence(image,"x"),
              "vertical evidence", evidence(image,"y"))
        assert valid_video(image), f"{filename}: expected non-black color bars"
        w,h=image.size
        if filename == "landscape.png":
            if w < h:
                # Fixed native display-buffer orientation: landscape content is
                # rotated 90 degrees, evidenced by the known clip's color order.
                forward, backward=evidence(image,"y"), evidence(image,"y",True)
                assert max(forward,backward)>=2 and evidence(image,"x")<2, "No genuine rotated landscape frame"
                image = image.transpose(Image.Transpose.ROTATE_90 if forward>=2 else Image.Transpose.ROTATE_270)
                assert image.width>image.height and evidence(image,"x")>=2, "Invalid normalized landscape frame"
                image.save(path)
                print("Normalized actual rotated simulator framebuffer:", image.size)
            else:
                assert evidence(image,"x")>=2, "Expected actual landscape video color bars"
        else:
            assert h>w and evidence(image,"x")>=2, f"{filename}: portrait video not rendered"
    print("Verified real video before, during, and after rotation.")

if __name__ == "__main__":
    parser=argparse.ArgumentParser()
    parser.add_argument("folder",type=Path)
    verify(parser.parse_args().folder)
