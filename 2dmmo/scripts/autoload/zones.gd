extends Node
## The world: one island split into zones (Home Vale, Whispering Woods,
## Stonecrag Highlands...), built when the world loads.
##
## The island's ground comes from data/world_terrain.png (one pixel per tile)
## and which zone each tile belongs to from data/world_zones.png; the colors
## are listed in data/world_map.json. Home Vale's own ground, trees and rocks
## come from scenes/main.tscn (made by tools/build_scenes.gd): clear pixels in
## world_terrain.png leave those tiles alone. data/zones.json then adds each
## zone's small ground details, resource nodes and creatures.
## Every window builds the same thing (placement uses each zone's seed), so
## the server and players agree on every node's name and position.

const ZONES_PATH := "res://data/zones.json"
const MAP_PATH := "res://data/world_map.json"
const TERRAIN_PATH := "res://data/world_terrain.png"
const ZONE_MAP_PATH := "res://data/world_zones.png"
const TILE := 16
## Home Vale's hand-made map (scenes/main.tscn).
const VALE_RECT := Rect2i(0, 0, 48, 30)
## Terrain atlas cells in art/terrain.png (and art/terrain_tileset.tres).
const TILES := {
	"grass": Vector2i(0, 0), "flowers": Vector2i(1, 0), "path": Vector2i(2, 0),
	"water": Vector2i(3, 0), "floor": Vector2i(4, 0), "forest": Vector2i(5, 0),
	"forest_moss": Vector2i(6, 0), "stone": Vector2i(7, 0), "snow": Vector2i(8, 0),
	"cliff": Vector2i(9, 0), "sand": Vector2i(10, 0), "dry_grass": Vector2i(11, 0),
	"mud": Vector2i(12, 0), "ash": Vector2i(13, 0), "blight": Vector2i(14, 0),
	"lava": Vector2i(15, 0), "sea": Vector2i(16, 0),
}
## Nobody can walk on these.
const SOLID := ["water", "cliff", "lava", "sea"]
## Nothing can be placed on these.
const BLOCKED := ["water", "cliff", "lava", "sea", "path", "floor"]
const MIN_SPACING := 2

var zones: Array = []
## The whole map in tiles (all zones together). Cameras stop at its edge.
var world_rect := VALE_RECT

## The island pictures, read into tile lists (one entry per pixel).
var _map_rect := Rect2i()
var _terrain := PackedByteArray()   # index into _tile_names, 255 = keep main.tscn's tile
var _zone_map := PackedByteArray()  # index into zones + 1, 0 = sea
var _tile_names: Array[String] = []
var _zone_boxes := {}               # zone id -> Rect2i around its tiles

var _occupied := {}  # Vector2i -> true
var _decor_count := 0


func _enter_tree() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ZONES_PATH))
	if parsed is Dictionary:
		zones = parsed.get("zones", [])
	_load_island()
	for zone: Dictionary in zones:
		if zone.has("rect"):
			world_rect = world_rect.merge(_rect(zone.rect))
		if not _zone_boxes.has(zone.id) and zone.has("rect"):
			_zone_boxes[zone.id] = _rect(zone.rect)


## Reads the island pictures (data/world_terrain.png and world_zones.png).
func _load_island() -> void:
	var meta: Variant = JSON.parse_string(FileAccess.get_file_as_string(MAP_PATH))
	if not meta is Dictionary:
		return
	var terrain := _image(TERRAIN_PATH)
	var zone_image := _image(ZONE_MAP_PATH)
	if terrain == null or zone_image == null:
		push_error("The island pictures in data/ could not be read.")
		return
	var origin: Array = meta.get("origin", [0, 0])
	_map_rect = Rect2i(int(origin[0]), int(origin[1]), terrain.get_width(), terrain.get_height())
	world_rect = world_rect.merge(_map_rect)
	var tile_of := {}   # "rrggbb" -> index into _tile_names
	for color: String in meta.get("tiles", {}):
		_tile_names.append(str(meta.tiles[color]))
		tile_of[color.trim_prefix("#").to_lower()] = _tile_names.size() - 1
	var zone_of := {}   # "rrggbb" -> index into zones + 1
	for color: String in meta.get("zones", {}):
		for i in zones.size():
			if zones[i].id == meta.zones[color]:
				zone_of[color.trim_prefix("#").to_lower()] = i + 1
	var size := _map_rect.size
	_terrain.resize(size.x * size.y)
	_zone_map.resize(size.x * size.y)
	var lows := {}
	var highs := {}
	for y in size.y:
		for x in size.x:
			var i := y * size.x + x
			var c := terrain.get_pixel(x, y)
			_terrain[i] = 255 if c.a < 0.5 else int(tile_of.get(c.to_html(false), 255))
			var z := zone_image.get_pixel(x, y)
			var zi: int = 0 if z.a < 0.5 else int(zone_of.get(z.to_html(false), 0))
			_zone_map[i] = zi
			if zi > 0:
				var id: String = zones[zi - 1].id
				var cell := Vector2i(x, y) + _map_rect.position
				lows[id] = cell if not lows.has(id) else Vector2i(mini(lows[id].x, cell.x), mini(lows[id].y, cell.y))
				highs[id] = cell if not highs.has(id) else Vector2i(maxi(highs[id].x, cell.x), maxi(highs[id].y, cell.y))
	for id: String in lows:
		_zone_boxes[id] = Rect2i(lows[id], highs[id] - lows[id] + Vector2i.ONE)


func _image(path: String) -> Image:
	var texture := load(path) as Texture2D
	return texture.get_image() if texture != null else null


## Paints every zone and places its nodes. Called by main.gd in every window.
func build(world: Node) -> void:
	var ground := world.get_node("Ground") as TileMapLayer
	var entities := world.get_node("Entities")
	_occupied.clear()
	for child: Node in entities.get_children():
		if child is Node2D:
			_occupied[_cell_of((child as Node2D).position)] = true
	_paint_island(ground)
	for zone: Dictionary in zones:
		_paint(zone, ground)
	# Anything the pictures don't cover is sea.
	for cell in _cells(world_rect):
		if ground.get_cell_source_id(cell) == -1:
			_paint_cell(ground, cell, "sea")
	for zone: Dictionary in zones:
		_spawn(zone, ground, entities)


## The zone a point is in ({} at sea).
func zone_at(where: Vector2) -> Dictionary:
	return zone_of_cell(_cell_of(where))


func zone_of_cell(cell: Vector2i) -> Dictionary:
	if VALE_RECT.has_point(cell):
		for zone: Dictionary in zones:
			if zone.id == "home_vale":
				return zone
	if _map_rect.has_point(cell):
		var local := cell - _map_rect.position
		var zi := _zone_map[local.y * _map_rect.size.x + local.x]
		return zones[zi - 1] if zi > 0 else {}
	for zone: Dictionary in zones:
		if zone.has("rect") and _rect(zone.rect).has_point(cell):
			return zone
	return {}


## True if someone can stand here (on land, not in water, lava or a cliff).
func is_open_ground(where: Vector2) -> bool:
	var cell := _cell_of(where)
	if not world_rect.has_point(cell):
		return false
	var world := Server.world as Node
	if world == null or not world.has_node("Ground"):
		return true
	var tile := _tile_name(world.get_node("Ground") as TileMapLayer, cell)
	return tile != "" and tile not in SOLID


## The world's edges in pixels, for cameras.
func world_pixels() -> Rect2:
	return Rect2(world_rect.position * TILE, world_rect.size * TILE)


# --- Ground ---

func _paint_island(ground: TileMapLayer) -> void:
	var size := _map_rect.size
	for y in size.y:
		for x in size.x:
			var t := _terrain[y * size.x + x]
			if t != 255:
				_paint_cell(ground, Vector2i(x, y) + _map_rect.position, _tile_names[t])


func _paint(zone: Dictionary, ground: TileMapLayer) -> void:
	var area := zone_box(zone)
	var rng := RandomNumberGenerator.new()
	rng.seed = int(zone.get("seed", 1))
	for op: Dictionary in zone.get("ground", []):
		if op.has("fill"):
			var accent := str(op.get("accent", ""))
			var chance := float(op.get("accent_chance", 0.0))
			for cell in _cells(area):
				var tile := accent if accent != "" and rng.randf() < chance else str(op.fill)
				_paint_cell(ground, cell, tile)
		elif op.has("border"):
			for cell in _cells(area):
				if cell.x == area.position.x or cell.y == area.position.y \
						or cell.x == area.end.x - 1 or cell.y == area.end.y - 1:
					_paint_cell(ground, cell, str(op.border))
		elif op.has("rect"):
			var chance := float(op.get("chance", 1.0))
			for cell in _cells(_rect(op.rect)):
				if chance >= 1.0 or rng.randf() < chance:
					_paint_cell(ground, cell, str(op.tile))
		elif op.has("ellipse"):
			var e: Array = op.ellipse
			var center := Vector2(float(e[0]), float(e[1]))
			var radius := Vector2(float(e[2]), float(e[3]))
			var box := Rect2i(Vector2i(center - radius) - Vector2i.ONE, Vector2i(radius * 2.0) + Vector2i(3, 3))
			for cell in _cells(box):
				var d := (Vector2(cell) + Vector2(0.5, 0.5) - center) / radius
				if d.length_squared() <= 1.0:
					_paint_cell(ground, cell, str(op.tile))


func _paint_cell(ground: TileMapLayer, cell: Vector2i, tile: String) -> void:
	if TILES.has(tile):
		ground.set_cell(cell, 0, TILES[tile])


func _tile_name(ground: TileMapLayer, cell: Vector2i) -> String:
	var coords := ground.get_cell_atlas_coords(cell)
	for tile_name: String in TILES:
		if TILES[tile_name] == coords:
			return tile_name
	return ""


# --- Nodes and creatures ---

func _spawn(zone: Dictionary, ground: TileMapLayer, entities: Node) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(zone.get("seed", 1)) * 7919
	var index := 0
	for spec: Dictionary in zone.get("spawns", []):
		var fishing := str(spec.get("type", "")) == "fishing"
		var area := _rect(spec.area) if spec.has("area") else zone_box(zone)
		# Without an area, keep out of Home Vale's hand-made map.
		var skip_vale := not spec.has("area")
		var cells := _free_cells(area, ground, fishing).filter(
				func(c: Vector2i) -> bool: return zone_of_cell(c).get("id", "") == zone.id \
						and not (skip_vale and VALE_RECT.grow(2).has_point(c)))
		for i in int(spec.get("count", 0)):
			if cells.is_empty():
				push_warning("Zone %s: no room for %s" % [zone.id, spec.get("name", "?")])
				break
			var cell: Vector2i = cells.pop_at(rng.randi_range(0, cells.size() - 1))
			if _crowded(cell):
				cells = cells.filter(func(c: Vector2i) -> bool: return not _crowded(c))
				if cells.is_empty():
					break
				cell = cells.pop_at(rng.randi_range(0, cells.size() - 1))
			var node := _make(spec)
			if node == null:
				break
			index += 1
			node.name = "Z_%s_%d" % [zone.id, index]
			node.position = Vector2(cell * TILE) + Vector2(TILE, TILE) / 2.0
			node.set_meta("zone", zone.id)
			entities.add_child(node)
			_occupied[cell] = true


## Open cells in an area, or (fishing) water cells next to land.
func _free_cells(area: Rect2i, ground: TileMapLayer, fishing: bool) -> Array:
	var result: Array = []
	for cell in _cells(area):
		var tile := _tile_name(ground, cell)
		if fishing:
			if tile not in ["water", "sea"]:
				continue
			var shore := false
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var next := _tile_name(ground, cell + d)
				if next != "" and next not in SOLID:
					shore = true
			if shore:
				result.append(cell)
		elif tile != "" and tile not in BLOCKED:
			result.append(cell)
	return result


func _crowded(cell: Vector2i) -> bool:
	for x in range(-MIN_SPACING + 1, MIN_SPACING):
		for y in range(-MIN_SPACING + 1, MIN_SPACING):
			if _occupied.has(cell + Vector2i(x, y)):
				return true
	return false


func _make(spec: Dictionary) -> Node2D:
	var node: Node2D
	match str(spec.get("type", "")):
		"tree":
			node = load("res://scenes/tree.tscn").instantiate()
			node.set("display_name", str(spec.get("name", "Tree")))
			node.set("log_item", str(spec.get("item", "log")))
			var logs: Array = spec.get("logs", [2, 3])
			node.set("logs_min", int(logs[0]))
			node.set("logs_max", int(logs[1]))
			node.set("grow_seconds", float(spec.get("grow_seconds", 90.0)))
			node.set("grown_texture", load("res://art/%s.png" % spec.get("variant", "tree")))
		"node", "fishing":
			node = load("res://scenes/ore_rock.tscn").instantiate()
			var fishing := str(spec.type) == "fishing"
			node.set("display_name", str(spec.get("name", "")))
			node.set("item_id", str(spec.get("item", "")))
			node.set("verb", "fish at" if fishing else str(spec.get("verb", "gather")))
			node.set("drops", spec.get("drops", {}))
			node.set("respawn_seconds", float(spec.get("respawn", 60.0)))
			node.set("gather_seconds", float(spec.get("gather_seconds", 1.5)))
			var yields: Array = spec.get("yield", [1, 1])
			node.set("yield_min", int(yields[0]))
			node.set("yield_max", int(yields[1]))
			var art: Texture2D = load("res://art/%s.png" % spec.get("art", "fishing_spot" if fishing else "herb"))
			node.set("full_texture", art)
			(node.get_node("Sprite2D") as Sprite2D).texture = art
			if spec.has("depleted_art"):
				node.set("depleted_texture", load("res://art/%s.png" % spec.depleted_art))
			node.set("hide_when_depleted", fishing or bool(spec.get("hide_when_depleted", not spec.has("depleted_art"))))
			node.set("sprite_set", str(spec.get("sprite_set", "")))
			node.set("depleted_sprite_set", str(spec.get("depleted_sprite_set", "")))
			if fishing:
				# Fishing spots sit on water: reachable from the shore, never solid.
				(node as CollisionObject2D).collision_layer = 2
		"decor":
			# Scenery: a picture with a small solid base (forest trees, boulders).
			var arts: Array = spec.get("art", ["tree"])
			var art: Texture2D = load("res://art/%s.png" % arts[_decor_count % arts.size()])
			_decor_count += 1
			var body := StaticBody2D.new()
			body.collision_layer = 1
			body.collision_mask = 0
			var sprite := Sprite2D.new()
			sprite.texture = art
			sprite.position = Vector2(0, 8 - art.get_height() / 2.0)
			sprite.modulate = Color(0.78, 0.84, 0.8)  # a little darker: scenery, not a resource
			body.add_child(sprite)
			var shape := CollisionShape2D.new()
			var rect := RectangleShape2D.new()
			rect.size = Vector2(6, 5)
			shape.shape = rect
			shape.position = Vector2(0, 5)
			body.add_child(shape)
			node = body
		"creature":
			node = load("res://scenes/mob.tscn").instantiate()
			node.set("display_name", str(spec.get("name", "Creature")))
			node.set("sprite_set", str(spec.get("sprite_set", "deer")))
			node.set("max_health", int(spec.get("health", 20)))
			node.set("speed", float(spec.get("speed", 30.0)))
			node.set("hostile", bool(spec.get("hostile", false)))
			node.set("damage", int(spec.get("damage", 0)))
			node.set("respawn_seconds", float(spec.get("respawn", 90.0)))
			node.set("carcass_item", str(spec.get("carcass", "")))
			node.set("carcass_verb", "skin")
			node.set("gather_seconds", float(spec.get("gather_seconds", 2.5)))
		_:
			push_warning("Unknown spawn type in zones.json: %s" % spec.get("type", ""))
	return node


# --- Helpers ---

## The rectangle of tiles around a zone.
func zone_box(zone: Dictionary) -> Rect2i:
	return _zone_boxes.get(zone.get("id", ""), _rect(zone.get("rect", [0, 0, 0, 0])))


static func _rect(r: Array) -> Rect2i:
	return Rect2i(int(r[0]), int(r[1]), int(r[2]), int(r[3]))


static func _cells(r: Rect2i) -> Array[Vector2i]:
	var list: Array[Vector2i] = []
	for y in range(r.position.y, r.end.y):
		for x in range(r.position.x, r.end.x):
			list.append(Vector2i(x, y))
	return list


static func _cell_of(where: Vector2) -> Vector2i:
	return Vector2i(floori(where.x / TILE), floori(where.y / TILE))
