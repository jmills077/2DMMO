extends Node
func _ready() -> void:
	var world: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(world)
	await get_tree().create_timer(2.0).timeout
	var p: Node2D = get_tree().get_first_node_in_group("local_player")
	Town.request_join_guild("blacksmith", "female")
	await get_tree().create_timer(0.3).timeout
	var me: String = p.player_name
	var rec: Dictionary = Town.state.players[me]
	rec.level = 3; rec.coins = 47; rec.learned = ["bronze_sword", "smelt_copper"]
	Town.state.players["Mira"] = {"guild": "tailor", "contribution": 3, "coins": 10}
	Town.state.market = [
		{"id": 1, "seller": "Mira", "item": "linen_hood", "count": 1, "data": {"quality": "superior", "maker": "Mira"}, "price": 24},
		{"id": 2, "seller": "Mira", "item": "flax", "count": 12, "data": {}, "price": 3},
		{"id": 3, "seller": me, "item": "bronze_ingot", "count": 4, "data": {}, "price": 9},
	]
	Town.state.market_next = 4
	Town.publish()
	var bag := Server.bag_of(1)
	for id in ["copper_ore", "tin_ore", "coal", "hardwood_log"]:
		bag.add_item(id, 8)
	Server.send_bag(1)
	var stall: Node2D = world.get_node("Entities/MarketStall")
	p.teleport(stall.global_position + Vector2(0, 18))
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/e_0.png")
	var tui: Node = world.get_node("HUD").find_children("*", "", true, false).filter(func(n): return n.has_method("_draw_market"))[0]
	tui.open("market", "", Server.path_of(stall))
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/e_1.png")
	tui._show_tab("sell")
	await get_tree().create_timer(0.4).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/e_2.png")
	tui.close()
	var hall: Node2D = world.get_node("Entities/Hall_blacksmith")
	p.teleport(hall.global_position + Vector2(0, 14))
	await get_tree().create_timer(0.5).timeout
	tui.open("guild_hall", "blacksmith", Server.path_of(hall))
	await get_tree().create_timer(0.5).timeout
	get_viewport().get_texture().get_image().save_png("/home/claude/shots/e_3.png")
	get_tree().quit()
