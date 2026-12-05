extends Node
## The town: crafting guilds, the shared stockpile, and round-table votes
## on town upgrades.
##
## How it works:
## - Every player joins one crafting guild, once, the first time they play.
## - Players donate raw materials to the town stockpile. Each item donated
##   adds one point of contribution for that player.
## - The top contributor in each guild is its leader. The leader can appoint
##   one assistant from the guild at the guild hall.
## - A leader proposes an upgrade at the round table. Every leader and
##   assistant has a seat and a vote; other members advise with their own vote.
## - The upgrade passes when more than half of the seats vote yes, or, when
##   the vote time runs out, if more seats said yes than no.
## - A passed upgrade takes its cost from the stockpile and appears in town.
##
## The server decides everything. Every window keeps a copy of `state`
## to draw the panels, and is told whenever it changes.

signal changed

## How long a vote stays open, in seconds.
const VOTE_SECONDS := 300.0
## The looks a character can have (art/characters/<body>/).
const BODY_TYPES := ["male", "female"]

## {"stockpile": {item: count}, "players": {name: {"guild", "contribution"}},
##  "assistants": {guild: name}, "built": [upgrade ids],
##  "proposal": {} or {"upgrade", "by", "votes": {seat holder: bool}, "advice": {name: bool}, "ends_at"},
##  "online": [names]}
var state := {}

var _rendered := {}  # upgrade id -> true, for buildings already placed in this window


func _ready() -> void:
	reset()
	changed.connect(_place_buildings)


func reset() -> void:
	state = {"stockpile": {}, "players": {}, "assistants": {}, "built": [], "proposal": {}, "online": [],
			"market": [], "market_next": 1}


# --- Reading the town (works in every window) ---

func guild_of(player_name: String) -> String:
	return str(state.players.get(player_name, {}).get("guild", ""))


## "male" or "female": the look chosen with the guild (older saves: male).
func body_of(player_name: String) -> String:
	var body := str(state.players.get(player_name, {}).get("body", "male"))
	return body if body in BODY_TYPES else "male"


func contribution_of(player_name: String) -> int:
	return int(state.players.get(player_name, {}).get("contribution", 0))


## Guild members, top contributor first.
func members(guild_id: String) -> Array:
	var list: Array = state.players.keys().filter(
			func(n: String) -> bool: return guild_of(n) == guild_id)
	list.sort_custom(func(a: String, b: String) -> bool:
		if contribution_of(a) != contribution_of(b):
			return contribution_of(a) > contribution_of(b)
		return a < b)
	return list


func leader(guild_id: String) -> String:
	var list := members(guild_id)
	return list[0] if not list.is_empty() else ""


func is_leader(player_name: String) -> bool:
	var guild := guild_of(player_name)
	return guild != "" and leader(guild) == player_name


## The guild's assistant, if the leader appointed one who is still a member
## (and has not become the leader since).
func assistant(guild_id: String) -> String:
	var who := str(state.assistants.get(guild_id, ""))
	if who == "" or guild_of(who) != guild_id or who == leader(guild_id):
		return ""
	return who


## Leaders and assistants sit at the round table and vote.
func has_seat(player_name: String) -> bool:
	var guild := guild_of(player_name)
	return guild != "" and (leader(guild) == player_name or assistant(guild) == player_name)


## Everyone with a vote right now, guild by guild.
func seats() -> Array:
	var list: Array = []
	for guild_id: String in active_guilds():
		list.append(leader(guild_id))
		if assistant(guild_id) != "":
			list.append(assistant(guild_id))
	return list


## The recipes this player can see in their crafting menu: their guild's
## recipes and the cooking recipes (anyone can cook). A recipe with
## the ranks above Journeyman must be bought from a trainer first (see
## autoload/economy.gd); "starter": true/false in data/recipes.json overrides. Level and station needs are checked by
## Progression.recipe_blocker, so higher recipes show as goals.
func known_recipes(player_name: String) -> Array:
	var guild := guild_of(player_name)
	var learned: Array = state.players.get(player_name, {}).get("learned", [])
	return GameData.recipes.filter(func(r: Dictionary) -> bool:
		var mine: bool = (guild != "" and r.get("guild") == guild) or str(r.get("skill", "")) == "cooking"
		return mine and (Economy.is_starter(r) or r.id in learned))


func knows_recipe(player_name: String, recipe_id: String) -> bool:
	return known_recipes(player_name).any(func(r: Dictionary) -> bool: return r.id == recipe_id)


## Guilds with at least one member. Only these vote.
func active_guilds() -> Array:
	var ids: Array = []
	for guild: Dictionary in GameData.guilds:
		if not members(guild.id).is_empty():
			ids.append(guild.id)
	return ids


func is_online(player_name: String) -> bool:
	return player_name in state.online


func is_built(upgrade_id: String) -> bool:
	return upgrade_id in state.built


func stock_of(item_id: String) -> int:
	return int(state.stockpile.get(item_id, 0))


func can_afford(cost: Dictionary) -> bool:
	for id: String in cost:
		if stock_of(id) < int(cost[id]):
			return false
	return true


## Seconds left on the open vote.
func vote_seconds_left() -> int:
	if state.proposal.is_empty():
		return 0
	return maxi(0, ceili(float(state.proposal.ends_at) - Time.get_unix_time_from_system()))


# --- Server: joining and leaving ---

func player_joined(player_name: String) -> void:
	if not player_name in state.online:
		state.online.append(player_name)
	# Saves from before coins existed: hand out the starting purse once.
	var rec: Dictionary = state.players.get(player_name, {})
	if not rec.is_empty() and not rec.has("coins"):
		rec["coins"] = Economy.start_coins()
	publish()


func player_left(player_name: String) -> void:
	state.online.erase(player_name)
	publish()


func to_save_data() -> Dictionary:
	var data := state.duplicate(true)
	data.erase("online")
	return data


func load_save_data(data: Dictionary) -> void:
	reset()
	for key: String in ["stockpile", "players", "assistants", "built", "proposal", "season", "market", "market_next"]:
		if data.has(key):
			state[key] = data[key]
	publish()


func _process(_delta: float) -> void:
	if Server.running and not state.proposal.is_empty() and vote_seconds_left() <= 0:
		_resolve_vote(true)
		publish()


# --- Requests from players (each runs on the server) ---

@rpc("any_peer", "call_local", "reliable")
func request_join_guild(guild_id: String, body := "male") -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	if player_name == "" or guild_of(player_name) != "" or GameData.get_guild(guild_id).is_empty():
		return
	state.players[player_name] = {"guild": guild_id, "contribution": 0,
			"body": body if body in BODY_TYPES else "male", "coins": Economy.start_coins()}
	publish()
	Server.toast(peer, "Welcome to the %s!" % GameData.get_guild(guild_id).name)


@rpc("any_peer", "call_local", "reliable")
func request_donate(path: String, item_id: String, count: int) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var bag := Server.bag_of(peer)
	if bag == null or not _at(peer, path, "stockpile") or not GameData.is_donatable(item_id):
		return
	if guild_of(player_name) == "":
		Server.toast(peer, "Join a guild first")
		return
	count = mini(count, bag.count_of(item_id))
	if count <= 0 or not bag.remove_item(item_id, count):
		return
	state.stockpile[item_id] = stock_of(item_id) + count
	state.players[player_name].contribution = contribution_of(player_name) + count
	Server.send_bag(peer)
	publish()
	Server.toast(peer, "Donated %d %s" % [count, GameData.item_name(item_id)])


@rpc("any_peer", "call_local", "reliable")
func request_propose(path: String, upgrade_id: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var upgrade := GameData.get_upgrade(upgrade_id)
	if upgrade.is_empty() or not _at(peer, path, "round_table"):
		return
	var reason := ""
	if not is_leader(player_name):
		reason = "Only a guild leader can propose"
	elif not state.proposal.is_empty():
		reason = "A vote is already open"
	elif is_built(upgrade_id):
		reason = "Already built"
	elif not can_afford(upgrade.cost):
		reason = "The stockpile can't pay for that yet"
	if reason != "":
		Server.toast(peer, reason)
		return
	state.proposal = {
		"upgrade": upgrade_id,
		"by": player_name,
		"votes": {player_name: true},
		"advice": {player_name: true},
		"ends_at": Time.get_unix_time_from_system() + VOTE_SECONDS,
	}
	Server.toast_all("%s proposes building the %s. Leaders and assistants vote at the round table." % [player_name, upgrade.name])
	_resolve_vote(false)
	publish()


@rpc("any_peer", "call_local", "reliable")
func request_vote(path: String, yes: bool) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	if state.proposal.is_empty() or not _at(peer, path, "round_table"):
		return
	var guild := guild_of(player_name)
	if guild == "":
		Server.toast(peer, "Join a guild first")
		return
	state.proposal.advice[player_name] = yes
	if has_seat(player_name):
		state.proposal.votes[player_name] = yes
		Server.toast(peer, "You voted %s" % ("yes" if yes else "no"))
	else:
		Server.toast(peer, "You advised %s to vote %s" % [leader(guild), "yes" if yes else "no"])
	_resolve_vote(false)
	publish()


@rpc("any_peer", "call_local", "reliable")
func request_appoint(path: String, member: String) -> void:
	if not multiplayer.is_server():
		return
	var peer := Server.sender()
	var player_name := Server.name_of(peer)
	var guild := guild_of(player_name)
	if guild == "" or not _at(peer, path, "guild_hall"):
		return
	if not is_leader(player_name):
		Server.toast(peer, "Only the guild leader appoints an assistant")
		return
	if guild_of(member) != guild or member == player_name:
		return
	state.assistants[guild] = member
	_resolve_vote(false)
	publish()
	Server.toast_all("%s appointed %s as assistant of the %s" % [player_name, member, GameData.get_guild(guild).name])


# --- Server helpers ---

## Sends the town to every window, including this one.
func publish() -> void:
	changed.emit()
	if multiplayer.multiplayer_peer == null or not multiplayer.is_server():
		return
	for peer: int in multiplayer.get_peers():
		_receive_state.rpc_id(peer, state)


@rpc("authority", "call_remote", "reliable")
func _receive_state(new_state: Dictionary) -> void:
	state = new_state
	changed.emit()


func _at(peer_id: int, path: String, kind: String) -> bool:
	var target := Server.reachable(peer_id, path)
	return target != null and target.get("kind") == kind


func _resolve_vote(time_up: bool) -> void:
	var proposal: Dictionary = state.proposal
	if proposal.is_empty():
		return
	var voters := seats()
	var yes := 0
	var no := 0
	for voter: String in proposal.votes:
		if voter in voters:
			if proposal.votes[voter]:
				yes += 1
			else:
				no += 1
	var majority := voters.size() / 2 + 1
	var passed := yes >= majority
	var failed := no > voters.size() - majority
	if time_up and not passed and not failed:
		passed = yes > no
		failed = not passed
	if not passed and not failed:
		return
	var upgrade := GameData.get_upgrade(str(proposal.upgrade))
	state.proposal = {}
	if failed:
		Server.toast_all("The vote to build the %s failed" % upgrade.name)
	elif not can_afford(upgrade.cost):
		Server.toast_all("The %s passed, but the stockpile is short. Donate and vote again." % upgrade.name)
	else:
		for id: String in upgrade.cost:
			state.stockpile[id] = stock_of(id) - int(upgrade.cost[id])
			if state.stockpile[id] <= 0:
				state.stockpile.erase(id)
		state.built.append(upgrade.id)
		Server.toast_all("The town built the %s!" % upgrade.name)


# --- Buildings on the map (every window) ---

func _place_buildings() -> void:
	var entities: Node = Server.world.get_node_or_null("Entities") if Server.world else null
	if entities == null:
		return
	# Buildings destroyed in an invasion come down.
	for upgrade_id: String in _rendered.keys():
		if not upgrade_id in state.built:
			_rendered.erase(upgrade_id)
			for node: Node in entities.get_children():
				if node.name.begins_with("Upgrade_%s_" % upgrade_id):
					node.queue_free()
	for upgrade_id: String in state.built:
		if _rendered.has(upgrade_id):
			continue
		_rendered[upgrade_id] = true
		var upgrade := GameData.get_upgrade(upgrade_id)
		var texture: Texture2D = load(str(upgrade.art))
		for cell: Vector2i in upgrade_tiles(upgrade):
			var holder := Node2D.new()
			holder.name = "Upgrade_%s_%d_%d" % [upgrade_id, cell.x, cell.y]
			holder.position = Vector2(cell * 16) + Vector2(8, 8)
			var sprite := Sprite2D.new()
			sprite.texture = texture
			var height := float(texture.get_height())
			# Walls draw one tile-wide slice of their picture per tile.
			var region: Array = upgrade.get("art_region", [])
			if region.size() == 4:
				sprite.region_enabled = true
				sprite.region_rect = Rect2(region[0], region[1], region[2], region[3])
				height = float(region[3])
			# Keep the bottom of tall buildings on their tile.
			sprite.position = Vector2(0, 8 - height / 2.0)
			holder.add_child(sprite)
			entities.add_child(holder)


## The map tiles an upgrade's art is drawn on.
func upgrade_tiles(upgrade: Dictionary) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for pair: Array in upgrade.get("tiles", []):
		cells.append(Vector2i(int(pair[0]), int(pair[1])))
	var ring: Array = upgrade.get("ring", [])
	if ring.size() == 4:
		var gaps: Array[Vector2i] = []
		for pair: Array in upgrade.get("gaps", []):
			gaps.append(Vector2i(int(pair[0]), int(pair[1])))
		for x in range(int(ring[0]), int(ring[2]) + 1):
			for y in range(int(ring[1]), int(ring[3]) + 1):
				var edge := x == int(ring[0]) or x == int(ring[2]) or y == int(ring[1]) or y == int(ring[3])
				var cell := Vector2i(x, y)
				if edge and not cell in gaps:
					cells.append(cell)
	return cells


## Forget placed buildings, for when a window leaves a world.
func clear_buildings() -> void:
	_rendered.clear()
