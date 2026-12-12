extends Node2D
## Builds the world: TileSet + one TileMapLayer per depth, y-sorted objects with colliders, animated props,
## terrain blockers from masks, climbable vines, NPC travellers using the new character sheets.
const TILE := 16
const ATLAS_COLS := 39
var meta: Dictionary
var walkable: Array = []

func _ready() -> void:
	meta = _j("res://data/world_meta.json")
	_build_tiles(_j("res://data/world_map.tmj"))
	_build_collision(_j("res://data/masks.json"))
	_build_objects(_j("res://data/objects.json"))

func _j(p: String) -> Dictionary:
	return JSON.parse_string(FileAccess.get_file_as_string(p))

func _build_tiles(map: Dictionary) -> void:
	var ts := TileSet.new(); ts.tile_size = Vector2i(TILE, TILE)
	var src := TileSetAtlasSource.new(); src.texture = load("res://assets/tileset/Tiled.png"); src.texture_region_size = Vector2i(TILE, TILE)
	var used := {}
	for layer in map["layers"]:
		for gid in layer["data"]:
			if int(gid) > 0: used[int(gid)] = true
	for gid in used.keys():
		src.create_tile(Vector2i((gid - 1) % ATLAS_COLS, (gid - 1) / ATLAS_COLS))
	ts.add_source(src, 0)
	var w: int = map["width"]
	for layer in map["layers"]:
		var tml := TileMapLayer.new(); tml.name = layer["name"]; tml.tile_set = ts
		var data: Array = layer["data"]
		for i in data.size():
			var gid := int(data[i])
			if gid > 0: tml.set_cell(Vector2i(i % w, i / w), 0, Vector2i((gid - 1) % ATLAS_COLS, (gid - 1) / ATLAS_COLS))
		add_child(tml)

func _build_collision(m: Dictionary) -> void:
	walkable = m["masks"]["walkable"]
	var body := StaticBody2D.new(); body.name = "TerrainBlockers"; add_child(body)
	var h: int = m["height"]; var w: int = m["width"]
	for y in h:
		var x := 0
		while x < w:
			if walkable[y][x] == 0:
				var x0 := x
				while x < w and walkable[y][x] == 0: x += 1
				var cs := CollisionShape2D.new(); var rs := RectangleShape2D.new()
				rs.size = Vector2((x - x0) * TILE, TILE); cs.shape = rs
				cs.position = Vector2(x0 * TILE + rs.size.x / 2, y * TILE + TILE / 2); body.add_child(cs)
			else:
				x += 1

func _build_objects(o: Dictionary) -> void:
	var layer := Node2D.new(); layer.name = "Objects"; layer.y_sort_enabled = true; add_child(layer)
	for ob in o["objects"]:
		var node := Node2D.new(); node.position = Vector2(ob["x"], ob["y"]); node.name = "%s_%d" % [ob["type"], ob["id"]]
		var cat: String = ob["category"]
		if cat == "npc_traveler":
			var a := AnimatedSprite2D.new(); a.sprite_frames = CharacterFrames.build(ob["npc"]["gender"]); a.offset = Vector2(0, -14)
			a.play("unarmed_idle_down"); node.add_child(a)
		elif cat == "campfire":
			node.add_child(_campfire(ob["type"] == "campfire_pot"))
		else:
			var spr := Sprite2D.new(); spr.texture = load("res://" + ob["sprite"]); spr.centered = false
			spr.offset = Vector2(-ob["size"][0] / 2.0, -ob["size"][1]); spr.flip_h = ob["flip_h"]; node.add_child(spr)
		if ob.has("collider"):
			var body := StaticBody2D.new(); var cs := CollisionShape2D.new(); var rs := RectangleShape2D.new()
			rs.size = Vector2(ob["collider"]["w"], ob["collider"]["h"]); cs.shape = rs; cs.position = Vector2(0, -rs.size.y / 2)
			body.add_child(cs); node.add_child(body)
		node.add_to_group(cat)
		if ob.has("interactable"): node.set_meta("interactable", ob["interactable"])
		if ob.has("climb"):
			var area := Area2D.new(); var cs2 := CollisionShape2D.new(); var r2 := RectangleShape2D.new()
			r2.size = Vector2(12, ob["size"][1]); cs2.shape = r2; cs2.position = Vector2(0, -ob["size"][1] / 2.0); area.add_child(cs2)
			area.set_meta("climb", ob["climb"]); area.body_entered.connect(func(b): if b.has_method("hurt"): b.on_vine = area)
			area.body_exited.connect(func(b): if b.has_method("hurt") and b.on_vine == area: b.on_vine = null)
			node.add_child(area)
		layer.add_child(node)

func _campfire(pot: bool) -> AnimatedSprite2D:
	var tex: Texture2D = load("res://assets/tileset/Tiled_animation_32px.png")
	var sf := SpriteFrames.new(); sf.remove_animation("default"); sf.add_animation("burn"); sf.set_animation_speed("burn", 8.0)
	var first := 10 if pot else 5
	for i in 5:
		var at := AtlasTexture.new(); at.atlas = tex
		at.region = Rect2(((first + i) % 5) * 32, ((first + i) / 5) * 32, 32, 32); sf.add_frame("burn", at)
	var a := AnimatedSprite2D.new(); a.sprite_frames = sf; a.offset = Vector2(0, -16); a.play("burn"); return a
