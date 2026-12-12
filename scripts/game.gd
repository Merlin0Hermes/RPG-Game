extends Node2D

const TILE := 16
var MAP_W := 176
var MAP_H := 128
var WORLD_SIZE := Vector2(MAP_W * TILE, MAP_H * TILE)
const ACTOR_SCALE := 1.0
const DATA_MAP := "res://data/world_map.tmj"
const DATA_OBJECTS := "res://data/objects.json"
const DATA_MASKS := "res://data/masks.json"
const DATA_META := "res://data/world_meta.json"
const ATLAS_PATH := "res://assets/tileset/Tiled.png"
const SPRITE_DIR := "res://assets/sprites/"
const FIRE_PATH := "res://assets/tileset/Tiled_animation_32px.png"
const CHARACTER_FRAMES = preload("res://scripts/character_frames.gd")
const UI_ATLAS_PATH := "res://data/ui_atlas.json"

var map_data: Dictionary
var object_data: Dictionary
var mask_data: Dictionary
var world_meta: Dictionary
var walk_mask: Array
var plateau_mask: Array
var cliff_mask: Array
var vine_zones: Array[Rect2] = []
var object_blockers: Array[Rect2] = []
var blockers_by_sector: Dictionary = {}
var texture_cache: Dictionary = {}
var world_root: Node2D
var object_layer: Node2D
var atlas: Texture2D
var campfire_atlas: Texture2D
var ui_atlas_data: Dictionary
var ui_sheets: Dictionary = {}
var character_frames: Dictionary = {}
var creator_name_field: LineEdit
var screen_mode := "world"
var selected_gender := "male"
var character_name := ""
var inventory_page := 0
var equipment_page := 0
var mouse_pos := Vector2.ZERO
var settings_drag := ""
var ui_msg := ""
var ui_msg_time := 0.0
var selected_recipe_index := 0
var craft_station := "smithing"
var player := {"pos": Vector2.ZERO, "face": Vector2.DOWN, "anim": "Idle", "time": 0.0, "hp": 100.0, "attack": 0.0, "hurt": 0.0, "dead": 0.0, "dying": false, "on_plateau": false, "climbing": false}
var mobs: Array[Dictionary] = []
var props: Array[Dictionary] = []
var campfires: Array[Dictionary] = []
var camera_pos := Vector2.ZERO
var joy_origin := Vector2.ZERO
var joy_point := Vector2.ZERO
var attack_center := Vector2.ZERO
var attack_rect := Rect2()
var joy_active := false
var elapsed := 0.0
var note := "Explore the realm"
var note_time := 3.0

func _ready() -> void:
	map_data = _read_json(DATA_MAP)
	object_data = _read_json(DATA_OBJECTS)
	mask_data = _read_json(DATA_MASKS)
	world_meta = _read_json(DATA_META)
	MAP_W = int(map_data.get("width", 272))
	MAP_H = int(map_data.get("height", 200))
	WORLD_SIZE = Vector2(MAP_W * TILE, MAP_H * TILE)
	ui_atlas_data = _read_json(UI_ATLAS_PATH)
	_load_settings()
	character_frames["male"] = CHARACTER_FRAMES.build("male")
	character_frames["female"] = CHARACTER_FRAMES.build("female")
	walk_mask = mask_data.masks.walkable
	plateau_mask = mask_data.masks.plateau_top
	cliff_mask = mask_data.masks.cliff_face_blocked
	atlas = load(ATLAS_PATH)
	campfire_atlas = load(FIRE_PATH)
	var start: Array = world_meta.player_start_tile
	player.pos = Vector2(start[0] * TILE + TILE * 0.5, start[1] * TILE + TILE * 0.5)
	if GameState.created:
		selected_gender = str(GameState.character.get("gender", "male"))
		character_name = str(GameState.character.get("name", ""))
	else:
		screen_mode = "creator"
	camera_pos = player.pos
	_build_world()
	_build_props_and_actors()
	_sync_actor_sprites()
	_create_creator_name_field()
	_update_ui_layout()
	Input.use_accumulated_input = false
	queue_redraw()

func _read_json(path: String) -> Dictionary:
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}

func _create_creator_name_field() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 10
	add_child(layer)
	creator_name_field = LineEdit.new()
	creator_name_field.max_length = 16
	creator_name_field.placeholder_text = "Type a name..."
	creator_name_field.add_theme_color_override("font_color", Color(0.97, 0.88, 0.69))
	creator_name_field.add_theme_color_override("font_placeholder_color", Color(0.72, 0.62, 0.48, 0.8))
	creator_name_field.add_theme_color_override("caret_color", Color(1.0, 0.84, 0.48))
	creator_name_field.add_theme_font_size_override("font_size", 16)
	var transparent := StyleBoxFlat.new()
	transparent.bg_color = Color(0, 0, 0, 0)
	creator_name_field.add_theme_stylebox_override("normal", transparent)
	creator_name_field.add_theme_stylebox_override("focus", transparent)
	creator_name_field.text = character_name
	creator_name_field.text_changed.connect(func(value: String): character_name = value)
	creator_name_field.text_submitted.connect(func(_value: String): if screen_mode == "creator": _finish_character_creation())
	layer.add_child(creator_name_field)
	if screen_mode == "creator": creator_name_field.call_deferred("grab_focus")

func _build_world() -> void:
	world_root = Node2D.new()
	world_root.z_index = -100
	add_child(world_root)
	world_root.position = -camera_pos + get_viewport_rect().size * 0.5
	var tile_set := TileSet.new()
	tile_set.tile_size = Vector2i(TILE, TILE)
	var atlas_source := TileSetAtlasSource.new()
	atlas_source.texture = atlas
	atlas_source.texture_region_size = Vector2i(TILE, TILE)
	var used: Dictionary = {}
	for map_layer: Dictionary in map_data.layers:
		for gid_value in map_layer.data:
			var gid := int(gid_value)
			if gid > 0: used[gid] = true
	for gid_value in used.keys():
		var gid := int(gid_value)
		atlas_source.create_tile(Vector2i((gid - 1) % 39, int((gid - 1) / 39)))
	tile_set.add_source(atlas_source, 0)
	for layer_index in range(map_data.layers.size()):
		var source_layer: Dictionary = map_data.layers[layer_index]
		var tile_layer := TileMapLayer.new()
		tile_layer.name = source_layer.name
		tile_layer.tile_set = tile_set
		tile_layer.z_index = layer_index
		world_root.add_child(tile_layer)
		var data: Array = source_layer.data
		for index in range(data.size()):
			var gid := int(data[index])
			if gid == 0: continue
			var atlas_cell := Vector2i((gid - 1) % 39, int((gid - 1) / 39))
			tile_layer.set_cell(Vector2i(index % MAP_W, int(index / MAP_W)), 0, atlas_cell)
	object_layer = Node2D.new()
	object_layer.name = "WorldObjects"
	object_layer.y_sort_enabled = true
	object_layer.z_index = 10
	world_root.add_child(object_layer)

func _build_props_and_actors() -> void:
	var player_sprite := AnimatedSprite2D.new()
	player_sprite.sprite_frames = character_frames[selected_gender]
	player_sprite.animation = "unarmed_idle_down"
	player_sprite.offset = Vector2(0, -14)
	player_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	player_sprite.play()
	object_layer.add_child(player_sprite)
	player["sprite"] = player_sprite
	for object: Dictionary in object_data.objects:
		var category: String = object.category
		var pos := Vector2(object.x, object.y)
		if category == "climbable_vine":
			var vine_size: Array = object.size
			vine_zones.append(Rect2(pos.x - float(vine_size[0]) * 0.5 - 10.0, pos.y - float(vine_size[1]) - 10.0, float(vine_size[0]) + 20.0, float(vine_size[1]) + 50.0))
		if category in ["wildlife", "enemy_goblin", "npc_traveler", "npc_guard"]:
			var character_id := _character_for_object(object)
			if character_id > 0 or category == "npc_traveler":
				_add_mob(character_id, pos, category == "enemy_goblin", category in ["npc_traveler", "npc_guard"], object)
			continue
		var node := Node2D.new()
		node.position = pos
		node.name = "%s_%d" % [object.type, object.id]
		var sprite := Sprite2D.new()
		sprite.centered = false
		sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
		var texture_path: String = "res://" + object.sprite
		sprite.texture = _cached_texture(texture_path)
		var size: Array = object.size
		sprite.offset = Vector2(-float(size[0]) * 0.5, -float(size[1]))
		sprite.flip_h = object.flip_h
		if category == "campfire":
			sprite.texture = campfire_atlas
			sprite.region_enabled = true
			sprite.region_rect = Rect2(0, 32, 32, 32)
			sprite.offset = Vector2(-16, -30)
			sprite.scale = Vector2(0.65, 0.65)
		node.add_child(sprite)
		if object.has("collider"):
			var collider: Dictionary = object.collider
			var rect := Rect2(pos.x - float(collider.w) * 0.5, pos.y - float(collider.h), float(collider.w), float(collider.h))
			_register_blocker(rect)
		if category == "climbable_vine": node.add_to_group("climbable_vine")
		object_layer.add_child(node)
		var prop := object.duplicate()
		prop["pos"] = pos
		prop["sprite_node"] = sprite
		prop["opened"] = category == "chest" and GameState.opened_chests.has(int(object.id))
		if prop["opened"]: sprite.texture = _cached_texture(_chest_open_path(int(object.id)))
		props.append(prop)
		if category == "campfire": campfires.append(prop)

func _character_for_object(object: Dictionary) -> int:
	match object.type:
		"hero_a": return 1
		"hero_b": return 2
		"slime": return 3
		"crab": return 4
		"boar": return 5
		"fox": return 6
		"goblin_a": return 7
		"shield_guard": return 8
		"goblin_b": return 9
	return 0

func _cached_texture(path: String) -> Texture2D:
	if not texture_cache.has(path): texture_cache[path] = load(path)
	return texture_cache[path]

func _register_blocker(rect: Rect2) -> void:
	object_blockers.append(rect)
	var first := Vector2i(int(floor(rect.position.x / 64.0)), int(floor(rect.position.y / 64.0)))
	var last := Vector2i(int(floor(rect.end.x / 64.0)), int(floor(rect.end.y / 64.0)))
	for y in range(first.y, last.y + 1):
		for x in range(first.x, last.x + 1):
			var key := Vector2i(x, y)
			if not blockers_by_sector.has(key): blockers_by_sector[key] = []
			blockers_by_sector[key].append(rect)

func _add_mob(character_id: int, pos: Vector2, hostile: bool, npc: bool, source: Dictionary) -> void:
	var actor := {"id": character_id, "pos": pos, "home": pos, "face": Vector2.DOWN, "anim": "Idle", "time": randf() * 5.0, "hostile": hostile, "npc": npc, "hp": 2 if hostile else 1, "hurt": 0.0, "dead": 0.0, "attack": 0.0, "wander": randf_range(1.0, 3.0), "source": source}
	mobs.append(actor)
	var sprite := AnimatedSprite2D.new()
	if source.category == "npc_traveler":
		var gender := str(source.get("npc", {}).get("gender", "male"))
		sprite.sprite_frames = character_frames[gender]
		sprite.animation = "unarmed_idle_down"
		sprite.offset = Vector2(0, -14)
	else:
		sprite.sprite_frames = _creature_frames(character_id)
		sprite.animation = "idle"
		sprite.offset = Vector2(0, -14)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	sprite.play()
	object_layer.add_child(sprite)
	actor["sprite"] = sprite

func _creature_frames(character_id: int) -> SpriteFrames:
	var frames := SpriteFrames.new()
	frames.remove_animation("default")
	var base := "res://assets/creatures/Character_%d/" % character_id
	for state in ["Idle", "Walk", "Attack", "Hart", "Dead"]:
		var path: String = base + str(state) + ".png"
		if not ResourceLoader.exists(path):
			if state in ["Attack", "Hart"]: continue
			path = base + ("Idle.png" if state == "Dead" else "Walk.png")
		var sheet := load(path) as Texture2D
		if sheet == null: continue
		var animation: String = str(state).to_lower()
		frames.add_animation(animation)
		frames.set_animation_loop(animation, state in ["Idle", "Walk"])
		frames.set_animation_speed(animation, 8.0 if state == "Idle" else 11.0)
		for i in range(maxi(1, sheet.get_width() / 32)):
			var cell := AtlasTexture.new()
			cell.atlas = sheet
			cell.region = Rect2(i * 32, 0, 32, 32)
			frames.add_frame(animation, cell)
	return frames

func _process(delta: float) -> void:
	_update_ui_layout()
	ui_msg_time = maxf(0.0, ui_msg_time - delta)
	if screen_mode != "world":
		queue_redraw()
		return
	elapsed += delta
	note_time = maxf(0.0, note_time - delta)
	player.time += delta
	player.attack = maxf(0.0, player.attack - delta)
	player.hurt = maxf(0.0, player.hurt - delta)
	if player.hp <= 0:
		if not player.dying:
			player.dying = true
			player.dead = 2.6
		else:
			player.dead -= delta
			if player.dead <= 0.0:
				player.hp = 100.0
				player.dying = false
				var start: Array = world_meta.player_start_tile
				player.pos = Vector2(start[0] * TILE + TILE * 0.5, start[1] * TILE + TILE * 0.5)
	else:
		var move := _movement_vector()
		var moving := move.length() > 0.12
		var climbing := false
		var running := false
		if moving:
			move = move.normalized()
			climbing = _near_climbable_vine(player.pos) and absf(move.y) > absf(move.x)
			if climbing: move = Vector2(0, signf(move.y))
			player.face = move
			running = Input.is_key_pressed(KEY_SHIFT) and GameState.stamina > 0.0 and not climbing
			var move_speed := 36.0 if climbing else (120.0 if running else 78.0)
			_move_actor(player, move, move_speed, delta, true)
		player.climbing = climbing
		if running: GameState.stamina = maxf(0.0, GameState.stamina - 15.0 * delta)
		else: GameState.stamina = minf(GameState.max_stamina, GameState.stamina + 12.0 * delta)
		player.anim = ("Run" if running else "Walk") if moving else "Idle"
		var regen: Dictionary = GameState.data.get("stats", {}).get("regen_per_s", {})
		player.hp = minf(GameState.max_hp, player.hp + float(regen.get("hp", 0.0)) * delta)
		GameState.mp = minf(GameState.max_mp, GameState.mp + float(regen.get("mp", 0.0)) * delta)
	for actor: Dictionary in mobs: _update_mob(actor, delta)
	_sync_actor_sprites()
	for prop: Dictionary in campfires:
		var camp_sprite: Sprite2D = prop.sprite_node
		camp_sprite.region_rect = Rect2((int(elapsed * 8.0) % 5) * 32, 32, 32, 32)
	var view_size := get_viewport_rect().size
	var desired := Vector2(clampf(player.pos.x, view_size.x * 0.5, WORLD_SIZE.x - view_size.x * 0.5), clampf(player.pos.y, view_size.y * 0.5, WORLD_SIZE.y - view_size.y * 0.5))
	camera_pos = camera_pos.lerp(desired, 1.0 - exp(-delta * 4.5)).round()
	world_root.position = -camera_pos + view_size * 0.5
	queue_redraw()

func _movement_vector() -> Vector2:
	var v := Vector2.ZERO
	if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT): v.x -= 1
	if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT): v.x += 1
	if Input.is_key_pressed(KEY_W) or Input.is_key_pressed(KEY_UP): v.y -= 1
	if Input.is_key_pressed(KEY_S) or Input.is_key_pressed(KEY_DOWN): v.y += 1
	if joy_active: v += (joy_point - joy_origin).limit_length(44.0) / 44.0
	return v.limit_length(1.0)

func _update_ui_layout() -> void:
	var view_size := get_viewport_rect().size
	if creator_name_field != null:
		var creator_origin := (view_size - Vector2(240, 504)) * 0.5
		creator_name_field.position = creator_origin + Vector2(30, 191)
		creator_name_field.size = Vector2(180, 40)
		creator_name_field.visible = screen_mode == "creator"
	joy_origin = Vector2(96, view_size.y - 98)
	if not joy_active: joy_point = joy_origin
	attack_center = Vector2(view_size.x - 96, view_size.y - 98)
	attack_rect = Rect2(attack_center - Vector2(54, 54), Vector2(108, 108))

func _move_actor(actor: Dictionary, direction: Vector2, speed: float, delta: float, is_player := false) -> void:
	var step := direction * speed * delta
	for axis in [Vector2(step.x, 0), Vector2(0, step.y)]:
		if axis == Vector2.ZERO: continue
		var target: Vector2 = actor.pos + axis
		if _terrain_allows(target, actor.get("on_plateau", false), is_player) and not _hits_object(target):
			actor.pos = target

func _terrain_allows(pos: Vector2, on_plateau: bool, is_player := false) -> bool:
	if pos.x < 8 or pos.y < 8 or pos.x >= WORLD_SIZE.x - 8 or pos.y >= WORLD_SIZE.y - 8: return false
	var tx := int(pos.x / TILE)
	var ty := int(pos.y / TILE)
	var at_vine := _near_climbable_vine(pos)
	var is_cliff: bool = cliff_mask[ty][tx] == 1
	var is_walkable: bool = walk_mask[ty][tx] == 1
	var is_plateau: bool = plateau_mask[ty][tx] == 1
	# Once on a plateau, keep its cliff rim solid. Only a vine corridor may
	# transition back to lower ground, and that same corridor is walkable both ways.
	if is_player and on_plateau:
		if is_plateau and not is_cliff: return true
		if at_vine:
			if is_walkable: player.on_plateau = false
			return true
		return false
	if is_cliff: return at_vine
	if is_walkable: return true
	if is_plateau and at_vine:
		if is_player: player.on_plateau = true
		return true
	if at_vine: return true
	return false

func _near_climbable_vine(pos: Vector2) -> bool:
	for zone in vine_zones:
		if zone.has_point(pos): return true
	return false

func _hits_object(pos: Vector2) -> bool:
	var sector := Vector2i(int(pos.x / 64.0), int(pos.y / 64.0))
	for y in range(sector.y - 1, sector.y + 2):
		for x in range(sector.x - 1, sector.x + 2):
			for rect: Rect2 in blockers_by_sector.get(Vector2i(x, y), []):
				if rect.grow(3.0).has_point(pos): return true
	return false

func _update_mob(actor: Dictionary, delta: float) -> void:
	actor.time += delta
	actor.hurt = maxf(0.0, actor.hurt - delta)
	actor.attack = maxf(0.0, actor.attack - delta)
	if actor.hp <= 0:
		actor.anim = "Dead"
		return
	var to_player: Vector2 = player.pos - actor.pos
	var distance := to_player.length()
	if actor.hostile and distance < 230.0 and distance > 34.0:
		var direction := to_player.normalized()
		actor.face = direction
		_move_actor(actor, direction, 42.0, delta)
		actor.anim = "Walk"
	elif actor.hostile and distance < 40.0 and actor.attack <= 0.0 and actor.hurt <= 0.0:
		actor.attack = 1.1
		actor.anim = "Attack"
		if player.hurt <= 0.0 and player.hp > 0:
			player.hp -= 1
			player.hurt = 0.7
	else:
		actor.wander -= delta
		if actor.wander <= 0:
			actor.wander = randf_range(1.2, 3.2)
			actor.wander_dir = Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized()
		var wander_dir: Vector2 = actor.get("wander_dir", Vector2.ZERO)
		if not actor.npc and wander_dir.length() > 0.1 and actor.wander > 0.4:
			actor.face = wander_dir
			_move_actor(actor, wander_dir, 16.0, delta)
			actor.anim = "Walk"
		else:
			actor.anim = "Idle"

func _sync_actor_sprites() -> void:
	var actors: Array = [player]
	actors.append_array(mobs)
	for actor in actors:
		var sprite: AnimatedSprite2D = actor.sprite
		var animation := "idle"
		if actor == player:
			var facing := _facing_name(actor.face)
			var weapon := str(GameState.equipment.get("weapon", "")) != ""
			var prefix := "sword_" if weapon else "unarmed_"
			var motion := "idle" if actor.anim == "Idle" else ("run" if actor.anim == "Run" else "walk")
			if actor.get("dying", false): motion = "death"
			elif actor.get("hurt", 0.0) > 0.0: motion = "hurt"
			elif actor.get("attack", 0.0) > 0.0: motion = "attack"
			if motion == "attack" and not weapon: motion = "hurt"
			if motion == "run" and not sprite.sprite_frames.has_animation(prefix + "run_" + facing): motion = "walk"
			animation = prefix + motion + "_" + facing
			if sprite.animation != animation: sprite.play(animation)
			sprite.speed_scale = 0.5 if actor.get("climbing", false) else 1.0
		else:
			if actor.get("hp", 1) <= 0: animation = "dead"
			elif actor.get("hurt", 0.0) > 0.0: animation = "hart" if sprite.sprite_frames.has_animation("hart") else "idle"
			elif actor.get("attack", 0.0) > 0.0: animation = "attack" if sprite.sprite_frames.has_animation("attack") else "idle"
			elif actor.anim == "Walk": animation = "walk"
			if actor.source.category == "npc_traveler":
				var motion_name := "walk" if animation == "walk" else "idle"
				animation = "unarmed_%s_%s" % [motion_name, _facing_name(actor.face)]
			if sprite.sprite_frames.has_animation(animation) and sprite.animation != animation:
				sprite.play(animation)
		sprite.position = actor.pos
		sprite.scale = Vector2.ONE
		sprite.flip_h = false
		if actor.has("source") and actor.source.category != "npc_traveler":
			sprite.flip_h = actor.face.x < -0.05

func _facing_name(face: Vector2) -> String:
	if absf(face.x) > absf(face.y): return "right" if face.x >= 0.0 else "left"
	return "down" if face.y >= 0.0 else "up"

func _attack() -> void:
	if player.hp <= 0 or player.attack > 0.0: return
	var cost := float(GameState.data.get("attack_stamina_cost", 0))
	if GameState.stamina < cost:
		_set_note("Too tired to attack"); return
	GameState.stamina -= cost
	player.attack = 1.1
	var nearest: Dictionary = {}
	var best := 68.0
	for actor in mobs:
		if actor.hostile and actor.hp > 0:
			var distance: float = actor.pos.distance_to(player.pos)
			if distance < best:
				best = distance
				nearest = actor
	if not nearest.is_empty():
		nearest.hp -= 1
		nearest.hurt = 0.4
		_set_note("A clean strike")

func _interact() -> void:
	var closest: Dictionary = {}
	var best := 55.0
	for prop in props:
		if prop.category == "chest" and not prop.opened:
			var distance: float = prop.pos.distance_to(player.pos)
			if distance < best:
				best = distance
				closest = prop
	if closest.is_empty():
		_set_note("Follow the trails to explore")
		return
	var loot := _roll_chest_loot()
	if loot.is_empty():
		_set_note("Inventory full"); return
	closest.opened = true
	GameState.opened_chests.append(int(closest.id))
	closest.sprite_node.texture = _cached_texture(_chest_open_path(int(closest.id)))
	GameState.save_game()
	_set_note(loot)

func _chest_open_path(chest_id: int) -> String:
	return SPRITE_DIR + ("chest_open_a.png" if chest_id % 2 == 0 else "chest_open_b.png")

## 1-3 rolls from materials/consumables (data.loot.chests). Returns a short note, or "" if nothing fit.
func _roll_chest_loot() -> String:
	var pool: Array = []
	for it: Dictionary in GameState.data.items:
		if it.get("type", "") in ["material", "consumable"]: pool.append(it)
	var found: Array[String] = []
	for _roll in range(randi_range(1, 3)):
		var picked: Dictionary = pool[randi() % pool.size()]
		var qty := randi_range(1, 2)
		if _add_inventory(str(picked.id), qty): found.append("%s x%d" % [picked.name, qty])
	if found.is_empty(): return ""
	var text := "Found " + ", ".join(found)
	return text if text.length() <= 44 else text.substr(0, 43) + "…"

func _set_note(value: String) -> void:
	note = value
	note_time = 2.5
	ui_msg = value
	ui_msg_time = 2.5

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if screen_mode == "creator":
			if event.keycode == KEY_ENTER or event.keycode == KEY_KP_ENTER: _finish_character_creation()
			queue_redraw()
			return
		if event.keycode == KEY_ESCAPE:
			if screen_mode == "settings": _close_settings(false)
			else: screen_mode = "world" if screen_mode != "world" else "pause"
			queue_redraw(); return
		if screen_mode != "world":
			if screen_mode == "settings": return
			if event.keycode == KEY_I: screen_mode = "world" if screen_mode == "inventory" else "inventory"
			elif event.keycode == KEY_P: screen_mode = "world" if screen_mode == "equipment" else "equipment"
			elif event.keycode == KEY_C: screen_mode = "world" if screen_mode == "craft" else "craft"
			queue_redraw(); return
		if event.keycode == KEY_SPACE: _attack()
		elif event.keycode == KEY_E: _interact()
		elif event.keycode == KEY_I: screen_mode = "inventory"
		elif event.keycode == KEY_P: screen_mode = "equipment"
		elif event.keycode == KEY_C: screen_mode = "craft"
		elif event.keycode >= KEY_1 and event.keycode <= KEY_9: _activate_inventory_slot(event.keycode - KEY_1)
		elif event.keycode == KEY_0: _activate_inventory_slot(9)
		queue_redraw()
	if event is InputEventScreenTouch:
		if event.pressed:
			if screen_mode == "creator": _handle_ui_press(event.position); return
			if screen_mode != "world": _handle_ui_press(event.position); return
			if _handle_hud_press(event.position): return
			if event.position.distance_to(joy_origin) < 95.0:
				joy_active = true
				joy_point = event.position
			elif attack_rect.has_point(event.position): _attack()
			else: _interact()
		else:
			joy_active = false
			joy_point = joy_origin
			settings_drag = ""
	if event is InputEventScreenDrag:
		if joy_active: joy_point = event.position
		elif settings_drag != "" and screen_mode == "settings": _drag_slider(_to_local(event.position)); queue_redraw()
	if event is InputEventMouseButton:
		if event.pressed:
			if screen_mode == "creator": _handle_ui_press(event.position); return
			if screen_mode != "world": _handle_ui_press(event.position); return
			if _handle_hud_press(event.position): return
			if event.position.distance_to(joy_origin) < 95.0:
				joy_active = true
				joy_point = event.position
			elif attack_rect.has_point(event.position): _attack()
			else: _interact()
		else:
			joy_active = false
			joy_point = joy_origin
			settings_drag = ""
	if event is InputEventMouseMotion:
		mouse_pos = event.position
		if joy_active: joy_point = event.position
		elif settings_drag != "" and screen_mode == "settings": _drag_slider(_to_local(event.position))
		if screen_mode != "world": queue_redraw()

func _handle_hud_press(pos: Vector2) -> bool:
	var w := get_viewport_rect().size.x
	if Rect2(w - 154, 18, 42, 34).has_point(pos): screen_mode = "inventory"
	elif Rect2(w - 104, 18, 42, 34).has_point(pos): screen_mode = "equipment"
	elif Rect2(w - 54, 18, 42, 34).has_point(pos): screen_mode = "pause"
	elif Rect2((w - 336.0) * 0.5, get_viewport_rect().size.y - 62.0, 336, 42).has_point(pos):
		var hotbar_slot := int(floor((pos.x - (w - 336.0) * 0.5 - 12.0) / 32.0))
		if hotbar_slot >= 0 and hotbar_slot < 10: _activate_inventory_slot(hotbar_slot)
	else: return false
	queue_redraw()
	return true

func _handle_ui_press(pos: Vector2) -> void:
	mouse_pos = pos
	var viewport := get_viewport_rect().size
	if screen_mode == "creator":
		var origin := (viewport - Vector2(240, 504)) * 0.5
		if Rect2(origin + Vector2(124, 245), Vector2(104, 48)).has_point(pos): selected_gender = "female"
		elif Rect2(origin + Vector2(12, 245), Vector2(104, 48)).has_point(pos): selected_gender = "male"
		elif Rect2(origin + Vector2(55, 318), Vector2(130, 44)).has_point(pos): _finish_character_creation()
		queue_redraw(); return
	if screen_mode == "pause":
		var origin := (viewport - Vector2(240, 504)) * 0.5
		if Rect2(origin + Vector2(204, 6), Vector2(30, 28)).has_point(pos):
			screen_mode = "world"
		else:
			for i in range(7):
				if not Rect2(origin + Vector2(36, 36 + i * 68), Vector2(168, 36)).has_point(pos): continue
				match i:
					0: screen_mode = "world"
					1: screen_mode = "settings"
					2: screen_mode = "inventory"
					3: screen_mode = "equipment"
					4: screen_mode = "craft"
					5: screen_mode = "shop"
					6: GameState.save_game(); get_tree().quit()
				break
		queue_redraw(); return
	if not ui_atlas_data.panels.has(_panel_key()): return
	var local := _to_local(pos)
	match screen_mode:
		"inventory": _press_inventory(local)
		"equipment": _press_equipment(local)
		"craft": _press_craft(local)
		"shop": _press_shop(local)
		"settings": _press_settings(local)
	queue_redraw()

func _press_inventory(local: Vector2) -> void:
	var grid: Dictionary = ui_atlas_data.panels.inventory.slots
	if Rect2(83, 1, 14, 13).has_point(local): screen_mode = "world"; return
	if Rect2(0, 38, 14, 16).has_point(local): inventory_page = (inventory_page + 2) % 3; return
	if Rect2(84, 38, 14, 16).has_point(local): inventory_page = (inventory_page + 1) % 3; return
	for i in range(20):
		var rect := Rect2(float(grid.origin[0]) + (i % 5) * float(grid.pitch), float(grid.origin[1]) + int(i / 5) * float(grid.pitch), float(grid.slot_size), float(grid.slot_size))
		if rect.has_point(local): _activate_inventory_slot(inventory_page * 20 + i); return

func _press_equipment(local: Vector2) -> void:
	var panel: Dictionary = ui_atlas_data.panels.equipment
	if Rect2(132, 1, 14, 13).has_point(local): screen_mode = "world"; return
	if Rect2(64, 38, 10, 18).has_point(local): equipment_page = (equipment_page + 3) % 4; return
	if Rect2(133, 38, 12, 18).has_point(local): equipment_page = (equipment_page + 1) % 4; return
	for slot_name in panel.equip_slots.keys():
		var r: Array = panel.equip_slots[slot_name]
		if Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])).has_point(local): _unequip_slot(str(slot_name)); return
	var grid: Dictionary = panel.inventory_grid
	for i in range(16):
		var rect := Rect2(float(grid.origin[0]) + (i % 4) * float(grid.pitch), float(grid.origin[1]) + int(i / 4) * float(grid.pitch), float(grid.slot_size), float(grid.slot_size))
		if rect.has_point(local): _activate_inventory_slot(equipment_page * 16 + i); return

func _press_craft(local: Vector2) -> void:
	if Rect2(118, 1, 13, 13).has_point(local): screen_mode = "world"; return
	var tabs := {"smithing": Rect2(8, 10, 17, 19), "alchemy": Rect2(26, 10, 15, 19), "tailoring": Rect2(41, 10, 15, 19)}
	for station in tabs.keys():
		if tabs[station].has_point(local):
			if craft_station != station: craft_station = station; selected_recipe_index = 0
			return
	if Rect2(75, 68, 43, 14).has_point(local): _craft_selected_recipe(); return
	var recipes := _craft_recipes()
	for i in range(mini(recipes.size(), 15)):
		if Rect2(10.0 + (i % 3) * 16.0, 33.0 + int(i / 3) * 16.0, 14, 14).has_point(local): selected_recipe_index = i; return

func _press_shop(local: Vector2) -> void:
	var panel: Dictionary = ui_atlas_data.panels.shop
	if Rect2(100, 1, 14, 13).has_point(local): screen_mode = "world"; return
	for i in range(mini(6, GameState.data.shops[0].stock.size())):
		var r: Array = panel.buy_buttons[i]
		if Rect2(float(r[0]), float(r[1]), float(r[2]), float(r[3])).has_point(local): _buy_shop_item(i); return

func _press_settings(local: Vector2) -> void:
	if Rect2(84, 1, 13, 13).has_point(local): _close_settings(false); return
	if Rect2(29, 113, 39, 13).has_point(local): _close_settings(true); return
	if Rect2(29, 131, 39, 13).has_point(local): _close_settings(false); return
	if Rect2(8, 70, 70, 15).has_point(local): _toggle_fullscreen(); return
	if Rect2(8, 28, 82, 16).has_point(local): settings_drag = "master_volume"; _drag_slider(local)
	elif Rect2(8, 50, 82, 16).has_point(local): settings_drag = "music_volume"; _drag_slider(local)

func _drag_slider(local: Vector2) -> void:
	if settings_drag == "": return
	GameState.data.settings[settings_drag] = clampf((local.x - 11.0) / 76.0, 0.0, 1.0)
	_apply_audio_settings()

func _toggle_fullscreen() -> void:
	var on := DisplayServer.window_get_mode() != DisplayServer.WINDOW_MODE_FULLSCREEN
	DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN if on else DisplayServer.WINDOW_MODE_WINDOWED)
	GameState.data.settings["fullscreen"] = on

func _apply_audio_settings() -> void:
	var s: Dictionary = GameState.data.settings
	AudioServer.set_bus_volume_db(0, linear_to_db(maxf(float(s.get("master_volume", 0.8)), 0.0001)))
	var music_bus := AudioServer.get_bus_index("Music")
	if music_bus >= 0: AudioServer.set_bus_volume_db(music_bus, linear_to_db(maxf(float(s.get("music_volume", 0.6)), 0.0001)))

var settings_defaults := {}

func _load_settings() -> void:
	if settings_defaults.is_empty():
		settings_defaults = {"master_volume": float(GameState.data.settings.get("master_volume", 0.8)), "music_volume": float(GameState.data.settings.get("music_volume", 0.6))}
	GameState.data.settings["master_volume"] = settings_defaults.master_volume
	GameState.data.settings["music_volume"] = settings_defaults.music_volume
	var cfg := ConfigFile.new()
	if cfg.load("user://settings.cfg") == OK:
		GameState.data.settings["master_volume"] = clampf(float(cfg.get_value("audio", "master_volume", settings_defaults.master_volume)), 0.0, 1.0)
		GameState.data.settings["music_volume"] = clampf(float(cfg.get_value("audio", "music_volume", settings_defaults.music_volume)), 0.0, 1.0)
	_apply_audio_settings()

## SAVE persists; DECLINE (or Esc / X) reverts to the last saved values.
func _close_settings(save: bool) -> void:
	settings_drag = ""
	if save:
		var cfg := ConfigFile.new()
		cfg.set_value("audio", "master_volume", _settings_value("master_volume"))
		cfg.set_value("audio", "music_volume", _settings_value("music_volume"))
		cfg.save("user://settings.cfg")
		_set_note("Settings saved")
	else:
		_load_settings()
	screen_mode = "world"

func _activate_inventory_slot(index: int) -> void:
	if index < 0 or index >= GameState.inventory.size(): return
	var stack = GameState.inventory[index]
	if stack == null: return
	var item := GameState.item(str(stack.id))
	if item.get("type", "") == "consumable":
		var effect: Dictionary = item.get("effect", {})
		GameState.hp = minf(GameState.max_hp, GameState.hp + float(effect.get("hp", 0)))
		GameState.mp = minf(GameState.max_mp, GameState.mp + float(effect.get("mp", 0)))
		GameState.stamina = minf(GameState.max_stamina, GameState.stamina + float(effect.get("stamina", 0)))
		player.hp = minf(100.0, player.hp + float(effect.get("hp", 0)))
		stack.qty -= 1
		if stack.qty <= 0: GameState.inventory[index] = null
	elif item.has("slot"):
		var slot_key := str(item.slot)
		var previous := str(GameState.equipment.get(slot_key, ""))
		if int(stack.qty) > 1:
			if previous != "" and not _add_inventory(previous, 1):
				_set_note("Inventory full"); return
			stack.qty -= 1
		else:
			GameState.inventory[index] = {"id": previous, "qty": 1} if previous != "" else null   # swap, don't delete
		GameState.equipment[slot_key] = str(stack.id)
	GameState.inventory_changed.emit(); GameState.equipment_changed.emit(); GameState.save_game()

func _unequip_slot(slot_name: String) -> void:
	var item_id := str(GameState.equipment.get(slot_name, ""))
	if item_id.is_empty(): return
	for i in range(GameState.inventory.size()):
		if GameState.inventory[i] == null:
			GameState.inventory[i] = {"id": item_id, "qty": 1}
			GameState.equipment.erase(slot_name)
			GameState.inventory_changed.emit(); GameState.equipment_changed.emit(); GameState.save_game()
			return

func _craft_selected_recipe() -> void:
	var recipes: Array = []
	for recipe: Dictionary in GameState.data.recipes:
		if recipe.get("station", "smithing") == craft_station: recipes.append(recipe)
	if recipes.is_empty(): return
	var recipe: Dictionary = recipes[selected_recipe_index % recipes.size()]
	if not GameState.can_craft(recipe):
		_set_note("Missing materials"); return
	var backup: Array = GameState.inventory.duplicate(true)
	for ing: Dictionary in recipe.ingredients:
		var remain := int(ing.qty)
		for i in range(GameState.inventory.size()):
			var stack = GameState.inventory[i]
			if stack != null and stack.id == ing.item:
				var take := mini(remain, int(stack.qty)); stack.qty -= take; remain -= take
				if stack.qty <= 0: GameState.inventory[i] = null
				if remain <= 0: break
	if not _add_inventory(str(recipe.output.item), int(recipe.output.qty)):
		GameState.inventory = backup
		_set_note("Inventory full")
		return
	_set_note("Crafted " + str(GameState.item(str(recipe.output.item)).get("name", "item")))
	GameState.inventory_changed.emit(); GameState.save_game()

func _buy_shop_item(index: int) -> void:
	var stock: Dictionary = GameState.data.shops[0].stock[index]
	if GameState.coins < int(stock.price):
		_set_note("Not enough coins"); return
	if _add_inventory(str(stock.item), 1):
		GameState.coins -= int(stock.price); GameState.save_game()
		_set_note("Bought " + str(GameState.item(str(stock.item)).get("name", "item")))
	else:
		_set_note("Inventory full")

func _add_inventory(item_id: String, quantity: int) -> bool:
	var max_stack := maxi(1, int(GameState.item(item_id).get("stack", 99)))
	var room := 0
	for stack in GameState.inventory:
		if stack == null: room += max_stack
		elif stack.id == item_id: room += maxi(0, max_stack - int(stack.qty))
	if room < quantity: return false
	var remaining := quantity
	for stack in GameState.inventory:
		if remaining <= 0: break
		if stack != null and stack.id == item_id and int(stack.qty) < max_stack:
			var add := mini(remaining, max_stack - int(stack.qty))
			stack.qty = int(stack.qty) + add; remaining -= add
	for i in range(GameState.inventory.size()):
		if remaining <= 0: break
		if GameState.inventory[i] == null:
			var add := mini(remaining, max_stack)
			GameState.inventory[i] = {"id": item_id, "qty": add}; remaining -= add
	GameState.inventory_changed.emit(); GameState.save_game()
	return true

func _finish_character_creation() -> void:
	if creator_name_field != null: character_name = creator_name_field.text
	var cleaned := ""
	for ch in character_name:   # allowed: letters, digits, space, - and '
		if ch.to_upper() != ch.to_lower() or ch.is_valid_int() or ch in " -'": cleaned += ch
	character_name = cleaned.strip_edges().substr(0, 16)
	if character_name.is_empty(): character_name = "Wayfarer"
	if creator_name_field != null: creator_name_field.release_focus()
	GameState.create_character(character_name, selected_gender)
	GameState.equipment["weapon"] = "iron_sword"
	GameState.inventory[0] = {"id": "health_potion", "qty": 5}
	GameState.coins = 100
	GameState.inventory_changed.emit()
	GameState.save_game()
	var sprite: AnimatedSprite2D = player.sprite
	sprite.sprite_frames = character_frames[selected_gender]
	screen_mode = "world"
	_set_note("Welcome to the Great Forest")
	queue_redraw()

func _draw() -> void:
	_draw_touch_controls()
	_draw_hud()
	_draw_overlay()

func _draw_touch_controls() -> void:
	var view_size := get_viewport_rect().size
	if screen_mode != "world": return
	draw_circle(joy_origin, 47, Color(0.04, 0.08, 0.1, 0.35))
	draw_circle(joy_origin, 34, Color(0.66, 0.78, 0.70, 0.23))
	var knob := joy_point if joy_active else joy_origin
	draw_circle(knob, 16, Color(0.9, 0.91, 0.75, 0.68))
	draw_circle(attack_center, 42, Color(0.12, 0.08, 0.11, 0.55))
	_draw_piece("Icons", [0, 288, 16, 16], Rect2(attack_center - Vector2(20, 20), Vector2(40, 40)))
	var font := ThemeDB.fallback_font
	if note_time > 0:
		draw_rect(Rect2(view_size.x * 0.5 - 260, 22, 520, 48), Color(0.07, 0.12, 0.11, 0.78))
		draw_string(font, Vector2(view_size.x * 0.5 - 250, 53), note, HORIZONTAL_ALIGNMENT_CENTER, 500, 19, Color(0.94, 0.92, 0.75))
	var labels := ["I", "P", "II"]
	for i in range(3):
		var box := Rect2(view_size.x - 154 + i * 50, 18, 42, 32)
		draw_rect(box, Color(0.13, 0.1, 0.08, 0.85), true)
		draw_string(font, Vector2(box.position.x, box.position.y + 23), labels[i], HORIZONTAL_ALIGNMENT_CENTER, box.size.x, 18, Color(0.94, 0.82, 0.57))

func _ui_sheet(name: String) -> Texture2D:
	if not ui_sheets.has(name): ui_sheets[name] = load("res://assets/ui/%s.png" % name)
	return ui_sheets[name]

func _draw_piece(sheet: String, source: Array, dest: Rect2, tint: Color = Color.WHITE) -> void:
	draw_texture_rect_region(_ui_sheet(sheet), dest, Rect2(float(source[0]), float(source[1]), float(source[2]), float(source[3])), tint)

## Draws an icon at its NATIVE aspect ratio, centred in `slot` (icon boxes range from 8x8 to 19x19,
## so stretching each one to a square slot, as before, squashed most of them).
func _icon_in(id: int, slot: Rect2, max_scale: float, tint: Color = Color.WHITE) -> void:
	var boxes: Array = ui_atlas_data.icons.boxes
	if id < 0 or id >= boxes.size(): return
	var box: Array = boxes[id]
	var bw := float(box[2]); var bh := float(box[3])
	var k := minf(minf(slot.size.x / bw, slot.size.y / bh), max_scale)
	var size := Vector2(bw, bh) * k
	var rect := Rect2((slot.position + (slot.size - size) * 0.5).round(), size.round())
	draw_texture_rect_region(_ui_sheet("Icons"), rect, Rect2(float(box[0]), float(box[1]), bw, bh), tint)

func _draw_hud() -> void:
	if screen_mode == "creator": return
	var scale_ui := 2.0
	var origin := Vector2(18, 16)
	var hud: Dictionary = ui_atlas_data.hud
	var font := ThemeDB.fallback_font
	_draw_piece(hud.sheet, hud.frame_empty, Rect2(origin, Vector2(84, 30) * scale_ui))
	var gender := str(GameState.character.get("gender", selected_gender))
	# Must be cached: a texture load()ed inside _draw is freed before the renderer uses it (white box).
	var portrait: Texture2D = _cached_texture("res://assets/portraits/portrait_%s.png" % gender)
	draw_texture_rect(portrait, Rect2(origin + Vector2(6, 4) * scale_ui, Vector2(24, 24) * scale_ui), false)
	var shown_name := character_name if character_name != "" else str(GameState.character.get("name", "Wayfarer"))
	var name_pos := origin + Vector2(10, 30 * scale_ui + 18)
	draw_string_outline(font, name_pos, shown_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, 4, Color(0.1, 0.06, 0.03, 0.95))
	draw_string(font, name_pos, shown_name, HORIZONTAL_ALIGNMENT_LEFT, -1, 16, Color(0.98, 0.9, 0.7))
	var ratios := {"hp": clampf(player.hp / maxf(GameState.max_hp, 1.0), 0.0, 1.0), "mp": GameState.mp / maxf(GameState.max_mp, 1.0), "stamina": GameState.stamina / maxf(GameState.max_stamina, 1.0)}
	for key in ["hp", "mp", "stamina"]:
		var bar: Dictionary = hud.bars[key]
		var width := int(float(bar.size[0]) * float(ratios[key]))
		if width > 0:
			var source := [int(hud.bars_filled[0]) + int(bar.pos[0]), int(hud.bars_filled[1]) + int(bar.pos[1]), width, int(bar.size[1])]
			var target := Rect2(origin + Vector2(bar.pos[0], bar.pos[1]) * scale_ui, Vector2(width, bar.size[1]) * scale_ui)
			_draw_piece(hud.sheet, source, target)
	var hotbar: Dictionary = ui_atlas_data.hotbar
	var panel := Vector2((get_viewport_rect().size.x - 168.0 * scale_ui) * 0.5, get_viewport_rect().size.y - 62.0)
	_draw_piece(hotbar.sheet, hotbar.rect, Rect2(panel, Vector2(168, 21) * scale_ui))
	for i in range(10):
		var slot_rect := Rect2(panel + Vector2((6 + i * 16 + 1) * scale_ui, 5 * scale_ui), Vector2(12, 12) * scale_ui)
		var stack = GameState.inventory[i] if i < GameState.inventory.size() else null
		if stack != null:
			var hotbar_item := GameState.item(str(stack.id))
			if not hotbar_item.is_empty():
				_icon_in(int(hotbar_item.get("icon", 0)), slot_rect, scale_ui)
				if int(stack.qty) > 1: _outlined(font, slot_rect.end + Vector2(1, 0), str(stack.qty), HORIZONTAL_ALIGNMENT_RIGHT, -22, 11, Color.WHITE)
		_outlined(font, slot_rect.position + Vector2(1, 9), str((i + 1) % 10), HORIZONTAL_ALIGNMENT_LEFT, -1, 9, Color(1.0, 0.92, 0.7, 0.9))

## Outlined text. A negative `width` means "right-align so the text ends at pos.x".
func _outlined(font: Font, pos: Vector2, text: String, align: int, width: float, size: int, color: Color) -> void:
	var p := pos
	var w := -1.0
	if width < 0.0:
		w = -width
		p.x -= w
	draw_string_outline(font, p, text, align, w, size, maxi(2, int(size * 0.3)), Color(0.1, 0.06, 0.03, 0.95))
	draw_string(font, p, text, align, w, size, color)

# ───────────────────────── panel layout (single source of truth for drawing AND clicking) ─────────────────────────
const INK := Color(0.23, 0.14, 0.07)
const INK_SOFT := Color(0.42, 0.28, 0.15)
const CREAM := Color(0.98, 0.9, 0.7)
const GOOD := Color(0.13, 0.42, 0.17)
const BAD := Color(0.65, 0.14, 0.1)
var panel_origin_px := Vector2.ZERO
var panel_scale := 4.0
var hover_lines: Array = []

func _panel_key() -> String:
	return "craft_" + craft_station if screen_mode == "craft" else screen_mode

func _panel_rect() -> Array:
	var data: Dictionary = ui_atlas_data.panels[_panel_key()]
	return data.blank_rect if screen_mode == "settings" else data.rect

func _compute_panel_scale() -> float:
	var r := _panel_rect()
	var v := get_viewport_rect().size
	return clampf(floorf(minf((v.x - 60.0) / float(r[2]), (v.y - 110.0) / float(r[3]))), 2.0, 6.0)

func _compute_panel_origin(s: float) -> Vector2:
	var r := _panel_rect()
	return ((get_viewport_rect().size - Vector2(float(r[2]), float(r[3])) * s) * 0.5).round()

func _to_local(pos: Vector2) -> Vector2:
	var s := _compute_panel_scale()
	return (pos - _compute_panel_origin(s)) / s

func _ur(x: float, y: float, w: float, h: float) -> Rect2:
	return Rect2(panel_origin_px + Vector2(x, y) * panel_scale, Vector2(w, h) * panel_scale)

func _icon(id: int, slot: Rect2, tint: Color = Color.WHITE) -> void:
	_icon_in(id, slot, panel_scale, tint)

## Text positioned in panel units. Alignment CENTER/RIGHT needs width_u > 0 (region starting at pos.x).
func _text(pos: Vector2, text: String, size_u: float, color: Color, align: int = HORIZONTAL_ALIGNMENT_LEFT, width_u: float = -1.0, outline: bool = false) -> void:
	var font := ThemeDB.fallback_font
	var fs := maxi(8, int(round(size_u * panel_scale)))
	var p := panel_origin_px + pos * panel_scale
	var w := width_u * panel_scale if width_u > 0.0 else -1.0
	if outline: draw_string_outline(font, p, text, align, w, fs, maxi(2, int(panel_scale * 0.7)), Color(0.12, 0.07, 0.04, 0.95))
	draw_string(font, p, text, align, w, fs, color)

func _text_fit(pos: Vector2, text: String, size_u: float, color: Color, width_u: float) -> void:
	var font := ThemeDB.fallback_font
	var s := size_u
	while s > 3.0 and font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(8, int(round(s * panel_scale)))).x > width_u * panel_scale: s -= 0.2
	_text(pos, text, s, color, HORIZONTAL_ALIGNMENT_CENTER, width_u)

func _qty_label(slot: Rect2, text: String, color: Color = Color.WHITE) -> void:
	var font := ThemeDB.fallback_font
	var fs := maxi(9, int(round(5.0 * panel_scale)))
	_outlined(font, slot.end + Vector2(-2, -2), text, HORIZONTAL_ALIGNMENT_RIGHT, -maxf(slot.size.x, 90.0), fs, color)

func _item_lines(item_id: String) -> Array:
	var item := GameState.item(item_id)
	if item.is_empty(): return []
	var lines: Array = [str(item.get("name", item_id))]
	var stats: Dictionary = item.get("stats", {})
	for key in stats.keys(): lines.append("%s +%d" % [str(key).capitalize(), int(stats[key])])
	var effect: Dictionary = item.get("effect", {})
	var parts: Array[String] = []
	if effect.has("hp"): parts.append("%d HP" % int(effect.hp))
	if effect.has("mp"): parts.append("%d MP" % int(effect.mp))
	if effect.has("stamina"): parts.append("%d stamina" % int(effect.stamina))
	if not parts.is_empty(): lines.append("Restores " + ", ".join(parts))
	if item.has("slot"): lines.append("Equips to: " + str(item.slot))
	lines.append("Value: %d" % int(item.get("value", 0)))
	return lines

func _draw_tooltip() -> void:
	if hover_lines.is_empty(): return
	var font := ThemeDB.fallback_font
	var fs := 17
	var w := 0.0
	for line in hover_lines: w = maxf(w, font.get_string_size(str(line), HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x)
	var size := Vector2(w + 24.0, hover_lines.size() * 24.0 + 14.0)
	var v := get_viewport_rect().size
	var pos := Vector2(minf(mouse_pos.x + 20.0, v.x - size.x - 8.0), minf(mouse_pos.y + 20.0, v.y - size.y - 8.0))
	draw_rect(Rect2(pos - Vector2(2, 2), size + Vector2(4, 4)), Color(0.45, 0.3, 0.14, 0.98))
	draw_rect(Rect2(pos, size), Color(0.1, 0.07, 0.05, 0.96))
	for i in range(hover_lines.size()):
		draw_string(font, pos + Vector2(12, 26 + i * 24), str(hover_lines[i]), HORIZONTAL_ALIGNMENT_LEFT, -1, fs, CREAM if i == 0 else Color(0.82, 0.72, 0.52))

func _draw_hint(text: String) -> void:
	var v := get_viewport_rect().size
	var y := panel_origin_px.y - 16.0
	var shown := ui_msg if ui_msg_time > 0.0 else text
	var font := ThemeDB.fallback_font
	draw_string_outline(font, Vector2(0, y), shown, HORIZONTAL_ALIGNMENT_CENTER, v.x, 18, 5, Color(0.05, 0.03, 0.02, 0.95))
	draw_string(font, Vector2(0, y), shown, HORIZONTAL_ALIGNMENT_CENTER, v.x, 18, CREAM if ui_msg_time <= 0.0 else Color(1.0, 0.88, 0.45))

func _draw_creator(viewport: Vector2) -> void:
	var panel := Vector2(240, 504)
	var origin := (viewport - panel) * 0.5
	_draw_piece("Main_menu", [96, 4, 80, 168], Rect2(origin, panel))
	var font := ThemeDB.fallback_font
	draw_string(font, origin + Vector2(15, 47), "EMBERFALL", HORIZONTAL_ALIGNMENT_CENTER, 210, 26, Color(0.55, 0.22, 0.06))
	draw_string(font, origin + Vector2(15, 69), "Create your wayfarer", HORIZONTAL_ALIGNMENT_CENTER, 210, 14, INK_SOFT)
	var preview: Texture2D = character_frames[selected_gender].get_frame_texture("unarmed_idle_down", 0)
	draw_texture_rect(preview, Rect2(origin + Vector2(56, 64), Vector2(128, 128)), false)
	draw_rect(Rect2(origin + Vector2(24, 190), Vector2(192, 42)), Color(0.24, 0.16, 0.1, 0.95), true)
	draw_rect(Rect2(origin + Vector2(12, 245), Vector2(104, 48)), Color(0.45, 0.32, 0.17) if selected_gender == "male" else Color(0.16, 0.23, 0.18), true)
	draw_rect(Rect2(origin + Vector2(124, 245), Vector2(104, 48)), Color(0.45, 0.32, 0.17) if selected_gender == "female" else Color(0.16, 0.23, 0.18), true)
	draw_string(font, origin + Vector2(19, 274), "MALE", HORIZONTAL_ALIGNMENT_CENTER, 90, 15, Color(0.98, 0.88, 0.65))
	draw_string(font, origin + Vector2(131, 274), "FEMALE", HORIZONTAL_ALIGNMENT_CENTER, 90, 15, Color(0.98, 0.88, 0.65))
	_draw_piece("Buttons", ui_atlas_data.buttons.create[0], Rect2(origin + Vector2(55, 318), Vector2(130, 44)))
	draw_string(font, origin + Vector2(15, 395), "Type a name, pick a wayfarer,", HORIZONTAL_ALIGNMENT_CENTER, 210, 14, INK_SOFT)
	draw_string(font, origin + Vector2(15, 415), "then press CREATE or Enter", HORIZONTAL_ALIGNMENT_CENTER, 210, 14, INK_SOFT)

func _draw_pause(viewport: Vector2) -> void:
	var size := Vector2(240, 504)
	var origin := (viewport - size) * 0.5
	_draw_piece("Main_menu", [96, 4, 80, 168], Rect2(origin, size))
	var buttons := ["menu_resume", "menu_settings", "menu_inventory", "menu_equipment", "menu_craft", "menu_shop", "menu_quit"]
	for i in range(buttons.size()):
		var rect := Rect2(origin + Vector2(36, 36 + i * 68), Vector2(168, 36))
		var state := 2 if rect.has_point(mouse_pos) else 0   # hover art
		_draw_piece("Buttons", ui_atlas_data.buttons[buttons[i]][mini(state, ui_atlas_data.buttons[buttons[i]].size() - 1)], rect)
	var font := ThemeDB.fallback_font
	var shown := ui_msg if ui_msg_time > 0.0 else "Esc to resume"
	draw_string_outline(font, Vector2(0, origin.y - 14), shown, HORIZONTAL_ALIGNMENT_CENTER, viewport.x, 18, 5, Color(0.05, 0.03, 0.02, 0.95))
	draw_string(font, Vector2(0, origin.y - 14), shown, HORIZONTAL_ALIGNMENT_CENTER, viewport.x, 18, CREAM)

func _draw_overlay() -> void:
	hover_lines = []
	if screen_mode == "world": return
	var viewport := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, viewport), Color(0.025, 0.05, 0.045, 0.78), true)
	if screen_mode == "creator": _draw_creator(viewport); return
	if screen_mode == "pause": _draw_pause(viewport); return
	if not ui_atlas_data.panels.has(_panel_key()): return
	var rect := _panel_rect()
	panel_scale = _compute_panel_scale()
	panel_origin_px = _compute_panel_origin(panel_scale)
	var panel_data: Dictionary = ui_atlas_data.panels[_panel_key()]
	_draw_piece(panel_data.sheet, rect, Rect2(panel_origin_px, Vector2(float(rect[2]), float(rect[3])) * panel_scale))
	match screen_mode:
		"inventory": _draw_inventory_contents()
		"equipment": _draw_equipment_contents()
		"craft": _draw_craft_contents()
		"shop": _draw_shop_contents()
		"settings": _draw_settings_contents()
	_draw_tooltip()

func _hover_item(slot_rect: Rect2, item_id: String) -> void:
	if slot_rect.has_point(mouse_pos) and hover_lines.is_empty(): hover_lines = _item_lines(item_id)

func _draw_inventory_contents() -> void:
	var panel: Dictionary = ui_atlas_data.panels.inventory
	var grid: Dictionary = panel.slots
	for i in range(20):
		var x := float(grid.origin[0]) + (i % 5) * float(grid.pitch)
		var y := float(grid.origin[1]) + int(i / 5) * float(grid.pitch)
		var slot := inventory_page * 20 + i
		if slot >= GameState.inventory.size(): continue
		var stack = GameState.inventory[slot]
		if stack == null: continue
		var item := GameState.item(str(stack.id))
		if item.is_empty(): continue
		var cell := _ur(x, y, 14, 14)
		_icon(int(item.icon), cell)
		if int(stack.qty) > 1: _qty_label(cell, str(int(stack.qty)))
		_hover_item(cell, str(stack.id))
	for currency: Dictionary in panel.currency:
		var pos: Array = currency.pos
		_icon(int(currency.icon), _ur(float(pos[0]), float(pos[1]), 12, 12))
		var amount := GameState.coins if currency.id == "coin" else GameState.gems
		_text(Vector2(float(pos[0]) + 14.0, float(pos[1]) + 9.5), str(amount), 7.0, INK)
	_draw_hint("Page %d/3 (arrows)   |   Click an item to use or equip it   |   I / Esc: close" % (inventory_page + 1))

func _equipment_totals() -> Dictionary:
	var totals := {"attack": 0, "defense": 0}
	for slot_name in GameState.equipment.keys():
		var stats: Dictionary = GameState.item(str(GameState.equipment[slot_name])).get("stats", {})
		for key in stats.keys(): totals[key] = int(totals.get(key, 0)) + int(stats[key])
	return totals

func _draw_equipment_contents() -> void:
	var panel: Dictionary = ui_atlas_data.panels.equipment
	var grid: Dictionary = panel.inventory_grid
	for i in range(16):
		var index := equipment_page * 16 + i
		if index >= GameState.inventory.size(): continue
		var stack = GameState.inventory[index]
		if stack == null: continue
		var item := GameState.item(str(stack.id))
		if item.is_empty(): continue
		var cell := _ur(float(grid.origin[0]) + (i % 4) * float(grid.pitch), float(grid.origin[1]) + int(i / 4) * float(grid.pitch), 14, 14)
		_icon(int(item.get("icon", 0)), cell)
		if int(stack.qty) > 1: _qty_label(cell, str(int(stack.qty)))
		_hover_item(cell, str(stack.id))
	# the art already contains the ghost silhouettes, so only equipped gear is drawn
	for slot_name in panel.equip_slots.keys():
		var item_id := str(GameState.equipment.get(slot_name, ""))
		if item_id.is_empty(): continue
		var r: Array = panel.equip_slots[slot_name]
		var cell := _ur(float(r[0]), float(r[1]), float(r[2]), float(r[3]))
		_icon(int(GameState.item(item_id).get("icon", 0)), cell)
		_hover_item(cell, item_id)
	var totals := _equipment_totals()
	_draw_hint("Attack %d   Defense %d   |   Click gear to unequip, click a bag item to equip   |   Page %d/4" % [totals.attack, totals.defense, equipment_page + 1])

func _craft_recipes() -> Array:
	var list: Array = []
	for recipe: Dictionary in GameState.data.get("recipes", []):
		if recipe.get("station", "smithing") == craft_station: list.append(recipe)
	return list

func _draw_craft_contents() -> void:
	var common: Dictionary = ui_atlas_data.panels.craft_common
	var recipes := _craft_recipes()
	var dim := Color(1, 1, 1, 0.4)
	for i in range(mini(recipes.size(), 15)):
		var x := 10.0 + (i % 3) * 16.0
		var y := 33.0 + int(i / 3) * 16.0
		var recipe: Dictionary = recipes[i]
		var cell := _ur(x, y, 14, 14)
		_icon(int(GameState.item(str(recipe.output.item)).get("icon", 0)), cell, Color.WHITE if GameState.can_craft(recipe) else dim)
		if i == selected_recipe_index % maxi(1, recipes.size()):
			draw_rect(_ur(x - 1, y - 1, 16, 16), Color(1.0, 0.82, 0.25), false, maxf(2.0, panel_scale * 0.5))
		_hover_item(cell, str(recipe.output.item))
	if recipes.is_empty():
		_text(Vector2(133, 40), "No recipes here yet", 6.0, INK, HORIZONTAL_ALIGNMENT_LEFT)
		_draw_hint("Click a tab to switch workbench   |   C / Esc: close")
		return
	var selected: Dictionary = recipes[selected_recipe_index % recipes.size()]
	var out_item := GameState.item(str(selected.output.item))
	var can_make := GameState.can_craft(selected)
	# ingredient grid (3x3, 16 apart): icon + have/need
	var grid: Dictionary = common.ingredient_grid
	var lines: Array = []
	for j in range(mini(selected.ingredients.size(), 9)):
		var ing: Dictionary = selected.ingredients[j]
		var have := GameState.count(str(ing.item))
		var ok := have >= int(ing.qty)
		var cell := _ur(float(grid.origin[0]) + (j % 3) * float(grid.pitch), float(grid.origin[1]) + int(j / 3) * float(grid.pitch), 12, 12)
		_icon(int(GameState.item(str(ing.item)).get("icon", 0)), cell, Color.WHITE if ok else dim)
		_qty_label(cell, "%d/%d" % [have, int(ing.qty)], Color.WHITE if ok else Color(1.0, 0.55, 0.5))
		_hover_item(cell, str(ing.item))
		lines.append([str(GameState.item(str(ing.item)).get("name", ing.item)), int(ing.qty), have, ok])
	var out_cell := _ur(109, 91, 14, 14)
	_icon(int(out_item.get("icon", 0)), out_cell, Color.WHITE if can_make else dim)
	if int(selected.output.qty) > 1: _qty_label(out_cell, "x%d" % int(selected.output.qty))
	# the baked CREATE button is the "normal" state; overdraw only when it can't be used
	var create_rect := _ur(75, 68, 43, 14)
	if not can_make:
		_draw_piece("Buttons", ui_atlas_data.buttons.create[1], create_rect)
		draw_rect(create_rect, Color(0.1, 0.07, 0.04, 0.45))
	# right-hand page: name, stats, ingredient list, status
	_text(Vector2(134, 27), str(out_item.get("name", "Recipe")), 7.0, INK, HORIZONTAL_ALIGNMENT_LEFT, 54)
	var y := 36.0
	for line in _item_lines(str(selected.output.item)).slice(1):
		if str(line).begins_with("Value"): continue
		_text(Vector2(134, y), str(line), 5.4, INK_SOFT)
		y += 7.0
	y = maxf(y + 4.0, 52.0)
	_text(Vector2(134, y), "Needs", 5.8, INK)
	y += 8.0
	for line in lines:
		_text(Vector2(134, y), "%dx %s" % [line[1], line[0]], 5.4, GOOD if line[3] else BAD)
		y += 7.5
	_text(Vector2(134, 104), "Ready to craft" if can_make else "Missing materials", 5.8, GOOD if can_make else BAD)
	_draw_hint("Pick a recipe, then press CREATE   |   Tabs: workbench   |   C / Esc: close")

func _draw_shop_contents() -> void:
	var shop: Dictionary = GameState.data.shops[0]
	var panel: Dictionary = ui_atlas_data.panels.shop
	var font := ThemeDB.fallback_font
	for i in range(mini(6, shop.stock.size())):
		var stock: Dictionary = shop.stock[i]
		var item := GameState.item(str(stock.item))
		var slot: Array = panel.item_slots[i]
		var sx := float(slot[0]); var sy := float(slot[1])
		var cell := _ur(sx + 2, sy + 2, 15, 15)
		_icon(int(item.get("icon", 0)), cell)
		_hover_item(_ur(sx, sy, 19, 19), str(stock.item))
		_text_fit(Vector2(sx - 6, sy + 24), str(item.get("name", stock.item)), 4.8, INK, 31)
		var price := str(int(stock.price))
		var pw := font.get_string_size(price, HORIZONTAL_ALIGNMENT_LEFT, -1, int(round(5.6 * panel_scale))).x / panel_scale
		var start := sx + 9.5 - (7.0 + 1.5 + pw) * 0.5
		_icon(52, _ur(start, sy + 25.5, 7, 7))
		_text(Vector2(start + 8.5, sy + 31), price, 5.6, INK if GameState.coins >= int(stock.price) else BAD)
		var button: Array = panel.buy_buttons[i]
		var b_rect := _ur(float(button[0]), float(button[1]), float(button[2]), float(button[3]))
		if GameState.coins < int(stock.price):
			_draw_piece("Buttons", ui_atlas_data.buttons.buy[1], b_rect)
			draw_rect(b_rect, Color(0.1, 0.07, 0.04, 0.4))
	for currency: Dictionary in panel.currency:
		var pos: Array = currency.pos
		_icon(int(currency.icon), _ur(float(pos[0]), float(pos[1]), 12, 12))
		var amount := GameState.coins if currency.id == "coin" else GameState.gems
		_text(Vector2(float(pos[0]) + 14.0, float(pos[1]) + 9.5), str(amount), 7.0, INK)
	_draw_hint("Click BUY to purchase   |   Red price = not enough coins   |   Esc: close")

func _settings_value(key: String) -> float:
	return clampf(float(GameState.data.settings.get(key, 0.5)), 0.0, 1.0)

func _draw_settings_contents() -> void:
	_text(Vector2(0, 9.4), "SETTINGS", 8.0, INK, HORIZONTAL_ALIGNMENT_CENTER, 86)
	var rows := [["Master volume", "master_volume", 28.0], ["Music volume", "music_volume", 50.0]]
	for row in rows:
		var y: float = row[2]
		var v := _settings_value(row[1])
		_text(Vector2(10, y), row[0], 6.2, INK)
		_text(Vector2(10, y), "%d%%" % int(round(v * 100.0)), 6.2, INK_SOFT, HORIZONTAL_ALIGNMENT_RIGHT, 78)
		draw_rect(_ur(10, y + 3, 78, 9), Color(0.2, 0.11, 0.05))
		draw_rect(_ur(11, y + 4, 76, 7), Color(0.4, 0.27, 0.14))
		draw_rect(_ur(11, y + 4, 76.0 * v, 7), Color(0.32, 0.66, 0.4))
		draw_rect(_ur(10.0 + 76.0 * v - 1.0, y + 1.5, 3, 12), Color(0.98, 0.9, 0.7))
		draw_rect(_ur(10.0 + 76.0 * v - 1.0, y + 1.5, 3, 12), Color(0.2, 0.11, 0.05), false, maxf(1.0, panel_scale * 0.4))
	var fullscreen := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	_draw_piece("Buttons", ui_atlas_data.buttons.checkbox_green[0] if fullscreen else ui_atlas_data.buttons.checkbox_brown[0], _ur(10, 72, 11, 12))
	_text(Vector2(25, 81), "Fullscreen", 6.2, INK)
	_text(Vector2(10, 100), "Language: English", 6.0, INK_SOFT)
	_draw_piece("Buttons", ui_atlas_data.buttons.save[0], _ur(29, 113, 39, 13))
	_draw_piece("Buttons", ui_atlas_data.buttons.decline[0], _ur(29, 131, 39, 13))
	_draw_hint("Drag the sliders   |   SAVE keeps changes, DECLINE reverts   |   Esc: decline")
