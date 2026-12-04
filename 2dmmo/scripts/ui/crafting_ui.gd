extends Control
## Two crafting screens on top of the HUD:
## - The crafting timing game: a few bars in a row (Heat, Hammer, Quench...).
##   Tap E, Space or click while the bar is in the green zone. More hits make
##   a better quality item. Then the server crafts it.
## - The talents window (K): spend guild-level points on talents, and see the
##   perks your guild gives at each level.

signal open_changed

const UI := preload("res://scripts/ui/ui_kit.gd")
const BAR_WIDTH := 160.0

var _game: PanelContainer
var _game_title: Label
var _game_step: Label
var _bar_back: ColorRect
var _bar_zone: ColorRect
var _bar_marker: ColorRect
var _game_result: Label
var _recipe := {}
var _step := 0
var _hits := 0
var _elapsed := 0.0
var _zone_start := 0.0
var _pause := 0.0
var _names: Array = []

var _talents: PanelContainer
var _talent_body: VBoxContainer


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	_build_game()
	_build_talents()
	Town.changed.connect(_refresh_talents)


func is_open() -> bool:
	return _game.visible or _talents.visible


func close() -> void:
	_game.visible = false
	_talents.visible = false
	open_changed.emit()


# --- Timing game ---

## Starts the timing game for a recipe; the craft is sent when it ends.
func start_game(recipe: Dictionary) -> void:
	_recipe = recipe
	_step = 0
	_hits = 0
	var guild := str(recipe.get("guild", ""))
	_names = Progression.minigame().get("step_names", {}).get(guild, ["Step 1", "Step 2", "Step 3"])
	_game_title.text = "Crafting %s" % GameData.item_name(str(recipe.output.item))
	_game_result.text = "Tap E, Space or click in the green zone"
	_game.visible = true
	_next_step()
	open_changed.emit()


func _next_step() -> void:
	var steps := int(Progression.minigame().get("steps", 3))
	if _step >= steps:
		_finish()
		return
	_elapsed = 0.0
	_pause = 0.0
	_zone_start = randf_range(0.35, 0.75)
	var width := float(Progression.minigame().get("zone_width", 0.2))
	_bar_zone.position.x = round(_zone_start * BAR_WIDTH)
	_bar_zone.size.x = round(width * BAR_WIDTH)
	_bar_zone.color = Color(0.35, 0.75, 0.35)
	var step_name: String = str(_names[_step]) if _step < _names.size() else "Step %d" % (_step + 1)
	_game_step.text = "%s  (%d / %d)   Hits: %d" % [step_name, _step + 1, steps, _hits]


func _process(delta: float) -> void:
	if not _game.visible:
		return
	if _pause > 0.0:
		_pause -= delta
		if _pause <= 0.0:
			_step += 1
			_next_step()
		return
	_elapsed += delta
	var ratio := _elapsed / float(Progression.minigame().get("seconds", 1.1))
	_bar_marker.position.x = round(clampf(ratio, 0.0, 1.0) * BAR_WIDTH) - 1
	if ratio >= 1.0:
		_judge(false)


func _unhandled_input(event: InputEvent) -> void:
	if not _game.visible or _pause > 0.0:
		if _talents.visible and event.is_action_pressed("close_menu"):
			close()
			get_viewport().set_input_as_handled()
		return
	var tapped: bool = event.is_action_pressed("interact") or event.is_action_pressed("roll") \
			or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT)
	if event.is_action_pressed("close_menu"):
		_game.visible = false
		open_changed.emit()
		get_viewport().set_input_as_handled()
		return
	if not tapped:
		return
	get_viewport().set_input_as_handled()
	var ratio := _elapsed / float(Progression.minigame().get("seconds", 1.1))
	var width := float(Progression.minigame().get("zone_width", 0.2))
	_judge(ratio >= _zone_start and ratio <= _zone_start + width)


func _judge(hit: bool) -> void:
	if hit:
		_hits += 1
	_bar_zone.color = Color(0.5, 0.95, 0.5) if hit else Color(0.9, 0.3, 0.25)
	_game_result.text = "Hit!" if hit else "Missed"
	_pause = 0.35


func _finish() -> void:
	_game.visible = false
	open_changed.emit()
	Server.request_craft.rpc_id(1, str(_recipe.id), _hits)


func _build_game() -> void:
	var parts: Array = UI.panel()
	_game = parts[0]
	var column: VBoxContainer = parts[1]
	_game_title = UI.heading("")
	column.add_child(_game_title)
	_game_step = UI.label("")
	column.add_child(_game_step)
	_bar_back = ColorRect.new()
	_bar_back.color = Color(0.18, 0.16, 0.22)
	_bar_back.custom_minimum_size = Vector2(BAR_WIDTH, 10)
	_bar_zone = ColorRect.new()
	_bar_zone.size = Vector2(30, 10)
	_bar_back.add_child(_bar_zone)
	_bar_marker = ColorRect.new()
	_bar_marker.color = Color(1.0, 0.9, 0.5)
	_bar_marker.size = Vector2(2, 10)
	_bar_back.add_child(_bar_marker)
	column.add_child(_bar_back)
	_game_result = UI.label("", UI.MUTED_COLOR)
	column.add_child(_game_result)
	_game.visible = false
	add_child(_game)
	_game.position = Vector2(240, 140)


# --- Talents (K) ---

func toggle_talents() -> void:
	_talents.visible = not _talents.visible
	_refresh_talents()
	open_changed.emit()


func _build_talents() -> void:
	var parts: Array = UI.panel()
	_talents = parts[0]
	_talents.custom_minimum_size = Vector2(320, 0)
	_talents.position = Vector2(24, 24)
	_talent_body = parts[1]
	_talents.visible = false
	add_child(_talents)


func _refresh_talents() -> void:
	if not _talents.visible:
		return
	for child in _talent_body.get_children():
		child.queue_free()
	var me := Net.player_name
	var guild_id := Town.guild_of(me)
	var guild := GameData.get_guild(guild_id)
	if guild.is_empty():
		_talent_body.add_child(UI.label("Join a guild first."))
		return
	var level := Progression.level_of(me)
	_talent_body.add_child(UI.heading("%s talents" % guild.member))
	_talent_body.add_child(UI.label("Guild level %d   XP %d / %d   Points to spend: %d" % [
			level, Progression.xp_of(me), Progression.xp_to_next(level), Progression.talent_points(me)]))
	var learned := Progression.learned_talents(me)
	var paths := Progression.talent_paths(guild_id)
	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 10)
	for path: String in paths:
		var col := VBoxContainer.new()
		col.add_theme_constant_override("separation", 2)
		col.add_child(UI.label(path, UI.TITLE_COLOR))
		for talent: Dictionary in paths[path]:
			var have := str(talent.id) in learned
			var why := Progression.can_learn_talent(me, str(talent.id))
			var text := "%s\n%s" % [talent.name, _effect_text(talent.get("effect", {}))]
			if have:
				col.add_child(UI.label("✓ " + text, UI.GOOD_COLOR))
			else:
				var b := UI.button("Learn: " + text, _learn.bind(str(talent.id)), why == "")
				b.tooltip_text = why
				col.add_child(b)
		columns.add_child(col)
	_talent_body.add_child(columns)
	_talent_body.add_child(UI.divider())
	_talent_body.add_child(UI.label("Guild perks", UI.TITLE_COLOR))
	for perk: Dictionary in Progression.talents.get(guild_id, {}).get("perks", []):
		var got := level >= int(perk.get("level", 1))
		_talent_body.add_child(UI.label("%s Level %d: %s (%s)" % ["✓" if got else "·", int(perk.level), perk.name,
				_effect_text(perk.get("effect", {}))], UI.GOOD_COLOR if got else UI.MUTED_COLOR))
	_talent_body.add_child(UI.label("Cooking level %d   XP %d / %d" % [Progression.cook_level_of(me),
			Progression.cook_xp_of(me), Progression.xp_to_next(Progression.cook_level_of(me))], UI.MUTED_COLOR))
	_talent_body.add_child(UI.label("K or Esc to close", UI.MUTED_COLOR))


func _learn(talent_id: String) -> void:
	Progression.request_learn_talent.rpc_id(1, talent_id)


static func _effect_text(effect: Dictionary) -> String:
	var parts: Array[String] = []
	var cat := str(effect.get("category", ""))
	var on := " (%s)" % cat if cat != "" else ""
	for key: String in effect:
		var v := float(effect[key])
		match key:
			"category":
				pass
			"quality":
				parts.append("+%d%% quality%s" % [roundi(v * 100), on])
			"extra_output":
				parts.append("%d%% chance of 1 extra%s" % [roundi(v * 100), on])
			"xp":
				parts.append("+%d%% guild XP" % roundi(v * 100))
			"save_materials":
				parts.append("%d%% chance to save a material" % roundi(v * 100))
			"max_health":
				parts.append("+%d max health" % roundi(v))
			"heal_bonus":
				parts.append("+%d%% healing from potions and bandages" % roundi(v * 100))
			"gather_zone":
				parts.append("wider gathering zone")
			"arrow_save":
				parts.append("%d%% chance to keep an arrow" % roundi(v * 100))
			"regen":
				parts.append("+%d health per second while healing" % roundi(v))
			_:
				parts.append("%s %s" % [key, str(effect[key])])
	return ", ".join(parts)
