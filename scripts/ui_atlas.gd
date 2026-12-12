class_name UIAtlas
extends RefCounted
## Helper over data/ui_atlas.json. All UI art lives in res://assets/ui/<Sheet>.png
static var _atlas: Dictionary
static var _sheets := {}

static func atlas() -> Dictionary:
	if _atlas.is_empty():
		_atlas = JSON.parse_string(FileAccess.get_file_as_string("res://data/ui_atlas.json"))
	return _atlas

static func region(sheet: String, r: Array) -> AtlasTexture:
	if not _sheets.has(sheet):
		_sheets[sheet] = load("res://assets/ui/%s.png" % sheet)
	var at := AtlasTexture.new()
	at.atlas = _sheets[sheet]
	at.region = Rect2(r[0], r[1], r[2], r[3])
	return at

static func panel(name: String) -> AtlasTexture:
	var p: Dictionary = atlas()["panels"][name]
	return region(p["sheet"], p["rect"])

static func icon(i: int) -> AtlasTexture:       # i = icon id from ui_atlas.icons.boxes
	return region("Icons", atlas()["icons"]["boxes"][i])

static func button_state(name: String, state: int) -> AtlasTexture:   # 0 normal 1 pressed 2 hover 3 focus
	var b: Array = atlas()["buttons"][name]
	return region("Buttons", b[state])

## Creates N slot Controls (Button/TextureRect) for a grid described in the atlas, positioned in panel-local px.
static func slot_rects(grid: Dictionary) -> Array:
	var out := []
	for r in grid["rows"]:
		for c in grid["cols"]:
			out.append(Rect2(grid["origin"][0] + c * grid["pitch"], grid["origin"][1] + r * grid["pitch"], grid["slot_size"], grid["slot_size"]))
	return out
