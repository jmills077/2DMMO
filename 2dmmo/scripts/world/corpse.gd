extends StaticBody2D
## A dead player's body, lying where they fell. Only its owner's spirit can
## use it: press E next to it to come back to life here.
## Created by autoload/combat.gd in every window.

var owner_peer := 0


func _ready() -> void:
	add_to_group("corpse")
	collision_layer = 2  # interactable, not solid
	collision_mask = 0
	# The fallen character plays its death animation and stays lying down.
	var who := Server.player_node(owner_peer)
	var body := Town.body_of(str(who.player_name)) if who else "male"
	var sprite := AnimatedSprite2D.new()
	sprite.sprite_frames = SpriteSets.frames(body)
	sprite.position = SpriteSets.foot_offset(body)
	sprite.modulate = Color(0.85, 0.85, 0.85)
	add_child(sprite)
	sprite.play(&"death_%s" % (who.facing_dir if who else "down"))
	var shape := CollisionShape2D.new()
	var rect := RectangleShape2D.new()
	rect.size = Vector2(14, 8)
	shape.shape = rect
	add_child(shape)


func is_mine() -> bool:
	return multiplayer.has_multiplayer_peer() and owner_peer == multiplayer.get_unique_id()


func get_interaction() -> String:
	return "use" if is_mine() else ""


func get_prompt() -> String:
	return "Press E: return to your body" if is_mine() else ""


func use() -> void:
	Combat.request_resurrect.rpc_id(1)
