extends Node
## Crafting progression: guild levels and XP, the cooking side skill,
## talents and perks, quality tiers, tools, and seasonal diminishing XP.
## Numbers live in data/progression.json and data/talents.json.
##
## A player's progress is kept in the town state (Town.state.players[name]):
##   "level", "xp"            guild level and XP into that level
##   "cook_level", "cook_xp"  the cooking side skill
##   "talents": [ids]         talents bought with points
##   "first": [recipe ids]    recipes ever made (first-craft bonus)
##   "season_crafts": {recipe id: crafts this season}
## The season itself is Town.state.season = {"number", "started"}.
## The server changes progress; every window reads it to draw the menus.

const PROGRESSION_PATH := "res://data/progression.json"
const TALENTS_PATH := "res://data/talents.json"

var config := {}
var talents := {}


func _enter_tree() -> void:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PROGRESSION_PATH))
	config = parsed if parsed is Dictionary else {}
	parsed = JSON.parse_string(FileAccess.get_file_as_string(TALENTS_PATH))
	talents = parsed.get("guilds", {}) if parsed is Dictionary else {}


func _process(_delta: float) -> void:
	if multiplayer.has_multiplayer_peer() and multiplayer.is_server() and Server.running:
		_check_season()


# --- Reading progress (every window) ---

func record(player_name: String) -> Dictionary:
	return Town.state.players.get(player_name, {})


func level_of(player_name: String) -> int:
	return maxi(1, int(record(player_name).get("level", 1)))


func xp_of(player_name: String) -> int:
	return int(record(player_name).get("xp", 0))


func cook_level_of(player_name: String) -> int:
	return maxi(1, int(record(player_name).get("cook_level", 1)))


func cook_xp_of(player_name: String) -> int:
	return int(record(player_name).get("cook_xp", 0))


func max_level() -> int:
	return int(config.get("levels", {}).get("max", 30))


## XP needed to go from this level to the next.
func xp_to_next(level: int) -> int:
	var levels: Dictionary = config.get("levels", {})
	return int(levels.get("base", 60)) + int(levels.get("per_level", 40)) * (level - 1)


func talent_points(player_name: String) -> int:
	var per := int(config.get("levels", {}).get("talent_points_per_level", 1))
	return (level_of(player_name) - 1) * per - learned_talents(player_name).size()


func learned_talents(player_name: String) -> Array:
	return record(player_name).get("talents", [])


## {path name: [talents]} for a guild.
func talent_paths(guild_id: String) -> Dictionary:
	return talents.get(guild_id, {}).get("paths", {})


func find_talent(guild_id: String, talent_id: String) -> Dictionary:
	var paths := talent_paths(guild_id)
	for path: String in paths:
		var list: Array = paths[path]
		for i in list.size():
			if str(list[i].id) == talent_id:
				return {"talent": list[i], "path": path, "index": i, "before": str(list[i - 1].id) if i > 0 else ""}
	return {}


func can_learn_talent(player_name: String, talent_id: String) -> String:
	var guild := Town.guild_of(player_name)
	var found := find_talent(guild, talent_id)
	if found.is_empty():
		return "Unknown talent"
	if talent_id in learned_talents(player_name):
		return "Already learned"
	if talent_points(player_name) <= 0:
		return "No talent points (one per guild level)"
	if found.before != "" and not found.before in learned_talents(player_name):
		return "Learn the talent above it first"
	return ""


## The guild perks this player has reached (level milestones).
func perks_of(player_name: String) -> Array:
	var list: Array = []
	for perk: Dictionary in talents.get(Town.guild_of(player_name), {}).get("perks", []):
		if level_of(player_name) >= int(perk.get("level", 1)):
			list.append(perk)
	return list


## Sum of one personal effect from perks (max_health, heal_bonus, gather_zone,
## arrow_save, regen).
func perk_value(player_name: String, effect: String) -> float:
	var total := 0.0
	for perk: Dictionary in perks_of(player_name):
		total += float(perk.get("effect", {}).get(effect, 0.0))
	return total


## Sum of one talent effect ("quality", "extra_output", "xp", "save_materials")
## that applies to a recipe category ("" = effects with no category).
func talent_value(player_name: String, effect: String, category := "") -> float:
	var total := 0.0
	var guild := Town.guild_of(player_name)
	for talent_id: String in learned_talents(player_name):
		var found := find_talent(guild, talent_id)
		if found.is_empty():
			continue
		var e: Dictionary = found.talent.get("effect", {})
		if not e.has(effect):
			continue
		if e.has("category") and str(e.category) != category:
			continue
		total += float(e[effect])
	return total


## Can this player make this recipe right now? "" if yes, otherwise why not.
## (Materials are checked separately.)
func recipe_blocker(player_name: String, recipe: Dictionary) -> String:
	if bool(recipe.get("in_bag", false)):
		return ""
	var needed := int(recipe.get("level", 1))
	if str(recipe.get("skill", "")) == "cooking":
		if cook_level_of(player_name) < needed:
			return "Needs Cooking level %d" % needed
	else:
		if Town.guild_of(player_name) != str(recipe.get("guild", "")):
			return "Only %s can make this" % GameData.get_guild(str(recipe.get("guild", ""))).get("name", "its guild")
		if level_of(player_name) < needed:
			return "Needs guild level %d" % needed
	var station := str(recipe.get("station", ""))
	if station != "" and not Town.is_built(station):
		return "Needs the town %s (vote to build it at the round table)" % GameData.get_upgrade(station).get("name", station)
	return ""


## The XP a craft of this recipe would give this player now.
func craft_xp(player_name: String, recipe: Dictionary) -> int:
	var cx: Dictionary = config.get("craft_xp", {})
	var base := float(recipe.get("xp", cx.get("by_tier", {}).get(str(int(recipe.get("tier", 1))), 10)))
	var mult := _season_multiplier(int(record(player_name).get("season_crafts", {}).get(str(recipe.id), 0)))
	var my_level := cook_level_of(player_name) if _is_cooking(recipe) else level_of(player_name)
	if my_level - int(recipe.get("level", 1)) >= int(cx.get("far_below_levels", 8)):
		mult *= float(cx.get("far_below_multiplier", 0.5))
	mult *= 1.0 + talent_value(player_name, "xp")
	var xp := base * mult
	if not str(recipe.id) in record(player_name).get("first", []):
		xp += base * float(cx.get("first_craft_bonus", 3.0))
	return maxi(1, roundi(xp))


func _season_multiplier(crafts_so_far: int) -> float:
	var season: Dictionary = config.get("season", {})
	var block := maxi(1, int(season.get("full_crafts", 10)))
	var steps: Array = season.get("steps", [1.0, 0.5, 0.25])
	var index := crafts_so_far / block
	var value := float(steps[index]) if index < steps.size() else 0.0
	return maxf(value, float(season.get("floor", 0.1)))


func _is_cooking(recipe: Dictionary) -> bool:
	return str(recipe.get("skill", "")) == "cooking"


# --- Quality ---

func quality_tiers() -> Array:
	return config.get("quality", {}).get("tiers", [])


func quality_info(quality_id: String) -> Dictionary:
	if quality_id == "high":  # items made before quality tiers
		quality_id = "fine"
	for tier: Dictionary in quality_tiers():
		if str(tier.id) == quality_id:
			return tier
	return {}


## Does this recipe use the timing game and quality tiers?
func uses_minigame(recipe: Dictionary) -> bool:
	return str(recipe.get("category", "")) in config.get("quality", {}).get("minigame_categories", [])


func minigame() -> Dictionary:
	return config.get("minigame", {})


## Server: picks a quality tier from the timing game and bonuses.
func roll_quality(player_name: String, recipe: Dictionary, hits: int, bag: RefCounted, buff_bonus: float) -> Dictionary:
	var q: Dictionary = config.get("quality", {})
	var steps := maxi(1, int(minigame().get("steps", 3)))
	var skill := clampf(float(hits) / steps, 0.0, 1.0)
	var score := randf() * float(q.get("random_roll", 0.45)) + skill * float(q.get("skill_weight", 0.6))
	score += talent_value(player_name, "quality", str(recipe.get("category", "")))
	score += craft_tool_bonus(bag, str(recipe.get("guild", ""))) + buff_bonus
	var chosen: Dictionary = quality_tiers()[0] if not quality_tiers().is_empty() else {}
	for tier: Dictionary in quality_tiers():
		if score >= float(tier.min):
			chosen = tier
	return chosen


# --- Tools carried in the bag ---

## Best crafting-quality bonus from tools in the bag for this guild.
func craft_tool_bonus(bag: RefCounted, guild_id: String) -> float:
	var best := 0.0
	for slot: Dictionary in bag.slots:
		var tool: Dictionary = GameData.get_item(slot.id).get("tool", {})
		if str(tool.get("craft_guild", "")) == guild_id:
			best = maxf(best, float(tool.get("quality_bonus", 0.0)) * _quality_multiplier(slot))
	return best


## Gathering tools in the bag for a skill (mining, forestry, herbalism,
## skinning, fishing): {"zone_bonus", "extra_yield_chance", "consume": [ids]}.
## The best of each kind counts; consumables (bait, charges) are used up.
func gather_tools(bag: RefCounted, skill: String) -> Dictionary:
	var zone := 0.0
	var extra := 0.0
	var consume: Array = []
	for slot: Dictionary in bag.slots:
		var tool: Dictionary = GameData.get_item(slot.id).get("tool", {})
		if tool.is_empty():
			continue
		var skills: Array = [str(tool.get("gather", ""))] + tool.get("also", [])
		if not skill in skills:
			continue
		var q := _quality_multiplier(slot)
		zone = maxf(zone, float(tool.get("zone_bonus", 0.0)) * q)
		var chance := float(tool.get("extra_yield_chance", 0.0)) * q
		if bool(tool.get("consumed", false)):
			if not slot.id in consume:
				consume.append(slot.id)
		extra = 1.0 - (1.0 - extra) * (1.0 - chance)
	return {"zone_bonus": zone, "extra_yield_chance": extra, "consume": consume}


## Chance not to use an arrow: quiver in the bag plus perks.
func arrow_save_chance(player_name: String, bag: RefCounted) -> float:
	var chance := perk_value(player_name, "arrow_save")
	for slot: Dictionary in bag.slots:
		chance = maxf(chance, chance + float(GameData.get_item(slot.id).get("tool", {}).get("arrow_save", 0.0)) * _quality_multiplier(slot))
	return clampf(chance, 0.0, 0.9)


func _quality_multiplier(slot: Dictionary) -> float:
	var info := quality_info(str(slot.get("data", {}).get("quality", "common")))
	return float(info.get("multiplier", 1.0))


# --- Server: changing progress ---

## After a successful craft: XP (guild or cooking), first-craft and season counts.
## Returns a message to show, or "".
func award_craft(player_name: String, recipe: Dictionary) -> String:
	var rec: Dictionary = Town.state.players.get(player_name, {})
	if rec.is_empty() or bool(recipe.get("in_bag", false)):
		return ""
	var xp := craft_xp(player_name, recipe)
	var first: Array = rec.get("first", [])
	var was_first := not str(recipe.id) in first
	if was_first:
		first.append(str(recipe.id))
	rec.first = first
	var counts: Dictionary = rec.get("season_crafts", {})
	counts[str(recipe.id)] = int(counts.get(str(recipe.id), 0)) + 1
	rec.season_crafts = counts
	var cooking := _is_cooking(recipe)
	var level_key := "cook_level" if cooking else "level"
	var xp_key := "cook_xp" if cooking else "xp"
	var level := maxi(1, int(rec.get(level_key, 1)))
	var have := int(rec.get(xp_key, 0)) + xp
	var leveled := false
	while level < max_level() and have >= xp_to_next(level):
		have -= xp_to_next(level)
		level += 1
		leveled = true
	rec[level_key] = level
	rec[xp_key] = have
	Town.state.players[player_name] = rec
	var message := "+%d %s XP%s" % [xp, "Cooking" if cooking else "guild", " (first craft bonus!)" if was_first else ""]
	if leveled:
		message += ". %s level %d!" % ["Cooking" if cooking else "Guild", level]
		if not cooking:
			message += " +1 talent point (K)"
			for perk: Dictionary in perks_of(player_name):
				if int(perk.get("level", 0)) == level:
					message += ". New perk: %s" % perk.name
	return message


## Server: a new season clears every player's per-recipe counts.
func _check_season() -> void:
	var season: Dictionary = Town.state.get("season", {})
	var now := Time.get_unix_time_from_system()
	var length := float(config.get("season", {}).get("days", 7)) * 86400.0
	if season.is_empty():
		Town.state.season = {"number": 1, "started": now}
		Town.publish()
		return
	if now - float(season.get("started", now)) < length:
		return
	Town.state.season = {"number": int(season.get("number", 1)) + 1, "started": now}
	for player_name: String in Town.state.players:
		Town.state.players[player_name].erase("season_crafts")
	Town.publish()
	Server.toast_all("A new season begins: crafting XP is fresh for every recipe")


@rpc("any_peer", "call_local", "reliable")
func request_learn_talent(talent_id: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var why := can_learn_talent(player_name, talent_id)
	if why != "":
		Server.toast(peer, why)
		return
	var rec: Dictionary = Town.state.players[player_name]
	var list: Array = rec.get("talents", [])
	list.append(talent_id)
	rec.talents = list
	Town.publish()
	Server.toast(peer, "Learned %s" % find_talent(Town.guild_of(player_name), talent_id).talent.name)
