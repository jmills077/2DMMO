"""Adds the island's new ground tiles to 2dmmo/art/terrain.png (atlas columns 10-16):
sand, dry grass, mud, ash, blight, lava (solid), sea (solid).
Keeps columns 0-9 as they are. Run from the repository root:
    python3 tools/world_map/terrain_tiles.py"""
import os, random
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
PATH = os.path.join(ROOT, "2dmmo", "art", "terrain.png")
NEW = [  # name, base, [(chance, color)]
    ("sand", "e2cf96", [(0.12, "d4bd7e"), (0.06, "efe0b0"), (0.02, "c8b070")]),
    ("dry_grass", "c2a956", [(0.14, "ad9445"), (0.06, "d6c070"), (0.04, "7f9a4a")]),
    ("mud", "5b5a3a", [(0.14, "4a4a2e"), (0.06, "6e6a44"), (0.04, "3f6a44")]),
    ("ash", "4e4240", [(0.14, "3c3230"), (0.07, "66574f"), (0.015, "a8452a")]),
    ("blight", "6a5864", [(0.14, "574755"), (0.06, "7d6a76"), (0.03, "3f3442")]),
    ("lava", "e8601c", [(0.16, "f08a2a"), (0.10, "c8401a"), (0.04, "ffc050")]),
    ("sea", "2a5a92", [(0.12, "23507f"), (0.05, "3b6ea6")]),
]


def rgb(h):
    return tuple(int(h[i:i + 2], 16) for i in (0, 2, 4)) + (255,)


def main():
    old = Image.open(PATH).convert("RGBA").crop((0, 0, 160, 16))
    img = Image.new("RGBA", (160 + 16 * len(NEW), 16))
    img.paste(old, (0, 0))
    rnd = random.Random(31)
    px = img.load()
    for i, (name, base, acc) in enumerate(NEW):
        x0 = 160 + i * 16
        for y in range(16):
            for x in range(16):
                c, r = base, rnd.random()
                for p, col in acc:
                    if r < p:
                        c = col
                        break
                    r -= p
                px[x0 + x, y] = rgb(c)
        if name == "sea":  # a few wave crests
            for (x, y) in [(2, 3), (3, 3), (4, 2), (10, 9), (11, 9), (12, 8), (5, 13), (6, 13)]:
                px[x0 + x, y] = rgb("6f9cc8")
    img.save(PATH)
    print("terrain atlas:", img.size)


if __name__ == "__main__":
    main()
