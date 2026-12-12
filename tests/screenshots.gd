extends Node
func _ready() -> void:
	GameState.created = true
	GameState.character = {"name":"Hero","gender":"female"}
	GameState.inventory = []; GameState.inventory.resize(60)
	var ids := []
	for it in GameState.data.items: ids.append(it.id)
	for i in 34: GameState.inventory[i] = {"id": ids[i % ids.size()], "qty": 1 + i * 3 % 7}
	GameState.inventory[0] = {"id":"health_potion","qty":5}
	GameState.equipment = {"weapon":"iron_sword","head":"steel_helmet"}; GameState.coins = 1234; GameState.gems = 7
	var g = load("res://scenes/main.tscn").instantiate(); add_child(g)
	await get_tree().create_timer(0.5).timeout
	var shots := [["world","world"],["pause","pause"],["inventory","inventory"],["equipment","equipment"],["craft","craft_smithing"],["shop","shop"],["settings","settings"]]
	for sh in shots:
		g.screen_mode = sh[0]
		if sh[0] == "craft": g.craft_station = "smithing"
		g.ui_msg_time = 0.0
		g.mouse_pos = Vector2(-100, -100)
		await get_tree().create_timer(0.35).timeout
		get_viewport().get_texture().get_image().save_png("user://shot_%s.png" % sh[1])
	for st in ["alchemy", "tailoring"]:
		g.screen_mode = "craft"; g.craft_station = st; g.selected_recipe_index = 0
		await get_tree().create_timer(0.35).timeout
		get_viewport().get_texture().get_image().save_png("user://shot_craft_%s.png" % st)
	g.screen_mode = "inventory"; g.mouse_pos = g._compute_panel_origin(g._compute_panel_scale()) + Vector2(14, 20) * g._compute_panel_scale() + Vector2(10, 10)
	await get_tree().create_timer(0.35).timeout
	get_viewport().get_texture().get_image().save_png("user://shot_inventory_hover.png")
	get_tree().quit()
