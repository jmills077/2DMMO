extends Node
## Plays through the crafting loop as a host (one window) without a screen,
## and reports any failures.
## Run from the 2dmmo folder:  godot --headless --path . res://tests/smoke_test.tscn

const SAVE := "user://test_world.json"
const Bag := preload("res://scripts/bag.gd")

var failures: Array[String] = []
var main: Node
var player: Node2D


func check(condition: bool, what: String) -> void:
	if condition:
		print("  ok   ", what)
	else:
		print("  FAIL ", what)
		failures.append(what)


## Stands the player next to a world object, then asks the server to gather it.
func gather(target: Node2D) -> void:
	player.global_position = target.global_position + Vector2(0, 10)
	Server.request_gather_finish(Server.path_of(target))


func use(target: Node2D) -> void:
	player.global_position = target.global_position + Vector2(0, 10)
	Server.request_use(Server.path_of(target))


## Tests switch guilds freely; real players choose once.
func as_guild(guild_id: String) -> void:
	if guild_id == "":
		Town.state.players.erase("Smoke")
	else:
		Town.state.players["Smoke"] = {"guild": guild_id, "contribution": 0}


## Presses and releases E for one physics frame.
func tap_interact() -> void:
	Input.action_press("interact")
	await get_tree().physics_frame
	Input.action_release("interact")
	await get_tree().physics_frame


func use_spot(target: Node2D) -> void:
	player.global_position = target.global_position + Vector2(0, 12)


func craft(recipe_id: String) -> void:
	Server.request_craft(recipe_id)


func _ready() -> void:
	Net.options = {"host": true, "port": 24691, "save": SAVE, "name": "Smoke"}
	Server.save_path = SAVE
	Server.delete_save()
	Server.check_gather_time = false
	main = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(main)
	await get_tree().process_frame
	get_tree().current_scene = main
	for i in 3:
		await get_tree().process_frame
	await get_tree().physics_frame

	print("Data and hosting")
	check(GameData.items.size() >= 9, "items loaded")
	check(GameData.recipes_for_guild("woodworker").filter(func(r: Dictionary) -> bool: return int(r.get("tier", 1)) == 1 and r.id != "burn_charcoal").size() == 4, "woodworker recipes loaded")
	check(InputMap.has_action("interact") and InputMap.has_action("crafting"), "controls registered")
	check(Net.mode == "host", "hosting a game")
	player = main.get_node_or_null("Entities/1")
	check(player != null, "host player spawned")
	check(Net.player_name == "Smoke", "host player has its name")
	check(player.is_local(), "host controls its own character")

	print("Gathering")
	var iron: Node2D = main.get_node("Entities/IronRock1")
	var coal: Node2D = main.get_node("Entities/CoalRock1")
	for i in 6:
		gather(iron)
		iron.apply_save_state({"depleted": false})
	for i in 3:
		gather(coal)
		coal.apply_save_state({"depleted": false})
	check(Inventory.count_of("iron_ore") >= 6, "mined iron ore (screen copy of bag updated)")
	check(Inventory.count_of("coal") >= 3, "mined coal")
	gather(iron)
	check(iron.get_interaction() == "", "rock is depleted after mining")
	var ore := Inventory.count_of("iron_ore")
	gather(iron)
	check(Inventory.count_of("iron_ore") == ore, "a depleted rock gives nothing")
	iron.apply_save_state({"depleted": false})
	Server.request_gather_finish(Server.path_of(main.get_node("Entities/IronRock6")))
	check(Inventory.count_of("iron_ore") == ore, "a rock too far away gives nothing")

	print("Forestry")
	var tree: Node2D = main.get_node("Entities/Tree1")
	gather(tree)
	check(Inventory.count_of("log") >= 2, "felled tree gives logs")
	check(Inventory.count_of("sapling") >= 1, "felled tree gives a sapling")
	check(tree.get_interaction() == "use", "tree became a stump")
	var saplings := Inventory.count_of("sapling")
	use(tree)
	check(Inventory.count_of("sapling") == saplings - 1, "planting uses a sapling")
	check(tree.get_prompt().begins_with("Sapling"), "stump became a sapling")
	tree._process(1000.0)
	check(tree.get_interaction() == "gather", "sapling grew back into a tree")
	for i in 3:
		gather(tree)
		use(tree)
		tree._process(1000.0)

	print("Crafting")
	as_guild("blacksmith")
	player.global_position = Vector2(60, 60)
	while Crafting.can_craft(Inventory.bag, Crafting.find_recipe("smelt_iron")):
		craft("smelt_iron")
	check(Inventory.count_of("iron_ingot") >= 3, "blacksmith smelted iron ingots, away from any station")
	var cooking_count := GameData.recipes.filter(func(r: Dictionary) -> bool: return str(r.get("skill", "")) == "cooking").size()
	var starters := GameData.recipes.filter(func(r: Dictionary) -> bool:
		return (r.get("guild") == "blacksmith" or str(r.get("skill", "")) == "cooking") and Economy.is_starter(r)).size()
	check(cooking_count > 0 and Town.known_recipes("Smoke").size() == starters,
			"a blacksmith starts knowing the Journeyman blacksmith and cooking recipes")
	check(Progression.recipe_blocker("Smoke", Crafting.find_recipe("bronze_sword")) != "", "tier 2 gear is locked at guild level 1")
	craft("saw_planks")
	check(Inventory.count_of("plank") == 0, "a blacksmith can't use woodworker recipes")
	as_guild("woodworker")
	for i in 3:
		craft("saw_planks")
	craft("carve_handle")
	check(Inventory.count_of("handle") == 2, "woodworker carved handles")
	craft("wooden_shield")
	check(Inventory.count_of("wooden_shield") == 1, "woodworker crafted a wooden shield")
	as_guild("blacksmith")
	craft("iron_sword")
	check(Inventory.count_of("iron_sword") == 1, "blacksmith forged an iron sword")
	var learned_only := {"id": "secret", "guild": "blacksmith", "starter": false, "inputs": {}, "output": {"item": "coal", "count": 1}}
	GameData.recipes.append(learned_only)
	check(not Town.knows_recipe("Smoke", "secret"), "a non-starter recipe must be learned first")
	Town.state.players.Smoke["learned"] = ["secret"]
	check(Town.knows_recipe("Smoke", "secret"), "a learned recipe shows up")
	GameData.recipes.erase(learned_only)

	print("Guild materials")
	for spec: Array in [["Sheep1", "wool"], ["Herb1", "herb"]]:
		var node: Node2D = main.get_node("Entities/" + spec[0])
		gather(node)
		check(Inventory.count_of(spec[1]) >= 1, "gathered %s from %s" % [spec[1], spec[0]])
	Server.bag_of(1).add_item("wool", 8)
	Server.bag_of(1).add_item("hide", 6)
	as_guild("tailor")
	craft("spin_string")
	craft("spin_string")
	craft("weave_cloth")
	check(Inventory.count_of("string") == 4 and Inventory.count_of("cloth") == 1, "tailor spun string and wove cloth")
	as_guild("leatherworker")
	for i in 3:
		craft("tan_leather")
	craft("leather_armor")
	check(Inventory.count_of("leather_armor") == 1, "leatherworker made armor with the tailor's string")
	as_guild("")

	var bag := Server.bag_of(1)
	var missing := Crafting.craft(bag, {"inputs": {"iron_ingot": 999}, "output": {"item": "iron_sword"}})
	check(not missing.ok, "crafting without materials is refused")

	print("High quality roll")
	var hq := {"id": "t", "inputs": {}, "output": {"item": "iron_sword", "count": 1}, "high_quality_chance": 1.0}
	Crafting.craft(bag, hq)
	var last: Dictionary = bag.slots[-1]
	check(last.data.quality == "high", "forced high quality roll marks the item")
	check(last.data.stats.damage > 10 or last.data.stats.speed > 5, "high quality raised a stat")
	check(last.data.stats.durability == 100, "durability is never boosted")

	print("Town and guilds")
	check(Town.guild_of("Smoke") == "", "new player has no guild yet")
	Town.request_join_guild("blacksmith")
	check(Town.guild_of("Smoke") == "blacksmith", "joined the Blacksmiths")
	Town.request_join_guild("woodworker")
	check(Town.guild_of("Smoke") == "blacksmith", "guild can't be changed")
	var stockpile: Node2D = main.get_node("Entities/Stockpile")
	var table: Node2D = main.get_node("Entities/RoundTable")
	var logs := Inventory.count_of("log")
	player.global_position = Vector2(50, 50)
	Town.request_donate(Server.path_of(stockpile), "log", 1)
	check(Town.stock_of("log") == 0, "donating away from the stockpile is refused")
	use_spot(stockpile)
	Town.request_donate(Server.path_of(stockpile), "log", 2)
	check(Town.stock_of("log") == 2 and Inventory.count_of("log") == logs - 2, "donated logs to the stockpile")
	check(Town.contribution_of("Smoke") == 2, "donation counts as contribution")
	Town.request_donate(Server.path_of(stockpile), "iron_sword", 1)
	check(Town.stock_of("iron_sword") == 0, "gear can't be donated")
	check(Town.is_leader("Smoke"), "top contributor leads the guild")
	Town.state.players["Ghost"] = {"guild": "woodworker", "contribution": 0}
	check(Town.active_guilds().size() == 2, "two guilds have members")
	Town.state.stockpile = {"log": 15, "plank": 10, "iron_ingot": 4}
	Town.request_propose(Server.path_of(table), "watchtower")
	check(Town.state.proposal.is_empty(), "proposing away from the round table is refused")
	use_spot(table)
	Town.request_propose(Server.path_of(table), "palisade")
	check(Town.state.proposal.is_empty(), "can't propose what the stockpile can't pay for")
	Town.request_propose(Server.path_of(table), "watchtower")
	check(not Town.state.proposal.is_empty(), "leader proposed the watchtower")
	check(not Town.is_built("watchtower"), "one of two guilds is not a majority")
	Town.state.proposal.ends_at = 0.0
	Town._process(0.0)
	check(Town.is_built("watchtower"), "vote passed when time ran out with more yes than no")
	check(Town.stock_of("log") == 7 and Town.stock_of("iron_ingot") == 2, "upgrade cost taken from the stockpile")
	check(main.get_node_or_null("Entities/Upgrade_watchtower_29_11") != null, "watchtower appears in town")
	var hall: Node2D = main.get_node("Entities/Hall_blacksmith")
	Town.state.players["Helper"] = {"guild": "blacksmith", "contribution": 1}
	use_spot(hall)
	Town.request_appoint(Server.path_of(hall), "Helper")
	check(Town.assistant("blacksmith") == "Helper", "leader appointed an assistant")
	check(Town.seats().size() == 3, "leaders and the assistant hold seats")
	Town.state.stockpile = {"log": 30, "plank": 20, "iron_ingot": 4}
	use_spot(table)
	Town.request_propose(Server.path_of(table), "silo")
	check(not Town.is_built("silo"), "one of three seats is not a majority")
	Town.state.proposal.votes["Helper"] = true
	Town._resolve_vote(false)
	check(Town.is_built("silo"), "the assistant's vote made the majority")
	Town.request_propose(Server.path_of(table), "palisade")
	Town.request_vote(Server.path_of(table), false)
	check(not Town.state.proposal.is_empty(), "the proposer changing their vote alone doesn't end it")
	Town.state.proposal.votes["Ghost"] = false
	Town._resolve_vote(false)
	check(Town.state.proposal.is_empty() and not Town.is_built("palisade"), "a majority of no votes defeats a proposal")
	Town.state.players.erase("Ghost")
	Town.state.players.erase("Helper")

	print("Saving")
	player.global_position = Vector2(123, 145)
	gather(iron)
	player.global_position = Vector2(123, 145)
	Server.save_world()
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	check(saved.players.has("Smoke"), "player saved by name")
	check(absf(float(saved.players.Smoke.x) - 123.0) < 0.1, "player position saved")
	check(saved.players.Smoke.inventory.size() == bag.slots.size(), "player bag saved")
	check(saved.world["Entities/IronRock1"].depleted, "depleted rock saved")
	Server.remove_player(1)
	check(main.get_node_or_null("Entities/1") == null or main.get_node("Entities/1").is_queued_for_deletion(), "leaving removes the character")
	Server.running = false
	iron.apply_save_state({"depleted": false})
	Server.start(SAVE)
	check(iron.get_interaction() == "", "depleted rock restored on restart")
	await get_tree().process_frame
	Server.add_player(1, "Smoke")
	await get_tree().process_frame
	player = main.get_node("Entities/1")
	check(player.global_position.distance_to(Vector2(123, 145)) < 0.1, "player position restored on rejoin")
	check(Inventory.count_of("iron_sword") == 2, "crafted gear restored on rejoin")
	check(Town.guild_of("Smoke") == "blacksmith", "guild restored on restart")
	check(Town.is_built("watchtower"), "built upgrades restored on restart")

	print("Interaction from the player")
	player.global_position = iron.global_position + Vector2(0, 12)
	iron.apply_save_state({"depleted": false})
	for i in 10:
		await get_tree().physics_frame
	check(player._target == iron, "player targets the nearest rock")

	print("Gathering timing game")
	Server.check_gather_time = true
	Town.state.players["Smoke"] = {"guild": "blacksmith", "contribution": 0}
	var ore_before := Inventory.count_of("iron_ore")
	await tap_interact()
	check(player._gather_state == "filling", "tapping E starts the bar")
	await tap_interact()
	check(player._gather_state == "", "tapping outside the zone resets the bar")
	check(Inventory.count_of("iron_ore") == ore_before, "a miss gathers nothing")
	for i in 20:
		await get_tree().physics_frame
	await tap_interact()
	var zone_middle: float = player._zone_start + player._zone_width / 2.0
	while player._gather_state == "filling" and player._gather_elapsed / iron.gather_duration() < zone_middle:
		await get_tree().physics_frame
	await tap_interact()
	await get_tree().process_frame
	check(Inventory.count_of("iron_ore") > ore_before, "tapping inside the zone gathers ore")
	iron.apply_save_state({"depleted": false})
	await tap_interact()
	while player._gather_state == "filling":
		await get_tree().physics_frame
	check(player._gather_state == "", "letting the bar run out resets it")

	print("Trading")
	var bag_a := Bag.new()
	var bag_b := Bag.new()
	bag_a.add_item("log", 5)
	bag_a.add_item("iron_sword", 1, {"quality": "high", "stats": {"damage": 11, "speed": 5, "durability": 100}})
	bag_b.add_item("wool", 3)
	check(Trade.swap(bag_a, {"log": 2, "iron_sword": 1}, bag_b, {"wool": 3}) == "", "a fair trade goes through")
	check(bag_a.count_of("wool") == 3 and bag_a.count_of("log") == 3 and bag_a.count_of("iron_sword") == 0, "first bag got wool and kept 3 logs")
	check(bag_b.count_of("log") == 2 and bag_b.count_of("wool") == 0, "second bag got the logs")
	var traded_sword: Dictionary = bag_b.slots.filter(func(s: Dictionary) -> bool: return s.id == "iron_sword")[0]
	check(traded_sword.data.quality == "high", "traded gear keeps its high quality")
	check(Trade.swap(bag_a, {"log": 99}, bag_b, {}) != "", "can't trade items you don't have")
	var full := Bag.new()
	for i in Bag.MAX_SLOTS:
		full.add_item("iron_sword", 1, {"quality": "normal"})
	check(Trade.swap(bag_a, {"log": 1}, full, {}) != "" and bag_a.count_of("log") == 3, "a full bag stops the trade and nothing is lost")

	print("Gear and fighting")
	Server.check_gather_time = false
	var gear_bag := Server.bag_of(1)
	gear_bag.slots.clear()
	Server.send_bag(1)
	var deer: Node2D = main.get_node("Entities/Deer1")
	player.global_position = deer.global_position + Vector2(-10, 0)
	Combat.request_attack(Vector2.RIGHT)
	check(deer.health == deer.max_health, "no weapon, no attack")
	gear_bag.add_item("iron_sword", 1, {"quality": "normal", "stats": {"damage": 10, "speed": 5, "durability": 100}})
	gear_bag.add_item("leather_armor", 1)
	Combat.request_equip(0)
	check(str(Combat.equipment.weapon.get("id", "")) == "iron_sword" and gear_bag.count_of("iron_sword") == 0, "clicking a sword in the bag wears it")
	Combat.request_equip(0)
	check(Combat.armor_of(1) == 5 and gear_bag.slots.is_empty(), "armor is worn too")
	Combat.request_attack(Vector2.RIGHT)
	check(deer.health == 5, "a sword hits the deer for 10")
	Combat.request_attack(Vector2.RIGHT)
	check(deer.health == 5, "you can't swing again straight away")
	Combat._ready_at.clear()
	Combat.request_attack(Vector2.RIGHT)
	check(deer.state == "carcass" and deer.get_interaction() == "gather", "the deer falls and can be skinned")
	gather(deer)
	check(gear_bag.count_of("hide") >= 1 and deer.state == "gone", "skinning the body gives hide")
	Combat.request_unequip("armor")
	check(Combat.armor_of(1) == 0 and gear_bag.count_of("leather_armor") == 1, "clicking worn armor takes it off")

	print("Bow and arrows")
	gear_bag.add_item("log", 1)
	Server.request_craft("make_arrows")
	check(gear_bag.count_of("arrow") == 5, "anyone can make 5 arrows from a log in the bag")
	gear_bag.add_item("wooden_bow", 1)
	Combat.request_equip(gear_bag.slots.size() - 1)
	check(str(Combat.equipment.weapon.get("id", "")) == "wooden_bow" and gear_bag.count_of("iron_sword") == 1, "the bow swaps places with the sword")
	var deer2: Node2D = main.get_node("Entities/Deer2")
	player.global_position = deer2.global_position + Vector2(-40, 0)
	Combat._ready_at.clear()
	Combat.request_attack(Vector2.RIGHT)
	check(deer2.health == deer2.max_health - 7 and gear_bag.count_of("arrow") == 4, "an arrow hits a deer 40 pixels away")
	Combat._ready_at.clear()
	player.global_position = Vector2(23 * 16 + 8, 15 * 16 + 8)
	var shot_from := player.global_position
	Combat.request_attack(Vector2.UP)
	check(Combat.ground_arrows.size() == 1 and gear_bag.count_of("arrow") == 3, "a missed arrow lands on the ground")
	var landed: Vector2 = Combat.ground_arrows.values()[0] if not Combat.ground_arrows.is_empty() else Vector2.ZERO
	check(absf(landed.distance_to(shot_from) - 50.0) < 0.5, "it flies 50 pixels")
	await get_tree().process_frame
	check(main.get_node_or_null("Entities/Arrow_%d" % Combat.ground_arrows.keys()[0]) != null, "the arrow shows on the ground")
	player.global_position = landed + Vector2(0, 8)
	Combat.request_pickup_arrow(Combat.ground_arrows.keys()[0])
	check(Combat.ground_arrows.is_empty() and gear_bag.count_of("arrow") == 4, "E picks the arrow back up")

	print("Wolves, death and the graveyard")
	Combat.reset_player(1)
	var wolf: Node2D = main.get_node("Entities/Wolf1")
	player.global_position = wolf.global_position + Vector2(8, 0)
	for i in 30:
		await get_tree().physics_frame
	check(Combat._hp[1] < Combat.BASE_HEALTH, "a wolf bites anyone close")
	var fell_at := player.global_position
	Combat.hurt_player(1, 999, "a test")
	check(Combat.is_dead(1) and player.is_spirit(), "at 0 health you die")
	check(player.global_position.distance_to(Combat.GRAVEYARD) < 1.0, "your spirit appears at the graveyard")
	var corpse: Node2D = main.get_node_or_null("Entities/Corpse_1")
	check(corpse != null and corpse.global_position == fell_at, "your body stays where you fell")
	check(Server.reachable(1, Server.path_of(iron)) == null, "spirits can't gather or use things")
	Combat.request_resurrect()
	check(Combat.is_dead(1), "you can't come back from the graveyard")
	Server.save_world()
	check(Server._saved_players.Smoke.get("dead") != null, "being dead is saved")
	player.global_position = fell_at + Vector2(6, 0)
	Combat.request_resurrect()
	check(not Combat.is_dead(1) and Combat._hp[1] == Combat.BASE_HEALTH / 2, "walking back to your body brings you back with half health")
	await get_tree().process_frame
	check(main.get_node_or_null("Entities/Corpse_1") == null and not player.is_spirit(), "the body is gone and you're solid again")
	player.global_position = Vector2(23 * 16 + 8, 15 * 16 + 8)
	gear_bag.add_item("healing_salve", 1)
	Combat._hp[1] = 10
	var salve_index := -1
	for i in gear_bag.slots.size():
		if gear_bag.slots[i].id == "healing_salve":
			salve_index = i
	Combat.request_use_item(salve_index)
	check(Combat._hp[1] == 35 and gear_bag.count_of("healing_salve") == 0, "a healing salve heals 25")
	Combat.reset_player(1)

	print("Invasions")
	check(not Invasion.state.active and Invasion.state.seconds_left > 0, "the next invasion is counting down")
	Invasion.request_start_now()
	check(Invasion.state.active and Invasion.state.raiders_left == 3, "F10 starts invasion 1 with 3 raiders")
	while Invasion._to_spawn > 0:
		Invasion._spawn_left = 0.0
		await get_tree().physics_frame
	await get_tree().physics_frame
	var alive := func() -> Array: return Invasion.raiders().filter(func(r: Node) -> bool: return r.is_alive())
	check(alive.call().size() == 3, "the raiders appear at both ends of the road")
	var raider: Node2D = alive.call()[0]
	var start_distance := raider.global_position.distance_to(Invasion.TOWN_CENTER)
	for i in 20:
		await get_tree().physics_frame
	check(raider.global_position.distance_to(Invasion.TOWN_CENTER) < start_distance, "raiders march toward the town square")
	raider.global_position = Invasion.TOWN_CENTER + Vector2(10, 0)
	raider._attack_left = 0.0
	for i in 2:
		await get_tree().physics_frame
	check(Invasion.state.town_health == Invasion.TOWN_HEALTH - 4, "a raider in the square hurts the town")
	check(Combat._hp[1] == Combat.BASE_HEALTH, "raiders don't attack players")
	raider.take_damage(99, 1)
	check(raider.state == "gone" and Invasion.state.raiders_left == 2, "killing a raider counts down")
	Town.state.built.append("watchtower")
	var r2: Node2D = alive.call()[0]
	var r3: Node2D = alive.call()[1]
	r2.global_position = Invasion.WATCHTOWER + Vector2(0, 30)
	r3.global_position = Vector2(2 * 16, 15 * 16 + 8)
	Invasion._watchtower_shoot()
	check(r2.health == 25 - Invasion.WATCHTOWER_DAMAGE, "the watchtower shoots the nearest raider")
	gear_bag.add_item("spike_trap", 1)
	player.global_position = Vector2(10 * 16 + 8, 15 * 16 + 8)
	var trap_index := -1
	for i in gear_bag.slots.size():
		if gear_bag.slots[i].id == "spike_trap":
			trap_index = i
	Invasion.request_place_trap(trap_index)
	check(Invasion.traps.size() == 1 and gear_bag.count_of("spike_trap") == 0, "clicking a spike trap in the bag sets it where you stand")
	await get_tree().process_frame
	check(main.get_node("Entities").get_children().any(func(n: Node) -> bool: return n.name.begins_with("Trap_")), "the trap shows on the ground")
	r3.global_position = Invasion.traps.values()[0]
	Invasion._check_traps()
	check(r3.health == 25 - Invasion.TRAP_DAMAGE and Invasion.traps.is_empty(), "a trap hurts the first raider on it and is used up")
	Town.state.built.append("palisade")
	r3.global_position = Invasion.GATES[0] + Vector2(-3, 0)
	for i in 5:
		await get_tree().physics_frame
	check(r3._wall_wait > 0.0 and r3.global_position.distance_to(Invasion.GATES[0]) <= 6.0, "the palisade holds raiders at its gate")
	for r: Node2D in alive.call():
		r.take_damage(99, 1)
	check(not Invasion.state.active, "killing every raider ends the invasion")
	Town.state.built = ["silo", "palisade"]
	Town.state.stockpile = {"log": 10}
	Town.publish()
	await get_tree().process_frame
	check(main.get_node("Entities").get_children().any(func(n: Node) -> bool: return n.name.begins_with("Upgrade_silo")), "a built silo shows on the map")
	Invasion.start()
	check(Invasion.state.raiders_left == 5, "the next invasion brings more raiders")
	Invasion.hurt_town(9999)
	check(not Invasion.state.active and not Town.is_built("silo") and Town.is_built("palisade") and Town.stock_of("log") == 5,
			"if the town falls, the silo saves it once: silo gone, half the stock lost")
	await get_tree().process_frame
	check(main.get_node("Entities").get_children().all(func(n: Node) -> bool: return not n.name.begins_with("Upgrade_silo")), "the silo disappears from the map")
	Invasion.start()
	Invasion.hurt_town(9999)
	check(Town.state.built.is_empty() and Town.state.stockpile.is_empty(), "without a silo the town falls: stock and upgrades lost")
	Server.save_world()
	var saved_world: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(SAVE))
	check(int(saved_world.invasion.number) == 3, "the invasion count is saved")
	Invasion.reset()

	print("Zones")
	check(Zones.zones.size() >= 10, "data/zones.json loads (%d zones)" % Zones.zones.size())
	check(Zones.world_rect.size.x >= 380 and Zones.world_rect.size.y >= 250, "the island map loads (%s tiles)" % Zones.world_rect.size)
	check(Zones.zone_at(Vector2(24 * 16, 15 * 16)).get("id", "") == "home_vale", "the town is in Home Vale")
	check(Zones.zone_at(Vector2(-30 * 16, 60 * 16)).get("id", "") == "whispering_woods", "the Woods are south-west of town")
	check(Zones.zone_at(Vector2(-20 * 16, -40 * 16)).get("id", "") == "stonecrag_highlands", "the Highlands are north-west of town")
	check(Zones.zone_at(Vector2(80 * 16, 10 * 16)).get("id", "") == "sunscorch_scrub", "the Scrub plains are east of town")
	check(Zones.zone_at(Vector2(150 * 16, -20 * 16)).get("id", "") == "blighted_wastes", "the Blighted Wastes are in the east")
	check(Zones.zone_at(Vector2(0, -100 * 16)).get("id", "") == "frostpine_tundra", "the Tundra is in the far north")
	check(Zones.zone_at(Vector2(-115 * 16, 140 * 16)).is_empty(), "the corner of the map is open sea")
	var ground: TileMapLayer = main.get_node("Ground")
	check(ground.get_cell_atlas_coords(Vector2i(-118, 140)) == Zones.TILES.sea, "the sea is painted around the island")
	check(not Zones.is_open_ground(Vector2(-115 * 16, 140 * 16)) and Zones.is_open_ground(Vector2(24 * 16, 17 * 16)), "nobody can stand in the sea; the town square is open")
	check(ground.get_cell_atlas_coords(Vector2i(0, 15)) == Zones.TILES.path and ground.get_cell_atlas_coords(Vector2i(-1, 15)) == Zones.TILES.path, "the road runs west out of the Vale")
	check(ground.get_cell_atlas_coords(Vector2i(23, 0)) == Zones.TILES.path and ground.get_cell_atlas_coords(Vector2i(23, -1)) == Zones.TILES.path, "a road runs north out of the Vale")
	check(ground.get_cell_atlas_coords(Vector2i(47, 15)) == Zones.TILES.path and ground.get_cell_atlas_coords(Vector2i(23, 29)) == Zones.TILES.path, "roads leave the Vale east and south too")
	check(ground.get_cell_atlas_coords(Vector2i(33, -1)) == Zones.TILES.water and ground.get_cell_atlas_coords(Vector2i(34, 30)) == Zones.TILES.water, "the Vale's river runs on north and south")
	var zone_nodes := {}
	for node: Node in main.get_node("Entities").get_children():
		if node.name.begins_with("Z_"):
			var key := str(node.get("item_id")) if node.get("item_id") != null else (str(node.get("log_item")) if node.get("log_item") != null else str(node.get("carcass_item")))
			if not zone_nodes.has(key):
				zone_nodes[key] = node
	for item_id: String in ["hardwood_log", "pine_log", "resin", "copper_ore", "tin_ore", "silver_ore", "quartz",
			"mushroom", "moonpetal", "flax", "spider_silk", "mountain_sage", "snowcap", "goat_fleece",
			"boar_hide", "bear_hide", "goat_hide"]:
		check(zone_nodes.has(item_id), "a zone has %s" % item_id)
	Server.check_gather_time = false
	var copper: Node2D = zone_nodes.get("copper_ore")
	var had := Inventory.count_of("copper_ore")
	gather(copper)
	await get_tree().process_frame
	check(Inventory.count_of("copper_ore") > had, "mining a Highlands copper rock gives copper ore")
	var ash: Node2D = zone_nodes.get("hardwood_log")
	had = Inventory.count_of("hardwood_log")
	gather(ash)
	await get_tree().process_frame
	check(Inventory.count_of("hardwood_log") > had, "felling an ash tree gives hardwood logs")
	var fishing: Array = main.get_node("Entities").get_children().filter(
			func(n: Node) -> bool: return str(n.get("display_name")) == "Lake Fishing Spot")
	check(fishing.size() == 5, "the forest lake has 5 fishing spots")
	var fish_before := Inventory.count_of("trout") + Inventory.count_of("eel") + Inventory.count_of("small_fish")
	gather(fishing[0])
	await get_tree().process_frame
	check(Inventory.count_of("trout") + Inventory.count_of("eel") + Inventory.count_of("small_fish") > fish_before, "fishing in the lake catches a fish")
	check(int(Server.counts.gathered.get("copper_ore", 0)) > 0, "the playtest counter counts gathers")

	print("Crafting progression")
	var me := "Smoke"
	var rec: Dictionary = Town.state.players[me]
	var smelt := Crafting.find_recipe("smelt_iron")
	rec.erase("season_crafts")
	var first_xp := Progression.craft_xp(me, Crafting.find_recipe("smelt_copper"))
	var again_xp := Progression.craft_xp(me, smelt)
	check(first_xp > again_xp, "the first craft of a recipe gives bonus XP (%d vs %d)" % [first_xp, again_xp])
	rec.season_crafts = {"smelt_iron": 10}
	var half := Progression.craft_xp(me, smelt)
	rec.season_crafts = {"smelt_iron": 100}
	var floor_xp := Progression.craft_xp(me, smelt)
	check(half < again_xp and floor_xp < half and floor_xp >= 1, "XP per recipe drops during a season (%d, %d, %d)" % [again_xp, half, floor_xp])
	rec.erase("season_crafts")
	var level_before := Progression.level_of(me)
	rec.xp = Progression.xp_to_next(level_before) - 1
	Progression.award_craft(me, smelt)
	check(Progression.level_of(me) == level_before + 1, "enough XP raises the guild level")
	check(Progression.craft_xp(me, smelt) < again_xp, "after the first craft, the bonus is gone")
	check(Progression.talent_points(me) >= 1, "a level gives a talent point")
	rec.level = 6
	check(Progression.recipe_blocker(me, Crafting.find_recipe("bronze_sword")).contains("Forge"), "tier 2 gear needs the town forge")
	Town.state.built.append("forge")
	check(Progression.recipe_blocker(me, Crafting.find_recipe("bronze_sword")) == "", "with the forge built, a level 6 blacksmith can make a bronze sword")

	print("Coins and trainers")
	var bronze := Crafting.find_recipe("bronze_sword")
	rec.erase("coins")
	Town.player_joined(me)
	check(Economy.coins_of(me) == Economy.start_coins(), "a player with no purse gets %d starting coins" % Economy.start_coins())
	check(not Town.knows_recipe(me, "bronze_sword"), "tier 2 recipes must be bought from a trainer")
	check(Economy.value_of("bronze_sword") > Economy.value_of("bronze_ingot") and Economy.value_of("copper_ore") >= 1,
			"crafted things are worth more than their materials")
	var bs_hall: Node2D = main.get_node("Entities/Hall_blacksmith")
	player.global_position = bs_hall.global_position + Vector2(0, 12)
	var coins_before := Economy.coins_of(me)
	Economy.request_learn_recipe(Server.path_of(main.get_node("Entities/Hall_tailor")), "silk_robe")
	check(Economy.coins_of(me) == coins_before, "a trainer only teaches its own guild")
	rec.level = 1
	Economy.request_learn_recipe(Server.path_of(bs_hall), "bronze_sword")
	check(not Town.knows_recipe(me, "bronze_sword"), "the Expert rank is closed below its guild level")
	rec.level = 6
	Economy.request_learn_recipe(Server.path_of(bs_hall), "bronze_sword")
	check(Town.knows_recipe(me, "bronze_sword") and Economy.coins_of(me) == coins_before - Economy.recipe_price(bronze),
			"buying the bronze sword recipe from the trainer (%d coins)" % Economy.recipe_price(bronze))
	var sbag := Server.bag_of(1)
	sbag.slots.clear()
	sbag.add_item("bronze_ingot", 4)
	sbag.add_item("iron_ingot", 2)
	sbag.add_item("handle", 2)
	Server.request_craft("bronze_sword", 3)
	var swords: Array = sbag.slots.filter(func(s: Dictionary) -> bool: return s.id == "bronze_sword")
	check(swords.size() == 1 and Progression.quality_info(str(swords[0].data.quality)).has("name"), "a crafted sword has a quality tier (%s)" % (swords[0].data.get("quality", "?") if swords.size() > 0 else "none"))
	check(swords.size() == 1 and str(swords[0].data.get("maker", "")) == me, "crafted gear carries the maker's mark")
	var low := 0
	var high := 0
	for i in 40:
		low += 1 if str(Progression.roll_quality(me, Crafting.find_recipe("bronze_sword"), 0, sbag, 0.0).id) != "common" else 0
		high += 1 if str(Progression.roll_quality(me, Crafting.find_recipe("bronze_sword"), 3, sbag, 0.0).id) != "common" else 0
	check(high > low, "hitting the timing game gives better quality (%d vs %d of 40 above Common)" % [high, low])
	check(Progression.learned_talents(me).is_empty() and Progression.can_learn_talent(me, "bs_edge") == "", "a talent can be learned with a point")
	Progression.request_learn_talent("bs_edge")
	check("bs_edge" in Progression.learned_talents(me), "learning a talent")
	check(Progression.talent_value(me, "quality", "weapon") > 0.0, "the talent raises weapon quality")
	check(Progression.can_learn_talent(me, "bs_master_blade") != "", "a talent needs the one above it")
	check(Progression.perk_value(me, "max_health") > 0.0 and Combat.max_health(1) > Combat.BASE_HEALTH, "the level 5 blacksmith perk adds max health")
	sbag.add_item("small_fish", 1)
	sbag.add_item("log", 1)
	Server.request_craft("grilled_fish", -1)
	check(sbag.count_of("grilled_fish") == 1, "anyone can cook grilled fish")
	check(Progression.cook_xp_of(me) > 0 or Progression.cook_level_of(me) > 1, "cooking gives cooking XP")
	sbag.add_item("trout_supper", 1)
	var hp_before := Combat.max_health(1)
	Combat.request_use_item(sbag.slots.find(sbag.slots.filter(func(s: Dictionary) -> bool: return s.id == "trout_supper")[0]))
	check(Combat.max_health(1) == hp_before + 10, "a trout supper adds 10 max health for a while")
	sbag.add_item("bronze_pickaxe", 1)
	check(float(Progression.gather_tools(sbag, "mining").extra_yield_chance) > 0.0, "a bronze pickaxe in the bag helps mining")
	check(int(Server.counts.crafted.get("bronze_sword", 0)) == 1, "the playtest counter counts crafts")

	print("Market")
	var stall: Node2D = main.get_node("Entities/MarketStall")
	var spath := Server.path_of(stall)
	player.global_position = stall.global_position + Vector2(0, 12)
	sbag.add_item("copper_ore", 5)
	var c0 := Economy.coins_of(me)
	Economy.request_sell_to_town(spath, "copper_ore", 5)
	check(sbag.count_of("copper_ore") == 0 and Economy.coins_of(me) == c0 + 5 * Economy.sell_price("copper_ore"),
			"selling ore to the town at its floor price")
	var sword_quality := str(swords[0].data.get("quality", ""))
	Economy.request_list_item(spath, "bronze_sword", 1, 30)
	var listing: Dictionary = Economy.listings_of(me)[0] if Economy.listings_of(me).size() > 0 else {}
	check(sbag.count_of("bronze_sword") == 0 and int(listing.get("price", 0)) == 30, "listing a sword on the market")
	Economy.request_cancel_listing(spath, int(listing.get("id", 0)))
	var back: Array = sbag.slots.filter(func(s: Dictionary) -> bool: return s.id == "bronze_sword")
	check(back.size() == 1 and str(back[0].data.get("quality", "")) == sword_quality and Economy.listings().is_empty(),
			"taking a listing back returns the sword with its quality")
	Economy.request_list_item(spath, "bronze_sword", 1, 30)
	Town.state.players["Seller"] = {"guild": "tailor", "contribution": 0, "coins": 0}
	Economy.listings()[0].seller = "Seller"
	rec.coins = 100
	var c1 := Economy.coins_of(me)
	Economy.request_buy_listing(spath, int(Economy.listings()[0].id), 1)
	check(sbag.count_of("bronze_sword") == 1 and Economy.coins_of(me) == c1 - 30 and Economy.coins_of("Seller") == 28,
			"buying from another player pays them, minus the town's 5%% fee (%d)" % Economy.coins_of("Seller"))
	Town.state.players.erase("Seller")
	Town.state.built.erase("forge")

	print("Testing shortcut")
	Server.check_gather_time = false
	gather(iron)
	gather(tree)
	check(iron.get_interaction() == "" and tree.get_interaction() == "use", "rock and tree used up")
	Server.request_refill_resources()
	check(iron.get_interaction() == "gather" and tree.get_interaction() == "gather", "F9 refills every resource")

	print("Movement")
	var hud: Node = main.get_node("HUD")
	var fails := [0]
	player.gather_failed.connect(func() -> void: fails[0] += 1)
	iron.apply_save_state({"depleted": false})
	for i in 30:
		await get_tree().physics_frame
	await tap_interact()
	await tap_interact()
	check(fails[0] == 1 and hud._fail_left > 0.0, "a miss flashes the bar red")
	player.global_position = Vector2(23 * 16 + 8, 15 * 16 + 8)
	await get_tree().physics_frame
	var start := player.global_position
	Input.action_press("roll")
	await get_tree().physics_frame
	Input.action_release("roll")
	for i in 20:
		await get_tree().physics_frame
	var rolled := player.global_position.distance_to(start)
	check(rolled > 20.0 and rolled < 60.0, "space rolls a short way (%d px)" % rolled)
	check(player.anim != "roll", "the roll animation finishes")
	check(player.sprite.sprite_frames != null and player.sprite.sprite_frames.has_animation(&"run_left"),
			"the player has animated sprites")

	Server.delete_save()
	print("")
	if failures.is_empty():
		print("ALL CHECKS PASSED")
	else:
		print("%d CHECK(S) FAILED" % failures.size())
	get_tree().quit(1 if not failures.is_empty() else 0)
