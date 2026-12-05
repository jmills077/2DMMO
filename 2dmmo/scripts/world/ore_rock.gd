extends StaticBody2D
## Something you gather by holding E, which then comes back after a while:
## ore rocks, sheep (wool grows back), deer (a new one arrives) and herbs.
## Set item_id, the verb, the textures and timings in the Inspector.
## Turn on hide_when_depleted to make it disappear while depleted (deer).
## The server decides when it is mined and when it respawns; other windows
## just show what the server tells them.

## Emitted on the server whenever this rock changes, so every window updates.
signal state_changed

@export var display_name := "Iron Rock"
@export var item_id := "iron_ore"
## Shown in the prompt: "Press E: <verb> <display_name>".
@export var verb := "mine"
@export var yield_min := 1
@export var yield_max := 2
@export var gather_seconds := 1.5
@export var respawn_seconds := 45.0
@export var full_texture: Texture2D
@export var depleted_texture: Texture2D
@export var hide_when_depleted := false
## Optional: an animated creature instead of a picture (sheep). A folder in
## art/creatures/; the depleted one is shown after gathering (sheared sheep).
@export var sprite_set := ""
## Optional: {item: weight}. Each gather gives one of these items (fishing)
## instead of item_id.
@export var drops: Dictionary = {}
@export var depleted_sprite_set := ""

var depleted := false
var _respawn_left := 0.0
var _animated: AnimatedSprite2D

@onready var sprite: Sprite2D = $Sprite2D


func _ready() -> void:
	add_to_group("persist")
	if sprite_set != "":
		_animated = AnimatedSprite2D.new()
		_animated.position = SpriteSets.foot_offset(sprite_set)
		_animated.flip_h = randf() < 0.5
		add_child(_animated)
		sprite.visible = false
	_refresh()


func _process(delta: float) -> void:
	if not depleted:
		return
	_respawn_left = maxf(_respawn_left - delta, 0.0)
	if _respawn_left <= 0.0 and multiplayer.is_server():
		depleted = false
		_refresh()
		state_changed.emit()


func get_interaction() -> String:
	return "" if depleted else "gather"


func get_prompt() -> String:
	return "" if depleted else "Press E: %s %s" % [verb, display_name]


func gather_duration() -> float:
	return gather_seconds


## Which gathering tools help here (data/items.json "tool": {"gather": ...}).
func gather_skill() -> String:
	match verb:
		"mine":
			return "mining"
		"fish at":
			return "fishing"
		"pick", "collect":
			return "herbalism"
	return ""


## How the player looks while gathering: swinging a pickaxe or kneeling.
func gather_anim() -> String:
	return "mine" if verb == "mine" else "kneel_work"


## Server only: mines the rock and returns what the player gets.
func harvest() -> Dictionary:
	depleted = true
	_respawn_left = respawn_seconds
	_refresh()
	state_changed.emit()
	return {_pick_drop(): randi_range(yield_min, yield_max)}


func _pick_drop() -> String:
	if drops.is_empty():
		return item_id
	var total := 0.0
	for id: String in drops:
		total += float(drops[id])
	var roll := randf() * total
	for id: String in drops:
		roll -= float(drops[id])
		if roll <= 0.0:
			return id
	return str(drops.keys()[0])


func get_save_state() -> Dictionary:
	return {"depleted": depleted, "respawn_left": _respawn_left}


func apply_save_state(state: Dictionary) -> void:
	depleted = bool(state.get("depleted", false))
	_respawn_left = float(state.get("respawn_left", 0.0))
	_refresh()


func _refresh() -> void:
	if sprite == null:
		return
	sprite.texture = depleted_texture if depleted else full_texture
	if sprite.texture:
		# Keep the base of the picture on the tile.
		sprite.position = Vector2(0, 8 - sprite.texture.get_height() / 2.0)
	if _animated:
		var set_name := depleted_sprite_set if depleted and depleted_sprite_set != "" else sprite_set
		_animated.sprite_frames = SpriteSets.frames(set_name)
		_animated.play(&"graze" if randf() < 0.5 else &"idle")
		_animated.visible = not (depleted and hide_when_depleted)
	if hide_when_depleted:
		sprite.visible = not depleted
		$CollisionShape2D.set_deferred("disabled", depleted)
