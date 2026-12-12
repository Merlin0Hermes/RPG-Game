class_name CharacterFrames
extends RefCounted
## Builds a SpriteFrames for one gender ("male"/"female") from data/character_animations.json.
## Animation names: "<state>_<dir>" e.g. "sword_walk_left", "unarmed_idle_down".
const DIRS := {"down": 0, "left": 1, "right": 2, "up": 3}
const FRAME := 64

static func build(gender: String) -> SpriteFrames:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/character_animations.json"))
	var sf := SpriteFrames.new()
	sf.remove_animation("default")
	var states: Dictionary = spec["states"][gender]
	for state_name in states.keys():
		var st: Dictionary = states[state_name]
		var tex: Texture2D = load("res://" + st["sheet"])
		var durs: Array = st["durations_ms"]
		for dir_name in DIRS.keys():
			var anim := "%s_%s" % [state_name, dir_name]
			sf.add_animation(anim)
			sf.set_animation_loop(anim, st["loop"])
			# AnimatedSprite2D frame duration is a relative multiplier of 1/fps: use base fps 1000/150 and scale per frame
			var base_ms := 150.0
			sf.set_animation_speed(anim, 1000.0 / base_ms)
			for i in st["frames"]:
				var at := AtlasTexture.new()
				at.atlas = tex
				at.region = Rect2(i * FRAME, DIRS[dir_name] * FRAME, FRAME, FRAME)
				sf.add_frame(anim, at, float(durs[i]) / base_ms)
	return sf

static func hit_frames(gender: String, state_name: String, dir_name: String) -> Array:
	var spec: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/character_animations.json"))
	var st: Dictionary = spec["states"][gender][state_name]
	return st.get("active_hit_frames_by_dir", {}).get(dir_name, [])
