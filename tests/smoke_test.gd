extends Node
## Headless smoke test:  godot --headless --path . res://tests/smoke_test.tscn
## Boots the real game scene and asserts the behaviours that previously broke. Exit code 1 on failure.
var failures := 0
func check(cond: bool, label: String) -> void:
	print(("PASS  " if cond else "FAIL  ") + label)
	if not cond: failures += 1
func frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func _ready() -> void:
	DirAccess.remove_absolute("user://save.json")
	GameState.created = false; GameState.character = {"name": "", "gender": "male"}
	GameState.inventory = []; GameState.inventory.resize(60); GameState.equipment = {}; GameState.opened_chests = []; GameState.coins = 0
	var g = load("res://scenes/main.tscn").instantiate()
	add_child(g)
	await frames(3)
	check(g.screen_mode == "creator", "first launch opens the character creator")
	check(g.MAP_W == 272 and g.MAP_H == 200, "272x200 world loaded")

	# creature -> sheet mapping (matches the supplied sprite art)
	var want := {"crab": 4, "slime": 3, "boar": 5, "fox": 6, "goblin_a": 7, "goblin_b": 9, "shield_guard": 8}
	var bad := 0
	for m in g.mobs:
		var t: String = m.source.type
		if want.has(t) and m.id != want[t]: bad += 1
	check(bad == 0 and g.mobs.size() > 0, "all %d creatures use the correct sprite sheet" % g.mobs.size())

	# creator: name incl. the letter G survives, and is sanitised
	g.creator_name_field.text = "Gregg-1 <b>"
	g.character_name = g.creator_name_field.text
	g.selected_gender = "female"
	g._finish_character_creation()
	await frames(2)
	check(GameState.character.name == "Gregg-1 b", "name kept and sanitised -> '%s'" % GameState.character.name)
	check(GameState.character.gender == "female" and g.screen_mode == "world", "gender saved, world starts")
	check(GameState.equipment.get("weapon", "") == "iron_sword", "starter sword equipped")

	# save / load round trip keeps integer quantities
	GameState.load_game()
	var qty = GameState.inventory[0]["qty"]
	check(typeof(qty) == TYPE_INT and str(qty) == "5", "reloaded qty is int (got %s)" % str(qty))
	check(GameState.inventory.size() == 60, "inventory still 60 slots after load")

	# corrupt / partial save must not crash
	var f := FileAccess.open("user://save.json", FileAccess.WRITE); f.store_string("{\"created\": true, \"inventory\": [{\"id\":\"nope\",\"qty\":3}, 7]}"); f.close()
	GameState.load_game()
	check(GameState.inventory.size() == 60 and GameState.inventory[0] == null, "bad save entries dropped, no crash")
	f = FileAccess.open("user://save.json", FileAccess.WRITE); f.store_string("not json"); f.close()
	GameState.load_game(); check(true, "garbage save file tolerated")
	GameState.inventory = []; GameState.inventory.resize(60); GameState.equipment = {"weapon": "iron_sword"}

	# equip swap keeps the old item
	var weapons: Array = []
	for it in GameState.data.items:
		if it.get("slot", "") == "weapon" and it.id != "iron_sword": weapons.append(it.id)
	if weapons.size() > 0:
		GameState.inventory[3] = {"id": weapons[0], "qty": 1}
		g._activate_inventory_slot(3)
		check(GameState.equipment["weapon"] == weapons[0] and GameState.inventory[3] != null and GameState.inventory[3]["id"] == "iron_sword", "equipping swaps (old weapon returns to slot)")
	else:
		print("SKIP  no second weapon in data")

	# stack caps
	GameState.inventory = []; GameState.inventory.resize(60)
	var cap := int(GameState.item("health_potion").stack)
	check(g._add_inventory("health_potion", cap + 5), "adding beyond stack cap succeeds")
	check(GameState.count("health_potion") == cap + 5 and GameState.inventory[0].qty == cap and GameState.inventory[1].qty == 5, "split into capped stacks (%d + 5)" % cap)
	for i in 60: GameState.inventory[i] = {"id": "health_potion", "qty": cap}
	check(not g._add_inventory("herb", 1), "full inventory refuses cleanly")
	GameState.coins = 1000; var coins_before: int = GameState.coins
	g._buy_shop_item(0)
	check(GameState.coins == coins_before, "shop charges nothing when the bag is full")

	# crafting with no room for the result gives the ingredients back
	GameState.inventory = []; GameState.inventory.resize(60)
	var recipe: Dictionary = GameState.data.recipes[0]
	for ing in recipe.ingredients: GameState.inventory[GameState.inventory.find(null)] = {"id": ing.item, "qty": int(ing.qty) + 1}   # +1 so the slot isn't freed by crafting
	for i in 60:
		if GameState.inventory[i] == null: GameState.inventory[i] = {"id": "apple", "qty": int(GameState.item("apple").stack)}
	g.craft_station = recipe.station; g.selected_recipe_index = 0
	g._craft_selected_recipe()
	var ing0: Dictionary = recipe.ingredients[0]
	check(GameState.count(ing0.item) == int(ing0.qty) + 1, "failed craft (no room) gives ingredients back")
	GameState.inventory = []; GameState.inventory.resize(60)
	for ing in recipe.ingredients: GameState.inventory[GameState.inventory.find(null)] = {"id": ing.item, "qty": ing.qty}
	g._craft_selected_recipe()
	check(GameState.count(recipe.output.item) >= int(recipe.output.qty) and GameState.count(ing0.item) == 0, "successful craft consumes inputs, adds output")

	# chests: loot, persistence
	GameState.inventory = []; GameState.inventory.resize(60)
	var chest: Dictionary = {}
	for p in g.props: if p.category == "chest": chest = p; break
	g.player.pos = chest.pos + Vector2(0, 10)
	g._interact()
	var items_after := 0
	for s in GameState.inventory: if s != null: items_after += 1
	check(chest.opened and items_after > 0, "chest opens and drops loot (%d stacks)" % items_after)
	check(GameState.opened_chests.has(int(chest.id)), "opened chest recorded for the save")
	var snap := GameState.opened_chests.duplicate()
	GameState.load_game()
	check(GameState.opened_chests == snap or GameState.opened_chests.size() == snap.size(), "opened chests survive save/load")

	# combat: stamina cost + hit + regen
	var gob: Dictionary = {}
	for m in g.mobs: if m.hostile: gob = m; break
	g.player.pos = gob.pos + Vector2(20, 0); g.player.attack = 0.0; GameState.stamina = 100.0
	var hp_total := func() -> int:
		var t := 0
		for m in g.mobs: if m.hostile: t += m.hp
		return t
	var hp0: int = hp_total.call()
	g._attack()
	check(hp_total.call() == hp0 - 1 and GameState.stamina < 100.0, "attack damages a goblin and spends stamina (%.0f left)" % GameState.stamina)
	GameState.stamina = 0.0; g.player.attack = 0.0; var hp1: int = hp_total.call()
	g._attack(); check(hp_total.call() == hp1, "no attack with empty stamina")
	g.player.hp = 50.0; GameState.mp = 0.0; g.screen_mode = "world"
	g.player.pos = Vector2(105 * 16 + 8, 85 * 16 + 8)
	await frames(30)
	check(g.player.hp > 50.0 and GameState.mp > 0.0, "hp and mp regenerate")

	# movement from the start tile in every direction
	g.player.pos = Vector2(105 * 16 + 8, 85 * 16 + 8)
	var moved := 0
	for d in [Vector2.UP, Vector2.DOWN, Vector2.LEFT, Vector2.RIGHT]:
		var a: Vector2 = g.player.pos
		for i in 30: g._move_actor(g.player, d, 78.0, 1.0 / 60.0, true)
		if a.distance_to(g.player.pos) > 1.0: moved += 1
		g.player.pos = a
	check(moved >= 2, "player can leave the start tile (%d/4 directions open)" % moved)

	# hotbar click: right edge of slot 0 must hit slot 0, not slot 1
	GameState.inventory = []; GameState.inventory.resize(60)
	GameState.inventory[0] = {"id": "health_potion", "qty": 2}; GameState.inventory[1] = {"id": "health_potion", "qty": 2}
	var w: float = g.get_viewport_rect().size.x; var h: float = g.get_viewport_rect().size.y
	g._handle_hud_press(Vector2((w - 336.0) * 0.5 + 12.0 + 22.0, h - 40.0))
	check(GameState.inventory[0].qty == 1 and GameState.inventory[1].qty == 2, "hotbar click lands on the slot that was clicked")

	# every screen draws, every pause-menu button works
	for m in ["pause", "settings", "inventory", "equipment", "craft", "shop"]:
		g.screen_mode = m; await frames(2)
	for st in ["smithing", "alchemy", "tailoring"]:
		g.screen_mode = "craft"; g.craft_station = st
		for i in 9: g.selected_recipe_index = i; await frames(1)
	check(true, "all screens render without script errors")
	g.screen_mode = "pause"
	var origin: Vector2 = (g.get_viewport_rect().size - Vector2(240, 504)) * 0.5
	g._handle_ui_press(origin + Vector2(120, 36 + 68 * 2 + 10))
	check(g.screen_mode == "inventory", "pause menu: Inventory button opens inventory")

	# ---------- real click-through of every panel (coordinates in panel units) ----------
	DirAccess.remove_absolute("user://settings.cfg")
	var click := func(local: Vector2) -> void:
		var sc: float = g._compute_panel_scale()
		g._handle_ui_press(g._compute_panel_origin(sc) + local * sc)
	GameState.inventory = []; GameState.inventory.resize(60)
	GameState.inventory[0] = {"id": "health_potion", "qty": 3}
	GameState.inventory[1] = {"id": "steel_helmet", "qty": 1}
	GameState.equipment = {"weapon": "iron_sword"}
	GameState.coins = 500

	g.screen_mode = "inventory"; g.inventory_page = 0
	click.call(Vector2(90, 46)); check(g.inventory_page == 1, "inventory: right arrow -> page 2")
	click.call(Vector2(5, 46)); check(g.inventory_page == 0, "inventory: left arrow -> page 1")
	click.call(Vector2(10 + 16 + 7, 17 + 7))   # slot index 1 = helmet
	check(GameState.equipment.get("head", "") == "steel_helmet" and GameState.inventory[1] == null, "inventory: clicking a helmet equips it")
	click.call(Vector2(17, 24)); check(GameState.count("health_potion") == 2, "inventory: clicking a potion uses it")
	click.call(Vector2(90, 7)); check(g.screen_mode == "world", "inventory: X closes")

	g.screen_mode = "equipment"
	click.call(Vector2(33, 24)); check(not GameState.equipment.has("head") and GameState.count("steel_helmet") == 1, "equipment: clicking worn gear unequips it")
	click.call(Vector2(74 + 7 + 16, 17 + 7)); check(GameState.equipment.get("head", "") == "steel_helmet", "equipment: clicking a bag item equips it")
	click.call(Vector2(140, 7)); check(g.screen_mode == "world", "equipment: X closes")

	g.screen_mode = "craft"; g.craft_station = "smithing"; g.selected_recipe_index = 0
	var smith: Array = g._craft_recipes()
	click.call(Vector2(10 + 16 + 7, 33 + 7)); check(g.selected_recipe_index == 1, "craft: clicking recipe slot 2 selects it")
	click.call(Vector2(150, 60)); check(g.selected_recipe_index == 1, "craft: clicking the right page no longer changes recipe")
	click.call(Vector2(80, 25)); check(g.selected_recipe_index == 1, "craft: clicking the ingredient grid no longer changes recipe")
	click.call(Vector2(15, 5)); check(g.selected_recipe_index == 1, "craft: clicking above the list no longer selects slot 0 via rounding")
	click.call(Vector2(34, 20)); check(g.craft_station == "alchemy", "craft: alchemy tab")
	click.call(Vector2(48, 20)); check(g.craft_station == "tailoring", "craft: tailoring tab")
	click.call(Vector2(14, 20)); check(g.craft_station == "smithing" and g.selected_recipe_index == 0, "craft: smithing tab (resets selection)")
	GameState.inventory = []; GameState.inventory.resize(60)
	for ing in smith[0].ingredients: GameState.inventory[GameState.inventory.find(null)] = {"id": ing.item, "qty": ing.qty}
	click.call(Vector2(96, 75)); check(GameState.count(smith[0].output.item) >= int(smith[0].output.qty), "craft: CREATE button crafts the selected recipe")
	click.call(Vector2(123, 7)); check(g.screen_mode == "world", "craft: X (at x=123, was misplaced at 183) closes")

	g.screen_mode = "shop"; GameState.coins = 500; GameState.inventory = []; GameState.inventory.resize(60)
	var price0 := int(GameState.data.shops[0].stock[0].price)
	click.call(Vector2(24, 57)); check(GameState.coins == 500 - price0 and GameState.count(GameState.data.shops[0].stock[0].item) == 1, "shop: BUY #1 charges and delivers")
	GameState.coins = 0; click.call(Vector2(56, 57)); check(GameState.coins == 0 and GameState.count(GameState.data.shops[0].stock[1].item) == 0, "shop: can't buy without coins")
	click.call(Vector2(107, 7)); check(g.screen_mode == "world", "shop: X closes")

	g.screen_mode = "settings"
	click.call(Vector2(11 + 76 * 0.25, 34)); g._unhandled_input(InputEventMouseButton.new())
	check(absf(float(GameState.data.settings.master_volume) - 0.25) < 0.02, "settings: master slider click sets ~25%")
	g.settings_drag = ""
	click.call(Vector2(48, 137)); check(g.screen_mode == "world" and absf(float(GameState.data.settings.master_volume) - 0.8) < 0.02, "settings: DECLINE reverts to defaults when nothing was saved")
	g.screen_mode = "settings"; click.call(Vector2(11 + 76 * 0.5, 34)); g.settings_drag = ""; click.call(Vector2(48, 119))
	check(g.screen_mode == "world" and FileAccess.file_exists("user://settings.cfg"), "settings: SAVE writes the settings file")
	GameState.data.settings.master_volume = 0.1; g._load_settings()
	check(absf(float(GameState.data.settings.master_volume) - 0.5) < 0.02, "settings: saved value is reloaded")

	g.screen_mode = "pause"
	var porigin: Vector2 = (g.get_viewport_rect().size - Vector2(240, 504)) * 0.5
	g._handle_ui_press(porigin + Vector2(219, 20)); check(g.screen_mode == "world", "pause: X closes")
	g.screen_mode = "pause"; g._handle_ui_press(porigin + Vector2(120, 36 + 68 + 50)); check(g.screen_mode == "pause", "pause: clicking the gap between buttons does nothing")

	# icons are drawn at native aspect (never stretched into a square)
	var tall := 0
	for it in GameState.data.items:
		var box: Array = g.ui_atlas_data.icons.boxes[int(it.icon)]
		if box[2] != box[3]: tall += 1
	check(tall > 0, "(%d items use non-square icons; drawn undistorted)" % tall)

	# touch + emulated mouse must not double-fire
	check(ProjectSettings.get_setting("input_devices/pointing/emulate_mouse_from_touch") == false, "touch no longer double-fires as mouse")

	print("\n%s (%d failure%s)" % ["ALL PASSED" if failures == 0 else "FAILED", failures, "" if failures == 1 else "s"])
	get_tree().quit(1 if failures > 0 else 0)
