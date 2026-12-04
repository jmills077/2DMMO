extends Node
## The world's zones (Home Vale, Whispering Woods, Stonecrag Highlands...),
## built from data/zones.json when the world loads.
##
## Home Vale's ground, trees and rocks come from scenes/main.tscn (made by
## tools/build_scenes.gd). Everything else in data/zones.json is added on
## top when the world opens: zone ground is painted onto the Ground layer and
## resource nodes and creatures are placed in Entities.
## Every window builds the same thing (placement uses each zone's seed), so
## the server and players agree on every node's name and position.

const ZONES_PATH := "res://data/zones.json"
const TILE := 16
## Terrain atlas cells in art/terrain.png (and art/terrain_tileset.tres).
const TILES := {
	"grass": Vector2i(0, 0), "flowers": Vector2i(1, 0), "path": Vector2i(2, 0),
	"water": Vector2i(3, 0), "floor": Vector2i(4, 0), "forest": Vector2i(5, 0),
	"forest_moss": Vector2i(6, 0), "stone": Vector2i(7, 0), "snow": Vector2i(8, 0),
	"cliff": Vector2i(9, 0),
}
## Nothing can be placed on these.
const BLOCKED := ["water", "cliff", "path", "floor"]
const MIN_SPACING := 2

var zones: Array = []
## The whole map in tiles (all zones together). Cameras stop at its edge.
var world_rect := Rect2i(0, 0, 48, 30)

var _occupied := {}  # Vector2i -> true
var _decor_count := 0


func _enter_tree() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(ZONES_PATH))
	if parsed is Dictionary:
		zones = parsed.get("zones", [])
	for zone: Dictionary in zones:
		world_rect = world_rect.merge(_rect(zone.rect))


## Paints every zone and places its nodes. Called by main.gd in every window.
func build(world: Node) -> void:
	var ground := world.get_node("Ground") as TileMapLayer
	var entities := world.get_node("Entities")
	_occupied.clear()
	for child: Node in entities.get_children():
		if child is Node2D:
			_occupied[_cell_of((child as Node2D).position)] = true
	for zone: Dictionary in zones:
		_paint(zone, ground)
	# Corners of the map that no zone covers yet are cliffs.
	for cell in _cells(world_rect):
		if ground.get_cell_source_id(cell) == -1:
			_paint_cell(ground, cell, "cliff")
	for zone: Dictionary in zones:
		_spawn(zone, ground, entities)


## The zone a point is in ({} outside every zone).
func zone_at(where: Vector2) -> Dictionary:
	var cell := _cell_of(where)
	for zone: Dictionary in zones:
		if _rect(zone.rect).has_point(cell):
			return zone
	return {}


## The world's edges in pixels, for cameras.
func world_pixels() -> Rect2:
	return Rect2(world_rect.position * TILE, world_rect.size * TILE)


# --- Ground ---

func _paint(zone: Dictionary, ground: TileMapLayer) -> void:
	var area := _rect(zone.rect)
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
		var cells := _free_cells(_rect(spec.get("area", zone.rect)), ground, fishing)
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
			if tile != "water":
				continue
			var shore := false
			for d: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var next := _tile_name(ground, cell + d)
				if next != "" and next not in ["water", "cliff"]:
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
