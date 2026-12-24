extends Node
## Loads every mod folder and merges their JSON into one data set.
##
## Folders scanned, in this order:
##   1. res://mods            (ships with the game: core)
##   2. <game folder>/mods     (next to the exported .exe)
##   3. user://mods            (%APPDATA%/Godot/app_userdata/Bronze Dawn/mods on Windows)
## Inside each, every sub-folder with a mod.json is a mod. Mods load by
## "load_order" (then by id). A later mod can add new entries or change
## fields of existing ones; "_remove": true deletes an entry.
##
## Multiplayer: all players must have the same merged data. The game
## compares content_hash when someone joins.

const CATEGORIES := ["units", "buildings", "techs", "civs", "resources", "game"]

var data: Dictionary = {}
var loaded_mods: Array = []
var content_hash: String = ""
var errors: Array = []

var _tex_cache: Dictionary = {}
var _team_cache: Dictionary = {}


func _ready() -> void:
	load_all()


func load_all() -> void:
	data = {}
	for c in CATEGORIES:
		data[c] = {}
	loaded_mods = []
	errors = []
	_tex_cache.clear()
	_team_cache.clear()
	_team_slot_cache.clear()
	_civ_paths.clear()

	var found: Array = []
	var roots := ["res://mods"]
	if not OS.has_feature("editor"):
		roots.append(OS.get_executable_path().get_base_dir().path_join("mods"))
	roots.append("user://mods")
	for root in roots:
		var dir := DirAccess.open(root)
		if dir == null:
			continue
		for sub in dir.get_directories():
			var base: String = root.path_join(sub)
			var meta = _read_json(base.path_join("mod.json"))
			if typeof(meta) != TYPE_DICTIONARY:
				continue
			var mid: String = str(meta.get("id", sub))
			# a mod id seen earlier (e.g. core copied next to the exe) is skipped
			var dup := false
			for f in found:
				if f.id == mid:
					dup = true
			if dup:
				continue
			found.append({"id": mid, "name": str(meta.get("name", mid)), "version": str(meta.get("version", "?")),
				"order": int(meta.get("load_order", 100)), "path": base})
	found.sort_custom(func(a, b): return a.order < b.order if a.order != b.order else a.id < b.id)

	var raw: Dictionary = {}
	for c in CATEGORIES:
		raw[c] = {}
	for m in found:
		for c in CATEGORIES:
			var j = _read_json(m.path.path_join(c + ".json"))
			if j == null:
				continue
			if typeof(j) != TYPE_DICTIONARY:
				errors.append("%s/%s.json is not a JSON object" % [m.id, c])
				continue
			j = _resolve_paths(j, m.path)
			if c == "game":
				for k in j:
					raw[c][k] = j[k]
				continue
			for id in j:
				var entry = j[id]
				if typeof(entry) != TYPE_DICTIONARY:
					continue
				if entry.get("_remove", false):
					raw[c].erase(id)
				elif raw[c].has(id):
					for f in entry:
						raw[c][id][f] = entry[f]
				else:
					raw[c][id] = entry.duplicate(true)
		loaded_mods.append(m)
	data = raw
	content_hash = _hash_data()
	for e in errors:
		push_warning(e)


func _read_json(path: String):
	if not FileAccess.file_exists(path):
		return null
	var txt := FileAccess.get_file_as_string(path)
	var parsed = JSON.parse_string(txt)
	if parsed == null:
		errors.append("Could not parse " + path)
	return parsed


## Turns every "something.png" string into a full path inside its mod folder.
func _resolve_paths(v, base: String):
	match typeof(v):
		TYPE_DICTIONARY:
			var out := {}
			for k in v:
				out[k] = _resolve_paths(v[k], base)
			return out
		TYPE_ARRAY:
			var out := []
			for x in v:
				out.append(_resolve_paths(x, base))
			return out
		TYPE_STRING:
			if v.ends_with(".png"):
				if v.begins_with("res://") or v.begins_with("user://"):
					return v   # e.g. reuse core art: res://mods/core/sprites/...
				return base.path_join(v)
	return v


func _strip_paths(v):
	match typeof(v):
		TYPE_DICTIONARY:
			var out := {}
			for k in v:
				out[k] = _strip_paths(v[k])
			return out
		TYPE_ARRAY:
			var out := []
			for x in v:
				out.append(_strip_paths(x))
			return out
		TYPE_STRING:
			if v.ends_with(".png"):
				return v.get_file()
	return v


func _hash_data() -> String:
	# Only gameplay matters for sync, so image paths are reduced to file names.
	return JSON.stringify(_strip_paths(data), "", true).sha256_text().substr(0, 12)


# ------------------------------------------------------------------ textures
## Sheets of a building's turned pictures (<name>_turn.png, tools/art/gen_buildings_all.py): SHEET_COLS
## across and SHEET_ROWS down (256 angles), each at half size. How many a sheet really holds is read from the
## picture itself (sheet_layout), so a mod's older sheet of 16 x 8 = 128 angles works as it is.
const SHEET_COLS := 16
const SHEET_ROWS := 16
const OLD_SHEET_ROWS := 8
var _sheet_layouts: Dictionary = {}      # sheet path -> how many pictures across and down


## How many pictures a sheet of turned pictures has across and down: each is half the size of the unturned
## picture beside it (<name>.png). A sheet that doesn't fit that picture is cut 16 x 8, as it always was.
## (0, 0): no such sheet.
func sheet_layout(path: String) -> Vector2i:
	if _sheet_layouts.has(path):
		var known: Vector2i = _sheet_layouts[path]
		return known
	var out := Vector2i.ZERO
	var sh: Texture2D = tex(path)
	if sh != null:
		var w: int = sh.get_width()
		var h: int = sh.get_height()
		if w >= SHEET_COLS and h >= OLD_SHEET_ROWS:
			out = Vector2i(SHEET_COLS, OLD_SHEET_ROWS)
		var one: Texture2D = tex(path.trim_suffix("_turn.png") + ".png") if path.ends_with("_turn.png") else null
		if one != null:
			var fw: int = (one.get_width() + 1) / 2
			var fh: int = (one.get_height() + 1) / 2
			if w == fw * SHEET_COLS and h % fh == 0 and SHEET_COLS * SHEET_ROWS % (SHEET_COLS * (h / fh)) == 0:
				out = Vector2i(SHEET_COLS, h / fh)
	_sheet_layouts[path] = out
	return out


## Picture k of a sheet, drawn 2x (null: no such sheet). Counted round, so never outside the sheet.
func sheet_frame(path: String, k: int) -> Texture2D:
	var lay := sheet_layout(path)
	var sh: Texture2D = tex(path)
	if sh == null or lay.x < 1:
		return null
	k = posmod(k, lay.x * lay.y)
	var fw: int = sh.get_width() / lay.x
	var fh: int = sh.get_height() / lay.y
	return ScaledFrame.new(sh, Rect2((k % lay.x) * fw, (k / lay.x) * fh, fw, fh))


func tex(path: String) -> Texture2D:
	if path == "":
		return null
	if _tex_cache.has(path):
		return _tex_cache[path]
	var t: Texture2D = null
	var hash_at := path.rfind("#")
	if hash_at > 0:
		# one picture of a sheet (".../x_turn.png#37": the 38th of that sheet), native pixel size, drawn 2x
		t = sheet_frame(path.left(hash_at), int(path.substr(hash_at + 1)))
		_tex_cache[path] = t
		return t
	if path.begins_with("res://") and ResourceLoader.exists(path):
		t = load(path)
	else:
		var img := Image.load_from_file(ProjectSettings.globalize_path(path))
		if img:
			t = ImageTexture.create_from_image(img)
	if t == null:
		push_warning("Missing sprite " + path)
	_tex_cache[path] = t
	return t


## Same sprite with its magenta pixels repainted in a team colour.
func team_tex(path: String, color: Color) -> Texture2D:
	var key := path + "|" + color.to_html(false)
	if _team_cache.has(key):
		return _team_cache[key]
	var base := tex(path)
	if base == null:
		return null
	# (one picture of a sheet: only that piece of it is repainted)
	var frame := base as ScaledFrame
	var img: Image = frame.sheet.get_image() if frame != null else base.get_image()
	if img == null:
		_team_cache[key] = base
		return base
	img = img.duplicate()
	if frame != null:
		if img.is_compressed():
			img.decompress()
		img = img.get_region(Rect2i(frame.region))
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	# straight on the bytes (several times quicker than reading and writing Colors pixel by pixel):
	# magenta-ish pixels (red and blue alike, little green) become the team colour, keeping their shade
	var b := img.get_data()
	var cr := int(color.r8)
	var cg := int(color.g8)
	var cb := int(color.b8)
	for i in range(0, b.size(), 4):
		if b[i + 3] == 0:
			continue
		var r: int = b[i]
		if r > 76 and b[i + 1] < 64 and absi(r - int(b[i + 2])) < 39:
			b[i] = cr * r / 255
			b[i + 1] = cg * r / 255
			b[i + 2] = cb * r / 255
	img.set_data(img.get_width(), img.get_height(), false, Image.FORMAT_RGBA8, b)
	var t: Texture2D = ImageTexture.create_from_image(img)
	if frame != null:
		t = ScaledFrame.new(t, Rect2(Vector2.ZERO, frame.region.size))
	_team_cache[key] = t
	return t


var _team_slot_cache: Dictionary = {}   # slot -> {path -> texture}; avoids building string keys every frame

## Team-coloured sprite for a player slot (fast path used while drawing).
func team_tex_slot(path: String, slot: int) -> Texture2D:
	var per: Dictionary = _team_slot_cache.get(slot, {})
	if per.is_empty():
		_team_slot_cache[slot] = per
	var t = per.get(path)
	if t == null:
		t = team_tex(path, team_color(slot))
		per[path] = t
	return t


## A civilization's own version of a sprite, if it has one: .../sprites/x/y.png -> .../sprites/civs/<civ>/x/y.png
## (made by tools/art/gen_civs.py). Falls back to the normal sprite, so mods without civ art just work.
var _civ_paths: Dictionary = {}


func civ_sprite(path: String, civ: String) -> String:
	if civ == "" or path == "":
		return path
	var key := civ + "|" + path
	if _civ_paths.has(key):
		return _civ_paths[key]
	var out := path
	var i := path.rfind("/sprites/")
	if i >= 0:
		var alt := path.substr(0, i) + "/sprites/civs/" + civ + "/" + path.substr(i + 9)
		# (a mod folder next to the game or in user://mods isn't imported: look for the file itself too)
		if ResourceLoader.exists(alt) or FileAccess.file_exists(alt):
			out = alt
	_civ_paths[key] = out
	return out


## Colours picked in the lobby, one per player slot, set when a match starts.
var slot_colors: Array = []


func set_slot_colors(cols: Array) -> void:
	slot_colors = cols
	_team_slot_cache.clear()


func team_color(slot: int) -> Color:
	if slot >= 0 and slot < slot_colors.size():
		return slot_colors[slot]
	return palette_color(slot)


## Colour number i of the palette players choose from (team_colors in game.json).
func palette_color(i: int) -> Color:
	var cols: Array = data.game.get("team_colors", ["#3b6fd8"])
	return Color(str(cols[posmod(i, cols.size())]))


func palette_size() -> int:
	return data.game.get("team_colors", ["#3b6fd8"]).size()


func palette_name(i: int) -> String:
	var names: Array = data.game.get("team_color_names", [])
	return str(names[i]) if i >= 0 and i < names.size() else "Colour %d" % (i + 1)
