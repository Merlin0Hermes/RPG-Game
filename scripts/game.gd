extends Node2D

const TILE := 16
const MAP_W := 176
const MAP_H := 128
const WORLD_SIZE := Vector2(MAP_W * TILE, MAP_H * TILE)
const ACTOR_SCALE := 1.0
const DATA_MAP := "res://data/world_map.tmj"
const DATA_OBJECTS := "res://data/objects.json"
const DATA_MASKS := "res://data/masks.json"
const DATA_META := "res://data/world_meta.json"
const ATLAS_PATH := "res://assets/tileset/Tiled.png"
const SPRITE_DIR := "res://assets/sprites/"
const CHAR_DIR := "res://assets/characters/Character_%d/"
const FIRE_PATH := "res://assets/craftpix/Tiled/Tiled_animation_32px.png"
const UI_PATH := "res://assets/craftpix/UI/UI.png"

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
var ui: Texture2D
var player := {"pos": Vector2.ZERO, "face": Vector2.DOWN, "anim": "Idle", "time": 0.0, "hp": 3, "attack": 0.0, "hurt": 0.0, "dead": 0.0, "dying": false, "on_plateau": false}
var mobs: Array[Dictionary] = []
var props: Array[Dictionary] = []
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
	walk_mask = mask_data.masks.walkable
	plateau_mask = mask_data.masks.plateau_top
	cliff_mask = mask_data.masks.cliff_face_blocked
	atlas = load(ATLAS_PATH)
	campfire_atlas = load(FIRE_PATH)
	ui = load(UI_PATH)
	var start: Array = world_meta.player_start_tile
	player.pos = Vector2(start[0] * TILE + TILE * 0.5, start[1] * TILE + TILE * 0.5)
	camera_pos = player.pos
	_build_world()
	_build_props_and_actors()
	_sync_actor_sprites()
	_update_ui_layout()
	Input.use_accumulated_input = false
	queue_redraw()

func _read_json(path: String) -> Dictionary:
	var value: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}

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
	var player_sprite := Sprite2D.new()
	player_sprite.centered = false
	player_sprite.offset = Vector2(-16, -32)
	player_sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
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
			if character_id > 0:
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
			var body := StaticBody2D.new()
			var shape := CollisionShape2D.new()
			var box := RectangleShape2D.new()
			box.size = Vector2(float(collider.w), float(collider.h))
			shape.shape = box
			shape.position = Vector2(0, -box.size.y * 0.5)
			body.add_child(shape)
			node.add_child(body)
		if category == "climbable_vine": node.add_to_group("climbable_vine")
		object_layer.add_child(node)
		var prop := object.duplicate()
		prop["pos"] = pos
		prop["sprite_node"] = sprite
		prop["opened"] = false
		props.append(prop)

func _character_for_object(object: Dictionary) -> int:
	match object.type:
		"crab": return 5
		"slime": return 4
		"boar": return 6
		"fox": return 7
		"goblin_a": return 8
		"goblin_b": return 9
		"hero_a": return 2
		"hero_b": return 3
		"shield_guard": return 2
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
	var sprite := Sprite2D.new()
	sprite.centered = false
	sprite.offset = Vector2(-16, -32)
	sprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	object_layer.add_child(sprite)
	actor["sprite"] = sprite

func _process(delta: float) -> void:
	_update_ui_layout()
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
				player.hp = 3
				player.dying = false
				var start: Array = world_meta.player_start_tile
				player.pos = Vector2(start[0] * TILE + TILE * 0.5, start[1] * TILE + TILE * 0.5)
	else:
		var move := _movement_vector()
		if move.length() > 0.12:
			move = move.normalized()
			player.face = move
			_move_actor(player, move, 100.0, delta, true)
		player.anim = "Walk" if move.length() > 0.12 else "Idle"
	for actor: Dictionary in mobs: _update_mob(actor, delta)
	_sync_actor_sprites()
	for prop: Dictionary in props:
		if prop.category == "campfire":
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
		var sprite: Sprite2D = actor.sprite
		var id := 1 if actor == player else int(actor.id)
		var state: String = actor.anim
		if actor.get("dying", false) or actor.get("hp", 1) <= 0: state = "Dead"
		elif actor.get("hurt", 0.0) > 0.0: state = "Hart"
		elif actor.get("attack", 0.0) > 0.0:
			state = "Attack_1" if id in [1, 2] else "Attack"
		var path := CHAR_DIR % id + state + ".png"
		if not ResourceLoader.exists(path): path = CHAR_DIR % id + "Idle.png"
		var texture := _cached_texture(path)
		if sprite.texture != texture: sprite.texture = texture
		sprite.region_enabled = true
		var count := maxi(1, texture.get_width() / 32)
		var fps := 6.0 if state == "Idle" else 9.0
		if state.begins_with("Attack"): fps = 12.0
		elif state == "Dead": fps = 5.0
		elif state == "Hart": fps = 10.0
		var frame := mini(count - 1, int(actor.time * fps) % count)
		if state == "Dead": frame = mini(count - 1, int(actor.time * fps))
		sprite.region_rect = Rect2(frame * 32, 0, 32, 32)
		sprite.position = actor.pos
		sprite.scale = Vector2(ACTOR_SCALE, ACTOR_SCALE)
		sprite.flip_h = actor.face.x < -0.15

func _attack() -> void:
	if player.hp <= 0: return
	player.attack = 0.55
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
	closest.opened = true
	var open_path := SPRITE_DIR + ("chest_open_a.png" if int(closest.id) % 2 == 0 else "chest_open_b.png")
	closest.sprite_node.texture = _cached_texture(open_path)
	_set_note("Chest opened")

func _set_note(value: String) -> void:
	note = value
	note_time = 2.5

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_SPACE: _attack()
		elif event.keycode == KEY_E: _interact()
	if event is InputEventScreenTouch:
		if event.pressed:
			if event.position.distance_to(joy_origin) < 95.0:
				joy_active = true
				joy_point = event.position
			elif attack_rect.has_point(event.position): _attack()
			else: _interact()
		else:
			joy_active = false
			joy_point = joy_origin
	if event is InputEventScreenDrag and joy_active: joy_point = event.position
	if event is InputEventMouseButton:
		if event.pressed:
			if event.position.distance_to(joy_origin) < 95.0:
				joy_active = true
				joy_point = event.position
			elif attack_rect.has_point(event.position): _attack()
			else: _interact()
		else:
			joy_active = false
			joy_point = joy_origin
	if event is InputEventMouseMotion and joy_active: joy_point = event.position

func _draw() -> void:
	_draw_touch_controls()

func _draw_touch_controls() -> void:
	var view_size := get_viewport_rect().size
	draw_circle(joy_origin, 47, Color(0.04, 0.08, 0.1, 0.35))
	draw_circle(joy_origin, 34, Color(0.66, 0.78, 0.70, 0.23))
	var knob := joy_point if joy_active else joy_origin
	draw_circle(knob, 16, Color(0.9, 0.91, 0.75, 0.68))
	draw_circle(attack_center, 42, Color(0.12, 0.08, 0.11, 0.55))
	draw_texture_rect_region(ui, Rect2(attack_center - Vector2(20, 20), Vector2(40, 40)), Rect2(32, 0, 16, 16))
	if note_time > 0:
		draw_rect(Rect2(view_size.x * 0.5 - 260, 22, 520, 48), Color(0.07, 0.12, 0.11, 0.78))
		draw_string(ThemeDB.fallback_font, Vector2(view_size.x * 0.5, 53), note, HORIZONTAL_ALIGNMENT_CENTER, 500, 19, Color(0.94, 0.92, 0.75))
	if player.hp > 0:
		draw_string(ThemeDB.fallback_font, Vector2(24, 38), "♥".repeat(player.hp), HORIZONTAL_ALIGNMENT_LEFT, -1, 24, Color(1.0, 0.49, 0.37))
