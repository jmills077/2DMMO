extends Node
# Throwaway: loads the world, hosts, poses the player, saves screenshots.
func _ready() -> void:
	var world: Node = load("res://scenes/main.tscn").instantiate()
	get_tree().root.add_child.call_deferred(world)
	await get_tree().create_timer(2.0).timeout
	var out := OS.get_environment("SHOT_DIR")
	var spots: Array = JSON.parse_string(OS.get_environment("SHOT_SPOTS"))
	var player: Node2D = get_tree().get_first_node_in_group("local_player")
	if player and Town.guild_of(player.player_name) == "":
		Town.request_join_guild(OS.get_environment("SHOT_GUILD") if OS.get_environment("SHOT_GUILD") != "" else "blacksmith", OS.get_environment("SHOT_BODY") if OS.get_environment("SHOT_BODY") != "" else "female")
	await get_tree().create_timer(0.5).timeout
	for ui in get_tree().get_nodes_in_group("town_picker"):
		ui.visible = false
	for i in spots.size():
		player = get_tree().get_first_node_in_group("local_player")
		player.teleport(Vector2(spots[i][0], spots[i][1]))
		await get_tree().create_timer(1.2).timeout
		get_viewport().get_texture().get_image().save_png("%s/shot_%d.png" % [out, i])
	get_tree().quit()
