"""Builds the island world map (World Map v2) for the game.

Writes, into the Godot project's data/ folder:
  world_terrain.png  one pixel = one ground tile (colors listed in world_map.json)
  world_zones.png    one pixel = which zone that tile belongs to (clear = sea)
  world_map.json     where the map sits in the world, and what each color means
and a labelled preview picture (world_map_preview.png) next to this script.

Run from the repository root:  python3 tools/world_map/make_world_map.py
Both PNGs can also be painted by hand (for example in Pixelorama): use only
the colors listed in world_map.json. Re-running this script overwrites them.

The layout is the "World Map v2" plan: one island, safe in the west and
dangerous in the east. The plan is drawn in squares ("units"); one unit is
4 x 4 tiles, so the 96 x 64 unit plan becomes 384 x 256 tiles.
"""
import json, math, os, random, sys
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
DATA = os.path.join(ROOT, "2dmmo", "data")
HERE = os.path.dirname(os.path.abspath(__file__))

UNIT = 4                        # tiles per plan square
GW, GH = 96, 64                 # plan size in units
W, H = GW * UNIT, GH * UNIT     # 384 x 256 tiles
# Home Vale (scenes/main.tscn, tiles 0,0 to 48,30) sits with its town square
# (tile 24,15) on the plan's town spot (unit 36,31).
ORIGIN = (24 - 36 * UNIT, 15 - 31 * UNIT)    # world tile of the map's top-left pixel
VALE = (0, 0, 48, 30)                         # hand-made map, kept as it is (inside its 1-tile ring)

TILE_COLORS = {
    "grass": "5a9e4b", "flowers": "6fb35a", "path": "b08a5a", "water": "3b7bc4",
    "floor": "8a7a68", "forest": "2f6b3a", "forest_moss": "3f7f48", "stone": "8d8d86",
    "snow": "e8eef4", "cliff": "4a4a52", "sand": "e6d39a", "dry_grass": "c9b458",
    "mud": "5b5a3a", "ash": "5a4a46", "blight": "6e5a66", "lava": "e8601c", "sea": "1f4f86",
}
ZONES = [  # id, name, tier, map color
    ("home_vale", "Home Vale", 1, "9fd88a"),
    ("stonecrag_highlands", "Stonecrag Highlands", 2, "b8a48c"),
    ("whispering_woods", "Whispering Woods", 2, "4f9a5a"),
    ("saltwind_coast", "Saltwind Coast", 2, "f3e3b5"),
    ("sunscorch_scrub", "Sunscorch Scrub", 2, "e9c46a"),
    ("frostpine_tundra", "Frostpine Tundra", 3, "dbe9f4"),
    ("mirefen_swamp", "Mirefen Swamp", 3, "6f8a5c"),
    ("emberpeak", "Emberpeak", 4, "c8553d"),
    ("blighted_wastes", "Blighted Wastes", 4, "8c6f7d"),
    ("gull_isle", "Gull Isle", 2, "f0dca0"),
]
ZID = {z[0]: i for i, z in enumerate(ZONES)}

random.seed(11)


def roughen(poly, depth=4, amp=0.9):
    pts = poly[:]
    for _ in range(depth):
        new = []
        for i in range(len(pts)):
            a, b = pts[i], pts[(i + 1) % len(pts)]
            new.append(a)
            L = math.hypot(b[0] - a[0], b[1] - a[1]) or 1
            nx, ny = -(b[1] - a[1]) / L, (b[0] - a[0]) / L
            o = random.uniform(-1, 1) * amp * L * 0.18
            new.append(((a[0] + b[0]) / 2 + nx * o, (a[1] + b[1]) / 2 + ny * o))
        pts = new
        amp *= 0.8
    return pts


# ---- the plan (units) ----
MAIN = [(19,13),(26,12),(31,14),(36,17),(43,19),(50,17),(57,14),(62,12),(66,7),(70,9),(72,15),
        (80,18),(88,23),(93,31),(91,39),(87,45),(90,51),(84,57),(74,55),(64,59),(54,57),(45,61),
        (36,59),(28,57),(22,53),(18,47),(15,40),(16,32),(17,24)]
NORTH = [(20,13),(23,7),(29,3),(39,2),(49,3),(56,5),(54,8),(46,8),(39,9),(31,11),(25,12)]
ARM = [(13,11),(19,12),(15,19),(12,27),(10,36),(8,45),(5,49),(3,44),(5,33),(7,23),(9,15)]
ISLE = [(4,55),(8,53),(11,56),(9,60),(5,60)]
PAINT = [  # later wins
    ("sunscorch_scrub", [(0,0),(96,0),(96,64),(0,64)]),
    ("frostpine_tundra", [(-5,-5),(61,-5),(60,9),(40,10),(30,12),(19,13),(14,15),(14,69),(-5,69)]),
    ("stonecrag_highlands", [(14,11),(30,12),(37,15),(38,21),(31,25),(22,27),(14,28)]),
    ("whispering_woods", [(14,35),(25,35),(34,39),(41,42),(42,50),(30,52),(14,52)]),
    ("home_vale", [(14,28),(22,27),(31,25),(38,21),(46,25),(47,35),(41,42),(34,39),(25,35),(14,35)]),
    ("saltwind_coast", [(14,50),(30,52),(42,50),(52,52),(63,54),(64,69),(14,69)]),
    ("mirefen_swamp", [(58,42),(64,38),(73,40),(78,46),(76,54),(76,69),(64,69),(63,54),(59,51)]),
    ("blighted_wastes", [(61,10),(61,-5),(101,-5),(101,37),(84,40),(73,40),(64,38),(62,30)]),
    ("emberpeak", [(73,40),(84,40),(101,37),(101,69),(76,69),(76,54),(78,46)]),
    ("gull_isle", [(-5,52),(13,52),(13,69),(-5,69)]),
]
RIVER = [(25,17),(28,21),(33,24),(38.5,26),(38.5,36),(36,40),(32,44),(33,48),(36,53),(37,59)]
LAKES = [(22,18,2.6,1.8), (23,44,3,2)]
CANYON = [(69,10),(72,15),(76,20),(80,24.5)]
KEEP = (81.5, 26.5)
VOLCANO = (88, 50)
GATE_W, GATE_N, GATE_E, GATE_S = (30.0,31), (35.9,27.1), (41.9,31), (36.1,34.9)
ROADS = [
    [GATE_N, (34,25), (29,22.5), (25,20.5)],                  # north to Mistfall Lake
    [(25,20.5), (22,15), (21,11), (27,8), (34,6)],            # on over the land bridge to the tundra
    [GATE_W, (26,31), (23,35), (21,40), (21,43)],             # west then south into the Woods
    [GATE_S, (37,40), (40,46), (42,51), (44,56)],             # south over the river to the coast
    [GATE_E, (52,32), (60,31), (64,24), (66,16), (68.5,10.5)],# east over the plains to Wrecker's Point
    [(52,32), (58,38), (64,45)],                              # fork to the swamp
    [(60,31), (68,36), (74,35)],                              # fork to the dungeon in the wastes
]
LABELS = {"home_vale":(37.5,33),"stonecrag_highlands":(16,24.5),"whispering_woods":(17,46),
          "saltwind_coast":(42,57),"sunscorch_scrub":(48,27),"mirefen_swamp":(62,47),
          "blighted_wastes":(64.5,25),"emberpeak":(81,42),"frostpine_tundra":(32,4.5),"gull_isle":(1.5,49.2)}


def to_tile(p):
    return (p[0] * UNIT, p[1] * UNIT)


def main():
    land = Image.new("L", (W, H), 0)
    d = ImageDraw.Draw(land)
    for poly in (MAIN, NORTH, ARM):
        d.polygon([to_tile(p) for p in roughen(poly)], fill=255)
    d.polygon([to_tile(p) for p in roughen(ISLE, 3)], fill=255)
    zimg = Image.new("L", (W, H), 0)
    dz = ImageDraw.Draw(zimg)
    for zid, poly in PAINT:
        dz.polygon([to_tile(p) for p in poly], fill=ZID[zid] + 1)
    # wobble the straight zone borders: look the zone up a few tiles away, smoothly varying
    warp = []
    for _ in range(2):
        small = Image.new("L", (GW // 6, GH // 6))
        small.putdata([random.randrange(256) for _ in range(small.width * small.height)])
        warp.append(small.resize((W, H), Image.BICUBIC).filter(ImageFilter.GaussianBlur(6)))

    vx0, vy0 = VALE[0] - ORIGIN[0], VALE[1] - ORIGIN[1]
    vx1, vy1 = vx0 + VALE[2], vy0 + VALE[3]
    zone = [[None] * W for _ in range(H)]
    for y in range(H):
        for x in range(W):
            if vx0 - 3 <= x < vx1 + 3 and vy0 - 3 <= y < vy1 + 3:
                zone[y][x] = ZID["home_vale"]
            elif land.getpixel((x, y)) > 127:
                wx = min(W - 1, max(0, x + int((warp[0].getpixel((x, y)) - 128) / 10)))
                wy = min(H - 1, max(0, y + int((warp[1].getpixel((x, y)) - 128) / 10)))
                zone[y][x] = zimg.getpixel((wx, wy)) - 1

    rng = random.Random(2026)
    T = [["sea"] * W for _ in range(H)]

    def zone_name(x, y):
        z = zone[y][x]
        return None if z is None else ZONES[z][0]

    def pick(base, accents):
        r = rng.random()
        for prob, t in accents:
            if r < prob:
                return t
            r -= prob
        return base

    BASE = {
        "home_vale": ("grass", [(0.08, "flowers")]),
        "stonecrag_highlands": ("stone", [(0.05, "grass")]),
        "whispering_woods": ("forest", [(0.08, "forest_moss")]),
        "saltwind_coast": ("sand", [(0.10, "dry_grass"), (0.04, "grass")]),
        "sunscorch_scrub": ("dry_grass", [(0.10, "sand"), (0.04, "grass")]),
        "frostpine_tundra": ("snow", [(0.07, "stone")]),
        "mirefen_swamp": ("mud", [(0.12, "forest_moss"), (0.04, "grass")]),
        "emberpeak": ("ash", [(0.10, "stone")]),
        "blighted_wastes": ("blight", [(0.10, "stone"), (0.03, "ash")]),
        "gull_isle": ("sand", [(0.15, "grass")]),
    }
    for y in range(H):
        for x in range(W):
            z = zone_name(x, y)
            if z:
                b, acc = BASE[z]
                if z == "stonecrag_highlands" and y < 16 * UNIT + rng.randint(-2, 2):
                    b, acc = "snow", [(0.08, "stone")]
                T[y][x] = pick(b, acc)

    # beaches: land within 2 tiles of the sea
    sea = Image.new("L", (W, H), 0)
    for y in range(H):
        for x in range(W):
            if zone[y][x] is None:
                sea.putpixel((x, y), 255)
    near = sea.filter(ImageFilter.MaxFilter(5))
    SHORE = {"frostpine_tundra": "snow", "emberpeak": "ash", "blighted_wastes": "stone",
             "stonecrag_highlands": "stone", "mirefen_swamp": "mud"}
    for y in range(H):
        for x in range(W):
            z = zone_name(x, y)
            if z and near.getpixel((x, y)) > 0:
                T[y][x] = SHORE.get(z, "sand")

    def blob(cx, cy, r, tile, only=None, jitter=0.35):
        for y in range(int(cy - r - 2), int(cy + r + 3)):
            for x in range(int(cx - r - 2), int(cx + r + 3)):
                if 0 <= x < W and 0 <= y < H and zone[y][x] is not None:
                    if only and zone_name(x, y) not in only:
                        continue
                    if math.hypot(x + 0.5 - cx, y + 0.5 - cy) <= r * (1 + rng.uniform(-jitter, jitter)):
                        T[y][x] = tile

    def scatter(zid, n, rmin, rmax, tile, avoid=None):
        cells = [(x, y) for y in range(H) for x in range(W) if zone_name(x, y) == zid and near.getpixel((x, y)) == 0]
        for _ in range(n):
            x, y = rng.choice(cells)
            if avoid and any(math.hypot(x - ax, y - ay) < ar for ax, ay, ar in avoid):
                continue
            blob(x + 0.5, y + 0.5, rng.uniform(rmin, rmax), tile, only=[zid])

    lake_tiles = [(to_tile((cx, cy)), rx * UNIT, ry * UNIT) for cx, cy, rx, ry in LAKES]
    keep_t = to_tile(KEEP)
    vale_c = ((vx0 + vx1) / 2, (vy0 + vy1) / 2)
    avoid = [(p[0], p[1], 14) for (p, _, _) in lake_tiles] + [(keep_t[0], keep_t[1], 16), (vale_c[0], vale_c[1], 40)]
    scatter("stonecrag_highlands", 22, 1.5, 3.5, "cliff", avoid)
    scatter("frostpine_tundra", 18, 1.5, 3.0, "cliff", avoid)
    scatter("blighted_wastes", 22, 1.5, 3.5, "cliff", avoid)
    scatter("emberpeak", 14, 1.5, 3.0, "cliff", avoid)
    scatter("emberpeak", 8, 1.5, 3.0, "lava", avoid)
    scatter("mirefen_swamp", 26, 1.5, 4.0, "water", avoid)
    scatter("sunscorch_scrub", 10, 2.0, 5.0, "sand", avoid)
    scatter("whispering_woods", 10, 2.0, 4.0, "forest_moss", avoid)
    scatter("home_vale", 14, 1.5, 3.0, "flowers", avoid)
    vt = to_tile(VOLCANO)
    blob(vt[0], vt[1], 9, "cliff", jitter=0.15)
    blob(vt[0], vt[1], 5, "lava", jitter=0.1)
    for (c, rx, ry) in lake_tiles:
        for y in range(int(c[1] - ry - 2), int(c[1] + ry + 3)):
            for x in range(int(c[0] - rx - 2), int(c[0] + rx + 3)):
                if ((x + 0.5 - c[0]) / rx) ** 2 + ((y + 0.5 - c[1]) / ry) ** 2 <= 1 + rng.uniform(-0.12, 0.12):
                    T[y][x] = "water"

    def seg_dist(px, py, a, b):
        ax, ay = a; bx, by = b
        dx, dy = bx - ax, by - ay
        L2 = dx * dx + dy * dy or 1
        t = max(0, min(1, ((px - ax) * dx + (py - ay) * dy) / L2))
        return math.hypot(px - (ax + t * dx), py - (ay + t * dy))

    def line(points, half, tile, keep_sea=True, only_if=None):
        pts = [to_tile(p) for p in points]
        for a, b in zip(pts, pts[1:]):
            for y in range(int(min(a[1], b[1]) - half - 2), int(max(a[1], b[1]) + half + 3)):
                for x in range(int(min(a[0], b[0]) - half - 2), int(max(a[0], b[0]) + half + 3)):
                    if not (0 <= x < W and 0 <= y < H):
                        continue
                    if keep_sea and zone[y][x] is None:
                        continue
                    if only_if and not only_if(T[y][x]):
                        continue
                    if seg_dist(x + 0.5, y + 0.5, a, b) <= half:
                        T[y][x] = tile

    # Silverrun River, 2 tiles wide (lines up with the river in Home Vale), widening to the sea
    line(RIVER[:-2], 1.0, "water")
    line(RIVER[-3:], 1.6, "water", keep_sea=False)
    # Shatterscar Canyon: cliff walls, stone floor
    line(CANYON, 4.5, "cliff")
    line(CANYON, 2.0, "stone")
    # Hollowcrown Keep: walled yard, gate towards the canyon
    kx, ky = keep_t
    for y in range(int(ky - 7), int(ky + 8)):
        for x in range(int(kx - 7), int(kx + 8)):
            edge = abs(x + 0.5 - kx) > 5.5 or abs(y + 0.5 - ky) > 5.5
            T[y][x] = "cliff" if edge else "floor"
    for y in range(int(ky - 8), int(ky - 4)):
        for x in range(int(kx - 8), int(kx - 4)):
            T[y][x] = "stone"
    # Roads (2 tiles wide; they bridge rivers and lakes)
    for r in ROADS:
        line(r, 1.0, "path")

    # Home Vale's ring: the old map had water all round; open it up to the island.
    # Keep its river (tiles 33-34) and open the four gates as roads.
    rows = []
    for y in range(H):
        for x in range(W):
            wx, wy = x + ORIGIN[0], y + ORIGIN[1]
            if VALE[0] <= wx < VALE[0] + VALE[2] and VALE[1] <= wy < VALE[1] + VALE[3]:
                inner = VALE[0] < wx < VALE[0] + VALE[2] - 1 and VALE[1] < wy < VALE[1] + VALE[3] - 1
                if inner:
                    T[y][x] = None            # keep main.tscn's tiles
                elif 33 <= wx <= 34:
                    T[y][x] = "water"
                elif (wx in (0, VALE[2] - 1) and 14 <= wy <= 16) or (wy == 0 and 22 <= wx <= 25) or (wy == VALE[3] - 1 and 23 <= wx <= 24):
                    T[y][x] = "path"
                else:
                    T[y][x] = "flowers" if rng.random() < 0.08 else "grass"

    # ---- write ----
    timg = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    zimg2 = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    hexrgb = lambda h: tuple(int(h[i:i + 2], 16) for i in (0, 2, 4))
    for y in range(H):
        for x in range(W):
            if T[y][x] is not None:
                timg.putpixel((x, y), hexrgb(TILE_COLORS[T[y][x]]) + (255,))
            if zone[y][x] is not None:
                zimg2.putpixel((x, y), hexrgb(ZONES[zone[y][x]][3]) + (255,))
    timg.save(os.path.join(DATA, "world_terrain.png"))
    zimg2.save(os.path.join(DATA, "world_zones.png"))
    boxes = {}
    for y in range(H):
        for x in range(W):
            if zone[y][x] is not None:
                z = ZONES[zone[y][x]][0]
                b = boxes.setdefault(z, [x, y, x, y])
                b[0] = min(b[0], x); b[1] = min(b[1], y); b[2] = max(b[2], x); b[3] = max(b[3], y)
    meta = {
        "_help": [
            "The island. world_terrain.png has one pixel per ground tile; world_zones.png says which zone each tile is in.",
            "origin: the world tile of the pictures' top-left pixel. Clear pixels in world_terrain.png keep the tiles of scenes/main.tscn (Home Vale's hand-made map).",
            "Paint the pictures with the colors below only. Made by tools/world_map/make_world_map.py (running it again overwrites hand edits).",
        ],
        "origin": list(ORIGIN),
        "size": [W, H],
        "tiles": {"#" + c: t for t, c in TILE_COLORS.items()},
        "zones": {"#" + z[3]: z[0] for z in ZONES},
    }
    json.dump(meta, open(os.path.join(DATA, "world_map.json"), "w"), indent="\t")
    print("zone boxes in world tiles [x, y, w, h]:")
    for z, b in boxes.items():
        print("  %-22s [%d, %d, %d, %d]" % (z, b[0] + ORIGIN[0], b[1] + ORIGIN[1], b[2] - b[0] + 1, b[3] - b[1] + 1))
    preview(timg, zone, boxes)


def preview(timg, zone, boxes, S=4):
    img = Image.new("RGB", (W * S, H * S), "#" + TILE_COLORS["sea"])
    base = timg.copy()
    # fill the kept Vale with grass in the preview
    px = base.load()
    for y in range(H):
        for x in range(W):
            if px[x, y][3] == 0 and zone[y][x] is not None:
                px[x, y] = (90, 158, 75, 255)
    img.paste(base.resize((W * S, H * S), Image.NEAREST), (0, 0), base.resize((W * S, H * S), Image.NEAREST))
    d = ImageDraw.Draw(img)
    for y in range(H):
        for x in range(W):
            z = zone[y][x]
            if z is None:
                continue
            if x + 1 < W and zone[y][x + 1] is not None and zone[y][x + 1] != z:
                d.line([(x + 1) * S, y * S, (x + 1) * S, (y + 1) * S], fill="#111", width=2)
            if y + 1 < H and zone[y + 1][x] is not None and zone[y + 1][x] != z:
                d.line([x * S, (y + 1) * S, (x + 1) * S, (y + 1) * S], fill="#111", width=2)
    vx, vy = -ORIGIN[0] * S, -ORIGIN[1] * S
    d.rectangle([vx, vy, vx + 48 * S, vy + 30 * S], outline="#ffffff", width=2)
    f = ImageFont.truetype("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 20)
    for zid, (ux, uy) in LABELS.items():
        z = ZONES[ZID[zid]]
        d.text((ux * UNIT * S, uy * UNIT * S), "%s (T%d)" % (z[1], z[2]), font=f, fill="#111", stroke_width=4, stroke_fill="#fff")
    img.save(os.path.join(HERE, "world_map_preview.png"))


if __name__ == "__main__":
    main()
