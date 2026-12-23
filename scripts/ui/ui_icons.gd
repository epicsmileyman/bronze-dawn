class_name UIIcons
extends RefCounted
## The interface's own icons by name: UIIcons.ui_icon("attack_move"). All names and what they mean are in
## the table at the end of docs/UI_STYLE.md; tools/art/gen_ui_icons.py draws them.
## They are stored at 1 art pixel = 1 pixel (24x24, the stat icons and "res_..._s" 16x16): show them at a
## whole multiple of that size, with TEXTURE_FILTER_NEAREST.

const DIR := "res://mods/core/sprites/icons/ui/ui_"

static var _cache: Dictionary = {}       # name -> Texture2D (null: no such icon, warned about once)


## The icon called `name` (without the "ui_" of its file), or null if there is none.
static func ui_icon(name: String) -> Texture2D:
	if _cache.has(name):
		return _cache[name]
	var path: String = DIR + name + ".png"
	var t: Texture2D = null
	if ResourceLoader.exists(path):
		t = load(path)
	else:
		push_warning("No interface icon called " + name)
	_cache[name] = t
	return t
