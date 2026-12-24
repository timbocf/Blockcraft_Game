#!/usr/bin/env python3
"""Generate all pixel-art assets for the Blockcraft Godot project.

Hand-authored pixel grids drawn with PIL. Deterministic (seeded).
Output: ~/blockcraft/godot/assets/{tiles,sprites,beeps}/*.png|wav
"""
import math
import random
import struct
import wave
from pathlib import Path

from PIL import Image, ImageDraw

OUT = Path(__file__).resolve().parent.parent / "assets"
TILES = OUT / "tiles"
SPRITES = OUT / "sprites"
BEEPS = OUT / "beeps"
TILES.mkdir(parents=True, exist_ok=True)
SPRITES.mkdir(parents=True, exist_ok=True)
BEEPS.mkdir(parents=True, exist_ok=True)

# ---------------------------------------------------------------- palette
PAL = {
    "grass_dark":  (44, 122, 63),
    "grass_mid":   (63, 160, 79),
    "grass_light": (102, 201, 95),
    "grass_tuft":  (127, 224, 122),
    "dirt_base":   (122, 82, 48),
    "dirt_mid":    (143, 101, 64),
    "dirt_dark":   (93, 60, 34),
    "dirt_light":  (169, 124, 79),
    "stone_base":  (125, 131, 144),
    "stone_mid":   (106, 112, 124),
    "stone_dark":  (75, 80, 92),
    "stone_light": (168, 175, 189),
    "sand_base":   (224, 200, 135),
    "sand_dark":   (196, 169, 106),
    "sand_light":  (242, 221, 176),
    "sand_grain":  (179, 152, 88),
    "wood_base":   (124, 78, 44),
    "wood_dark":   (90, 53, 32),
    "wood_light":  (156, 108, 64),
    "wood_grain":  (74, 43, 24),
    "leaves_base": (46, 125, 58),
    "leaves_dark": (31, 92, 42),
    "leaves_light":(70, 166, 84),
    "leaves_hi":   (111, 208, 110),
    "water_base":  (47, 111, 208),
    "water_dark":  (29, 74, 153),
    "water_light": (95, 155, 232),
    "water_wave":  (168, 212, 255),
    "bedrock_base":(58, 63, 74),
    "bedrock_dark":(34, 37, 45),
    "bedrock_light":(77, 85, 99),
    "bedrock_crack":(20, 22, 28),
    "outline":     (43, 43, 58),
    "skin":        (245, 201, 155),
    "skin_dark":   (214, 168, 120),
    "hair":        (74, 50, 38),
    "shirt":       (232, 93, 63),
    "shirt_dark":  (196, 70, 45),
    "pants":       (63, 95, 143),
    "pants_dark":  (45, 68, 105),
    "boots":       (93, 53, 32),
    "eye":         (35, 38, 46),
    "slime_base":  (78, 224, 138),
    "slime_light": (167, 245, 200),
    "slime_dark":  (31, 143, 74),
    "slime_eye":   (18, 51, 34),
    "cloud":       (255, 255, 255),
    "cloud_shade": (201, 214, 232),
    "sun":         (255, 217, 74),
    "sun_ray":     (255, 179, 71),
    "sun_hi":      (255, 233, 168),
    "moon":        (242, 234, 211),
    "moon_shade":  (201, 191, 163),
    "moon_crater": (179, 171, 140),
    "star":        (255, 255, 255),
    "star_blue":   (207, 224, 255),
}


def img(w, h):
    im = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    return im, ImageDraw.Draw(im)


def rect(d, x, y, w, h, color):
    d.rectangle([x, y, x + w - 1, y + h - 1], fill=color)


def px(d, x, y, color):
    d.rectangle([x, y, x, y], fill=color)


def sprinkle(d, rng, w, h, n, colors, size=1):
    for _ in range(n):
        x = rng.randrange(w)
        y = rng.randrange(h)
        c = colors[rng.randrange(len(colors))]
        rect(d, x, y, size, size, c)


def save(im, path):
    im.save(path)


# ---------------------------------------------------------------- tiles
def tile_grass(rng):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["dirt_base"])
    rect(d, 0, 0, 16, 5, PAL["grass_mid"])
    rect(d, 0, 0, 16, 2, PAL["grass_light"])
    # dirt shading
    rect(d, 0, 13, 16, 3, PAL["dirt_dark"])
    rect(d, 0, 5, 16, 1, PAL["dirt_dark"])
    # grass tufts
    for x in (2, 6, 11, 13):
        rect(d, x, 3, 1, 2, PAL["grass_tuft"])
    rect(d, 4, 4, 2, 1, PAL["grass_tuft"])
    rect(d, 9, 4, 1, 1, PAL["grass_tuft"])
    sprinkle(d, rng, 16, 16, 10, [PAL["dirt_mid"], PAL["dirt_light"], PAL["dirt_dark"]])
    return im


def tile_dirt(rng):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["dirt_base"])
    rect(d, 0, 0, 16, 1, PAL["dirt_light"])
    rect(d, 0, 14, 16, 2, PAL["dirt_dark"])
    sprinkle(d, rng, 16, 16, 14, [PAL["dirt_mid"], PAL["dirt_light"], PAL["dirt_dark"]])
    return im


def tile_stone(rng):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["stone_base"])
    rect(d, 0, 0, 16, 1, PAL["stone_light"])
    rect(d, 0, 14, 16, 2, PAL["stone_dark"])
    # cracks
    rect(d, 3, 4, 1, 5, PAL["stone_dark"])
    rect(d, 3, 8, 4, 1, PAL["stone_dark"])
    rect(d, 10, 2, 1, 4, PAL["stone_dark"])
    rect(d, 10, 5, 3, 1, PAL["stone_dark"])
    sprinkle(d, rng, 16, 16, 8, [PAL["stone_mid"], PAL["stone_light"]])
    return im


def tile_sand(rng):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["sand_base"])
    rect(d, 0, 0, 16, 1, PAL["sand_light"])
    rect(d, 0, 14, 16, 2, PAL["sand_dark"])
    sprinkle(d, rng, 16, 16, 16, [PAL["sand_grain"], PAL["sand_light"], PAL["sand_dark"]])
    return im


def tile_wood(rng):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["wood_base"])
    rect(d, 0, 0, 16, 1, PAL["wood_light"])
    rect(d, 0, 15, 16, 1, PAL["wood_dark"])
    # vertical grain
    rect(d, 3, 0, 1, 16, PAL["wood_grain"])
    rect(d, 8, 0, 1, 16, PAL["wood_grain"])
    rect(d, 12, 0, 1, 16, PAL["wood_grain"])
    rect(d, 5, 2, 1, 3, PAL["wood_light"])
    rect(d, 10, 9, 1, 4, PAL["wood_light"])
    sprinkle(d, rng, 16, 16, 6, [PAL["wood_dark"], PAL["wood_light"]])
    return im


def tile_leaves(rng):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["leaves_base"])
    rect(d, 0, 0, 16, 1, PAL["leaves_light"])
    rect(d, 0, 14, 16, 2, PAL["leaves_dark"])
    # irregular canopy edge
    for x in (1, 4, 7, 10, 13):
        rect(d, x, 0, 2, 1, PAL["leaves_light"])
    sprinkle(d, rng, 16, 16, 12, [PAL["leaves_dark"], PAL["leaves_light"], PAL["leaves_hi"]])
    return im


def tile_water(rng, frame):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["water_base"])
    rect(d, 0, 0, 16, 1, PAL["water_light"])
    rect(d, 0, 14, 16, 2, PAL["water_dark"])
    # wave lines
    off = 0 if frame == 0 else 2
    for y in (4, 10):
        for x in range(0, 16, 4):
            rect(d, x + off, y, 2, 1, PAL["water_wave"])
    sprinkle(d, rng, 16, 16, 6, [PAL["water_light"], PAL["water_dark"]])
    return im


def tile_bedrock(rng):
    im, d = img(16, 16)
    rect(d, 0, 0, 16, 16, PAL["bedrock_base"])
    rect(d, 0, 0, 16, 1, PAL["bedrock_light"])
    rect(d, 0, 14, 16, 2, PAL["bedrock_dark"])
    rect(d, 4, 3, 1, 6, PAL["bedrock_crack"])
    rect(d, 4, 8, 5, 1, PAL["bedrock_crack"])
    rect(d, 11, 2, 1, 5, PAL["bedrock_crack"])
    sprinkle(d, rng, 16, 16, 8, [PAL["bedrock_dark"], PAL["bedrock_light"]])
    return im


# ---------------------------------------------------------------- player
def player_frame(rng, kind):
    """kind: idle | walk0 | walk1 | jump"""
    im, d = img(16, 24)
    # outline silhouette (dark)
    rect(d, 3, 1, 10, 4, PAL["outline"])      # hair
    rect(d, 3, 4, 10, 6, PAL["outline"])      # face
    rect(d, 2, 9, 12, 6, PAL["outline"])      # torso
    rect(d, 1, 10, 2, 4, PAL["outline"])      # left arm
    rect(d, 13, 10, 2, 4, PAL["outline"])     # right arm
    rect(d, 3, 15, 10, 5, PAL["outline"])     # legs
    rect(d, 2, 20, 12, 3, PAL["outline"])     # boots
    # hair
    rect(d, 3, 1, 10, 4, PAL["hair"])
    rect(d, 3, 1, 10, 1, PAL["hair"])
    # face
    rect(d, 3, 4, 10, 6, PAL["skin"])
    rect(d, 3, 4, 10, 1, PAL["skin_dark"])
    # eye (facing right)
    rect(d, 9, 6, 2, 2, PAL["eye"])
    # torso
    rect(d, 2, 9, 12, 6, PAL["shirt"])
    rect(d, 2, 9, 12, 1, PAL["shirt_dark"])
    rect(d, 2, 13, 12, 1, PAL["shirt_dark"])
    # arms
    rect(d, 1, 10, 2, 4, PAL["skin"])
    rect(d, 13, 10, 2, 4, PAL["skin"])
    rect(d, 1, 10, 2, 1, PAL["skin_dark"])
    rect(d, 13, 10, 2, 1, PAL["skin_dark"])
    # legs / boots per frame
    if kind == "idle":
        rect(d, 3, 15, 5, 5, PAL["pants"])
        rect(d, 8, 15, 5, 5, PAL["pants"])
        rect(d, 3, 20, 5, 3, PAL["boots"])
        rect(d, 8, 20, 5, 3, PAL["boots"])
    elif kind == "walk0":
        # left leg forward (down-left), right leg back
        rect(d, 2, 15, 5, 6, PAL["pants"])
        rect(d, 9, 15, 5, 4, PAL["pants"])
        rect(d, 2, 21, 5, 2, PAL["boots"])
        rect(d, 9, 19, 5, 2, PAL["boots"])
    elif kind == "walk1":
        # right leg forward
        rect(d, 2, 15, 5, 4, PAL["pants"])
        rect(d, 9, 15, 5, 6, PAL["pants"])
        rect(d, 2, 19, 5, 2, PAL["boots"])
        rect(d, 9, 21, 5, 2, PAL["boots"])
    elif kind == "jump":
        # legs tucked
        rect(d, 3, 15, 5, 3, PAL["pants"])
        rect(d, 8, 15, 5, 3, PAL["pants"])
        rect(d, 3, 18, 5, 2, PAL["boots"])
        rect(d, 8, 18, 5, 2, PAL["boots"])
    return im


# ---------------------------------------------------------------- slime
def slime_frame(rng, frame):
    im, d = img(16, 14)
    if frame == 0:
        # tall bounce
        rect(d, 3, 2, 10, 11, PAL["outline"])
        rect(d, 3, 2, 10, 10, PAL["slime_base"])
        rect(d, 4, 3, 8, 2, PAL["slime_light"])
        rect(d, 5, 5, 2, 2, PAL["slime_eye"])
        rect(d, 9, 5, 2, 2, PAL["slime_eye"])
        rect(d, 3, 11, 10, 2, PAL["slime_dark"])
    else:
        # squashed
        rect(d, 1, 5, 14, 8, PAL["outline"])
        rect(d, 1, 5, 14, 7, PAL["slime_base"])
        rect(d, 2, 6, 12, 2, PAL["slime_light"])
        rect(d, 5, 7, 2, 2, PAL["slime_eye"])
        rect(d, 9, 7, 2, 2, PAL["slime_eye"])
        rect(d, 1, 11, 14, 2, PAL["slime_dark"])
    return im


# ---------------------------------------------------------------- clouds
def cloud_frame(rng, variant):
    im, d = img(32, 16)
    if variant == 0:
        rect(d, 4, 8, 24, 5, PAL["cloud"])
        rect(d, 7, 5, 9, 4, PAL["cloud"])
        rect(d, 16, 4, 10, 5, PAL["cloud"])
        rect(d, 4, 12, 24, 1, PAL["cloud_shade"])
    else:
        rect(d, 3, 9, 26, 4, PAL["cloud"])
        rect(d, 6, 6, 8, 4, PAL["cloud"])
        rect(d, 17, 5, 9, 5, PAL["cloud"])
        rect(d, 3, 12, 26, 1, PAL["cloud_shade"])
    return im


# ---------------------------------------------------------------- sun / moon / star
def sun_sprite():
    im, d = img(24, 24)
    # rays
    for ang in range(0, 360, 45):
        a = math.radians(ang)
        x = 12 + math.cos(a) * 9
        y = 12 + math.sin(a) * 9
        rect(d, int(x) - 1, int(y) - 1, 3, 3, PAL["sun_ray"])
    # body
    d.ellipse([5, 5, 18, 18], fill=PAL["sun"])
    d.ellipse([7, 7, 16, 16], fill=PAL["sun_hi"])
    return im


def moon_sprite():
    im, d = img(24, 24)
    d.ellipse([4, 4, 19, 19], fill=PAL["moon"])
    d.ellipse([6, 6, 17, 17], fill=PAL["moon_shade"])
    d.ellipse([7, 7, 16, 16], fill=PAL["moon"])
    rect(d, 9, 9, 2, 2, PAL["moon_crater"])
    rect(d, 13, 12, 2, 2, PAL["moon_crater"])
    rect(d, 10, 14, 1, 1, PAL["moon_crater"])
    return im


def star_sprite():
    im, d = img(4, 4)
    px(d, 1, 0, PAL["star"])
    px(d, 0, 1, PAL["star"])
    px(d, 1, 1, PAL["star_blue"])
    px(d, 2, 1, PAL["star"])
    px(d, 1, 2, PAL["star"])
    return im


# ---------------------------------------------------------------- beeps
def beep_wav(path, freq, dur, vol=0.5, decay=0.9):
    rate = 22050
    n = int(rate * dur)
    frames = bytearray()
    for i in range(n):
        t = i / rate
        env = math.exp(-decay * t / dur)
        v = math.sin(2 * math.pi * freq * t) * vol * env
        frames += struct.pack("<h", int(v * 32767))
    with wave.open(str(path), "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(rate)
        w.writeframes(bytes(frames))


# ---------------------------------------------------------------- main
def main():
    rng = random.Random(12345)

    # tiles
    save(tile_grass(rng), TILES / "grass.png")
    save(tile_dirt(rng), TILES / "dirt.png")
    save(tile_stone(rng), TILES / "stone.png")
    save(tile_sand(rng), TILES / "sand.png")
    save(tile_wood(rng), TILES / "wood.png")
    save(tile_leaves(rng), TILES / "leaves.png")
    save(tile_water(rng, 0), TILES / "water_0.png")
    save(tile_water(rng, 1), TILES / "water_1.png")
    save(tile_bedrock(rng), TILES / "bedrock.png")

    # player
    save(player_frame(rng, "idle"), SPRITES / "player_idle.png")
    save(player_frame(rng, "walk0"), SPRITES / "player_walk0.png")
    save(player_frame(rng, "walk1"), SPRITES / "player_walk1.png")
    save(player_frame(rng, "jump"), SPRITES / "player_jump.png")

    # slime
    save(slime_frame(rng, 0), SPRITES / "slime0.png")
    save(slime_frame(rng, 1), SPRITES / "slime1.png")

    # clouds
    save(cloud_frame(rng, 0), SPRITES / "cloud_0.png")
    save(cloud_frame(rng, 1), SPRITES / "cloud_1.png")

    # sun / moon / star
    save(sun_sprite(), SPRITES / "sun.png")
    save(moon_sprite(), SPRITES / "moon.png")
    save(star_sprite(), SPRITES / "star.png")

    # beeps
    beep_wav(BEEPS / "jump.wav", 300, 0.06, 0.35)
    beep_wav(BEEPS / "mine.wav", 220, 0.08, 0.4)
    beep_wav(BEEPS / "build.wav", 520, 0.05, 0.35)
    beep_wav(BEEPS / "hurt.wav", 180, 0.15, 0.45)

    print("assets generated:")
    for p in sorted(OUT.rglob("*")):
        if p.is_file():
            print(" ", p.relative_to(OUT), p.stat().st_size, "bytes")


if __name__ == "__main__":
    main()
