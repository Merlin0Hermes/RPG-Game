extends Node
## Autoload "GameState". Source of truth: data/game_data.json. Emit signals for UI.
signal stats_changed
signal inventory_changed
signal equipment_changed
signal character_created

var data: Dictionary
var character := {"name": "", "gender": "male"}
var created := false
var hp := 100.0; var mp := 50.0; var stamina := 100.0
var max_hp := 100.0; var max_mp := 50.0; var max_stamina := 100.0
var bonus_speed := 0.0
var coins := 0; var gems := 0
var inventory: Array = []              # [{id, qty}] 60 slots (nullable)
var equipment := {}                    # slot -> item id
var opened_chests: Array = []          # object ids of chests already looted
const SAVE_PATH := "user://save.json"
const INVENTORY_SIZE := 60

func _ready() -> void:
	data = JSON.parse_string(FileAccess.get_file_as_string("res://data/game_data.json"))
	inventory.resize(INVENTORY_SIZE)
	load_game()

func item(id: String) -> Dictionary:
	for it in data["items"]:
		if it["id"] == id: return it
	return {}

func can_craft(recipe: Dictionary) -> bool:
	for ing in recipe["ingredients"]:
		if count(ing["item"]) < ing["qty"]: return false
	return true

func count(id: String) -> int:
	var n := 0
	for s in inventory:
		if s != null and s["id"] == id: n += s["qty"]
	return n

func create_character(name: String, gender: String) -> void:
	character = {"name": name.strip_edges(), "gender": gender}; created = true
	save_game(); character_created.emit()

func save_game() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f == null:
		push_warning("Could not write save: %s" % error_string(FileAccess.get_open_error()))
		return
	f.store_string(JSON.stringify({"version": 1, "character": character, "created": created, "inventory": inventory, "equipment": equipment, "coins": coins, "gems": gems, "opened_chests": opened_chests}))

## Defensive load: JSON turns every number into a float (qty 5 would display as "5.0") and a
## damaged or older save must never crash the autoload, so each field is validated and coerced.
func load_game() -> void:
	if not FileAccess.file_exists(SAVE_PATH): return
	var d = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
	if not d is Dictionary:
		push_warning("Save file unreadable; starting fresh.")
		return
	var ch = d.get("character", {})
	if ch is Dictionary:
		var gender := str(ch.get("gender", "male"))
		character = {"name": str(ch.get("name", "")), "gender": gender if gender in ["male", "female"] else "male"}
	created = bool(d.get("created", false))
	inventory = []
	inventory.resize(INVENTORY_SIZE)
	var saved_inv = d.get("inventory", [])
	if saved_inv is Array:
		for i in mini(saved_inv.size(), INVENTORY_SIZE):
			var s = saved_inv[i]
			if s is Dictionary and s.has("id") and not item(str(s["id"])).is_empty() and int(s.get("qty", 1)) > 0:
				inventory[i] = {"id": str(s["id"]), "qty": int(s.get("qty", 1))}
	equipment = {}
	var saved_eq = d.get("equipment", {})
	if saved_eq is Dictionary:
		for slot in saved_eq.keys():
			if not item(str(saved_eq[slot])).is_empty(): equipment[str(slot)] = str(saved_eq[slot])
	coins = int(d.get("coins", 0)); gems = int(d.get("gems", 0))
	opened_chests = []
	var saved_chests = d.get("opened_chests", [])
	if saved_chests is Array:
		for c in saved_chests: opened_chests.append(int(c))
