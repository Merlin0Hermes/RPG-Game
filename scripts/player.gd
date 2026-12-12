extends CharacterBody2D
## Reference player controller: 4-direction movement + full animation state machine. Adapt freely.
@onready var sprite: AnimatedSprite2D = $AnimatedSprite2D
const WALK := 70.0
const RUN := 120.0
const CLIMB := 36.0
var facing := "down"
var state := "idle"           # idle walk run attack walk_attack run_attack hurt death climb
var locked := false           # true while attack/hurt/death plays
var gender := "male"
var armed := false            # set from equipment (weapon slot filled)
var on_vine = null

func _ready() -> void:
	gender = GameState.character["gender"]
	sprite.sprite_frames = CharacterFrames.build(gender)
	sprite.offset = Vector2(0, -(46 - 32))      # origin (32,46) in 64x64 frame => feet at node position
	sprite.animation_finished.connect(_on_anim_finished)
	_play("idle")

func _prefix() -> String:
	return "sword_" if armed else "unarmed_"

func _play(s: String) -> void:
	var name := "%s%s_%s" % [_prefix(), s, facing]
	if s == "climb": name = "%swalk_up" % _prefix()
	if sprite.animation != name:
		sprite.play(name)

func _physics_process(_d: float) -> void:
	if locked or state == "death":
		return
	var dir := Input.get_vector("move_left", "move_right", "move_up", "move_down")
	if on_vine != null:
		velocity = Vector2(0, dir.y * CLIMB)
		state = "climb"; _play("climb"); sprite.speed_scale = 0.5 if dir.y != 0 else 0.0
		move_and_slide(); return
	sprite.speed_scale = 1.0
	if dir != Vector2.ZERO:
		facing = ("right" if dir.x > 0 else "left") if abs(dir.x) >= abs(dir.y) else ("down" if dir.y > 0 else "up")
	var running := Input.is_action_pressed("run") and dir != Vector2.ZERO and GameState.stamina > 0.0
	var speed := (RUN if running else WALK) + GameState.bonus_speed
	velocity = dir * speed
	if Input.is_action_just_pressed("attack") and armed:
		state = ("run_attack" if running else ("walk_attack" if dir != Vector2.ZERO else "attack")); locked = true; _play(state)
	else:
		state = "run" if running else ("walk" if dir != Vector2.ZERO else "idle"); _play(state)
		sprite.speed_scale = clamp(velocity.length() / (RUN if running else WALK), 0.5, 1.5) if dir != Vector2.ZERO else 1.0
	move_and_slide()

func hurt() -> void:
	if state == "death": return
	state = "hurt"; locked = true; velocity = Vector2.ZERO; _play("hurt")

func die() -> void:
	state = "death"; locked = true; velocity = Vector2.ZERO; _play("death")

func _on_anim_finished() -> void:
	if state == "death":
		sprite.pause(); return                 # hold last frame
	if state in ["attack", "walk_attack", "run_attack", "hurt"]:
		locked = false; state = "idle"; _play("idle")

func _on_frame_changed() -> void:             # connect AnimatedSprite2D.frame_changed
	if state in ["attack", "walk_attack", "run_attack"]:
		var hf := CharacterFrames.hit_frames(gender, _prefix() + state, facing)
		$Hitbox.monitoring = sprite.frame in hf
