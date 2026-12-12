extends Control
## Example: inventory panel built purely from the atlas. Use as the template for equipment/craft/shop screens.
func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var p: Dictionary = UIAtlas.atlas()["panels"]["inventory"]
	var bg := TextureRect.new(); bg.texture = UIAtlas.panel("inventory"); add_child(bg)
	for i in UIAtlas.slot_rects(p["slots"]).size():
		var r: Rect2 = UIAtlas.slot_rects(p["slots"])[i]
		var slot := TextureRect.new(); slot.position = r.position; slot.size = r.size; slot.name = "Slot%d" % i
		slot.mouse_filter = Control.MOUSE_FILTER_PASS; slot.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		slot.stretch_mode = TextureRect.STRETCH_KEEP_CENTERED; add_child(slot)
	refresh()
	GameState.inventory_changed.connect(refresh)
	scale = Vector2(3, 3)

func refresh() -> void:
	for i in 20:
		var slot: TextureRect = get_node("Slot%d" % i)
		var s = GameState.inventory[i] if i < GameState.inventory.size() else null
		slot.texture = UIAtlas.icon(GameState.item(s["id"])["icon"]) if s != null else null
