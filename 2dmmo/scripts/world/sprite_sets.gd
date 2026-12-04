class_name SpriteSets
extends RefCounted
## Builds the animations for characters and creatures from the sprite sheets
## in art/characters/ and art/creatures/ (one PNG per animation).
##
## Characters (male, female, goblin): frames are 32 x 40 and each sheet has
## four rows: Down, Left, Right, Up. Animations are named "<anim>_<dir>",
## for example "run_left".
## Creatures (deer, wolf, sheep, sheep_sheared): frames are 32 x 32, one row,
## facing right (flip the sprite for left). Animations are named "<anim>".
##
## To add an animation, drop its sheet in the folder and add a line below.
## The number of frames is worked out from the sheet's width.

const DIRS := ["down", "left", "right", "up"]

## Where the character's feet are, measured from the frame's centre.
## Sprites are moved up by this much so the feet sit on the node's position.
const CHARACTER_FOOT := 16.0  # feet at y = 36 in a 40 px frame
const CREATURE_FOOT := 13.0  # feet at y = 29 in a 32 px frame

## anim name -> [frames per second, loops]
const CHARACTER_ANIMS := {
	"idle": [4.0, true],
	"run": [10.0, true],
	"jump": [10.0, false],
	"roll": [18.0, false],
	"gather": [8.0, true],
	"mine": [8.0, true],
	"kneel_work": [6.0, true],
	"attack_sword": [14.0, false],
	"shoot_bow": [12.0, false],
	"hurt": [10.0, false],
	"death": [6.0, false],
	"attack_dagger": [12.0, false],
}

const CREATURE_ANIMS := {
	"idle": [4.0, true],
	"walk": [6.0, true],
	"run": [10.0, true],
	"graze": [3.0, true],
	"attack": [10.0, false],
	"hurt": [10.0, false],
	"death": [6.0, false],
}

static var _cache := {}


static func is_character(set_name: String) -> bool:
	return set_name in ["male", "female", "goblin"]


## The SpriteFrames for "male", "female", "goblin", "deer", "wolf", "sheep"
## or "sheep_sheared". Built once, then shared.
static func frames(set_name: String) -> SpriteFrames:
	if _cache.has(set_name):
		return _cache[set_name]
	var result := SpriteFrames.new()
	result.remove_animation("default")
	var character := is_character(set_name)
	var folder := "res://art/%s/%s/" % ["characters" if character else "creatures", set_name]
	var anims: Dictionary = CHARACTER_ANIMS if character else CREATURE_ANIMS
	var size := Vector2i(32, 40) if character else Vector2i(32, 32)
	for anim: String in anims:
		var path := folder + anim + ".png"
		if not ResourceLoader.exists(path):
			continue
		var sheet: Texture2D = load(path)
		var count := maxi(1, sheet.get_width() / size.x)
		var rows := DIRS if character else [""]
		for row in rows.size():
			var anim_name: String = anim if not character else "%s_%s" % [anim, rows[row]]
			result.add_animation(anim_name)
			result.set_animation_speed(anim_name, float(anims[anim][0]))
			result.set_animation_loop(anim_name, bool(anims[anim][1]))
			for i in count:
				var frame := AtlasTexture.new()
				frame.atlas = sheet
				frame.region = Rect2(i * size.x, row * size.y, size.x, size.y)
				result.add_frame(anim_name, frame)
	_cache[set_name] = result
	return result


## The last frame of an animation (a body lying on the ground, for death).
static func last_frame(set_name: String, anim_name: String) -> Texture2D:
	var f := frames(set_name)
	if not f.has_animation(anim_name):
		return null
	return f.get_frame_texture(anim_name, f.get_frame_count(anim_name) - 1)


## Which way a movement points: "down", "left", "right" or "up".
static func dir_of(v: Vector2, fallback := "down") -> String:
	if v.length() < 0.01:
		return fallback
	if absf(v.x) > absf(v.y):
		return "right" if v.x > 0.0 else "left"
	return "down" if v.y > 0.0 else "up"


## Where to put the sprite so its feet sit 4 px below the node (where the
## old 16 x 16 art had them, just under the collision box).
static func foot_offset(set_name: String) -> Vector2:
	return Vector2(0, 4.0 - (CHARACTER_FOOT if is_character(set_name) else CREATURE_FOOT))
