class_name Cursors
extends RefCounted
## The mouse cursor: the bronze arrow, or a tool showing what a right-click will do
## (axe for wood, pickaxe for metal, sword to attack, hammer to build...).
## Cursors grow with the UI scale so they stay easy to see on big screens.

const DIR := "res://mods/core/sprites/ui/cursors/"
const HOTSPOT := {"arrow": Vector2(0, 0), "spear": Vector2(0, 0), "flag": Vector2(2, 15)}   # others: (2, 2) art pixels

static var current := ""
static var _cache: Dictionary = {}   # "name@scale" -> ImageTexture


static func _art(name: String) -> Image:
	if name == "arrow":
		# the arrow is stored at 2x; take it back to 1 art pixel per pixel
		var a: Texture2D = load(UITheme.UI + "cursor.png")
		var img := a.get_image()
		img.resize(img.get_width() / 2, img.get_height() / 2, Image.INTERPOLATE_NEAREST)
		return img
	var t: Texture2D = load(DIR + name + ".png")
	return t.get_image() if t else null


static func pixel_size() -> int:
	return clampi(int(round(2.0 * Settings.effective_ui_scale())), 2, 6)


static func set_cursor(name: String, force := false) -> void:
	if name == current and not force:
		return
	if DisplayServer.get_name() == "headless":
		current = name
		return
	var k := pixel_size()
	var key := "%s@%d" % [name, k]
	if not _cache.has(key):
		var img := _art(name)
		if img == null:
			return
		img = img.duplicate()
		img.convert(Image.FORMAT_RGBA8)
		img.resize(img.get_width() * k, img.get_height() * k, Image.INTERPOLATE_NEAREST)
		_cache[key] = ImageTexture.create_from_image(img)
	current = name
	Input.set_custom_mouse_cursor(_cache[key], Input.CURSOR_ARROW, HOTSPOT.get(name, Vector2(2, 2)) * k)


## Called when the UI scale changes.
static func refresh() -> void:
	set_cursor(current if current != "" else "arrow", true)
