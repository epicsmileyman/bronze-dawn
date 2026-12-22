extends "res://tests/kit.gd"
## The buildings' picture angles (VIEW_ANGLES a turn): every angle of every sheet is a picture inside that
## sheet; a mod's sheet with fewer angles (128, as they were before), its loose _a1.. files or its single picture
## still work and give the nearest angle; the shader that turns buildings and walls picks the same pictures as
## the script; and turning the view past a walled town fills few of the still things' meshes again.
const DIR := "user://angles_qa"


func _ready() -> void:
	await start({"seed": 21, "map": "plains"}, 0)
	g.vision.reveal_all = true
	Settings.set_v("view_rotation", 2)
	var va: int = g.VIEW_ANGLES
	check(va == Mods.SHEET_COLS * Mods.SHEET_ROWS and va % 32 == 0, "a sheet holds one picture for each angle (%d)" % va)
	_core_sheets(va)
	_shadow_steps(va)
	await _mod_sheets(va)
	await _town()
	finish("angles_qa")


## Every sheet of the game's own art, every angle: a picture wholly inside its sheet, each its own.
func _core_sheets(va: int) -> void:
	var n := 0
	var bad := []
	var dirs := ["res://mods/core/sprites/buildings"]
	for c in DirAccess.get_directories_at("res://mods/core/sprites/civs"):
		dirs.append("res://mods/core/sprites/civs/%s/buildings" % c)
	for top in dirs.duplicate():
		for sub in DirAccess.get_directories_at(top):
			dirs.append(str(top).path_join(sub))
	for d in dirs:
		var seen := {}
		for f in DirAccess.get_files_at(d):
			seen[f.trim_suffix(".import").trim_suffix(".remap")] = true
		for f in seen:
			if not str(f).ends_with("_turn.png"):
				continue
			n += 1
			var path: String = str(d).path_join(str(f).trim_suffix("_turn.png") + ".png")
			var whole: Vector2 = Mods.tex(path).get_size()
			var used := {}
			for v in va:
				var t: Texture2D = g.view_tex(path, v)[0]
				if t == null or t.get_size() != whole:
					bad.append("%s angle %d: size" % [f, v])
				elif t is ScaledFrame:
					var one: ScaledFrame = t
					if not Rect2(Vector2.ZERO, one.sheet.get_size()).encloses(one.region):
						bad.append("%s angle %d: outside its sheet" % [f, v])
					used[one.region.position] = true
				elif v != 0:
					bad.append("%s angle %d: not from the sheet" % [f, v])
			if used.size() != va - 1:
				bad.append("%s: %d pictures for %d angles" % [f, used.size() + 1, va])
	check(n >= 200, "looked at %d sheets" % n)
	check(bad.is_empty(), "every angle is a picture of its own inside its sheet (%d wrong: %s)" % [bad.size(), str(bad.slice(0, 4))])


func _shadow_steps(va: int) -> void:
	var steps := {}
	for a in va:
		g.set_view_angle(a * TAU / va)
		if g._va != a:
			check(false, "angle %d of %d shows picture %d" % [a, va, g._va])
		steps[g._shadow_step()] = true
	check(steps.size() == g.SHADOW_ANGLES, "%d shadows a turn" % steps.size())
	g.set_view_angle(0.0)


## A colour of its own for each picture (none near the magenta that becomes the owner's colour).
func _col(k: int) -> Color:
	return Color8(8 + (k % 16) * 4, 80 + (k / 16) * 10, 90 + (k % 7) * 20)


func _mod_sheets(va: int) -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var whole := Image.create(64, 40, false, Image.FORMAT_RGBA8)
	whole.fill(_col(0))
	for n in [128, 64, va]:
		var base := "%s/b%d" % [DIR, n]
		whole.save_png(base + ".png")
		var sheet := Image.create(32 * 16, 20 * (n / 16), false, Image.FORMAT_RGBA8)
		for k in n:
			sheet.fill_rect(Rect2i((k % 16) * 32, (k / 16) * 20, 32, 20), _col(k))
		sheet.save_png(base + "_turn.png")
		var path := base + ".png"
		check(Mods.sheet_layout(base + "_turn.png") == Vector2i(16, n / 16), "a sheet of %d is read as 16 x %d (%s)" % [n, n / 16, str(Mods.sheet_layout(base + "_turn.png"))])
		var wrong := []
		for v in range(-va, 2 * va):
			var r: Array = g.view_tex(path, v)
			var want: int = int(floorf(float(posmod(v, va)) * n / va + 0.5)) % int(n)
			var img: Image = r[0].full_image() if r[0] is ScaledFrame else r[0].get_image()
			if r[1] or r[0].get_size() != Vector2(64, 40) or not _same(img.get_pixel(33, 21), _col(want)):
				wrong.append(v)
			var named: Texture2D = Mods.tex(str(g.view_art(path, v)[0]))
			if named == null or named.get_size() != Vector2(64, 40):
				wrong.append(v)
		check(wrong.is_empty(), "a mod's sheet of %d: each angle shows the nearest picture (wrong: %s)" % [n, str(wrong.slice(0, 6))])
		check(Mods.tex(base + "_turn.png#%d" % (n + 3)).region == Mods.tex(base + "_turn.png#3").region, "a picture past the end of the sheet counts round")
		await _shader_picks(path, n, va)
	# loose files, 16 of them; and one picture alone (mirrored on two sides)
	whole.save_png(DIR + "/loose.png")
	for k in range(1, 16):
		whole.fill(_col(k))
		whole.save_png("%s/loose_a%d.png" % [DIR, k])
	check(str(g.view_art(DIR + "/loose.png", va / 16 * 5)[0]).ends_with("loose_a5.png") and g.view_tex(DIR + "/loose.png", va / 16 * 5 + 1)[0] == g.view_tex(DIR + "/loose.png", va / 16 * 5)[0],
		"loose _a1.. files: the nearest one")
	check(g.view_art(DIR + "/loose.png", va - 1)[0] == DIR + "/loose.png", "...and the unturned one just before a full turn")
	whole.save_png(DIR + "/alone.png")
	check(g.view_art(DIR + "/alone.png", va / 4) == [DIR + "/alone.png", true] and g.view_art(DIR + "/alone.png", va / 2) == [DIR + "/alone.png", false], "a single picture is mirrored on the odd sides")
	for f in DirAccess.get_files_at(DIR):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(DIR.path_join(f)))


func _same(a: Color, b: Color) -> bool:
	return absf(a.r - b.r) + absf(a.g - b.g) + absf(a.b - b.b) < 0.02


class Stamp extends Node2D:
	var mm: MultiMesh
	var tex: Texture2D
	func _draw() -> void:
		draw_multimesh(mm, tex)


## The shader's own choice of picture (_gu_shader_code), for a building of each of the four turns: as view_tex's.
func _shader_picks(path: String, n: int, va: int) -> void:
	var sh: Array = g._gs_sheet_of(path)
	check(not sh.is_empty(), "the shader can turn a building with a sheet of %d" % n)
	if sh.is_empty():
		return
	var view := SubViewport.new()
	view.size = Vector2i(64, 16)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(view)
	var st := Stamp.new()
	var mat := ShaderMaterial.new()
	var code := Shader.new()
	code.code = g._gu_shader_code()
	mat.shader = code
	st.material = mat
	st.tex = sh[0]
	st.mm = g._gu_new_mm()
	var buf := PackedFloat32Array()
	for r in 4:
		buf.append_array(PackedFloat32Array([16, 0, 0, r * 16, 0, 16, 0, 0, 1, 1, 1, 1, r * (va / 4) + 1, -4096.0, sh[1].x, sh[1].y]))
	g._gu_fill(st.mm, buf)
	view.add_child(st)
	var wrong := []
	for v in [0, 1, 2, 3, 37, 63, 64, 65, 100, 127, 128, 129, 191, 200, 254, 255]:
		mat.set_shader_parameter("gs_pic", Vector3(v, v + 1, 0.0))
		for i in 2:
			await RenderingServer.frame_post_draw
		var img := view.get_texture().get_image()
		for r in 4:
			var want: int = g._nearest_angle(posmod(v + r * (va / 4), va), n)
			if not _same(img.get_pixel(r * 16 + 8, 8), _col(want)):
				wrong.append([v, r, want])
	check(wrong.is_empty(), "the shader shows the same pictures of a sheet of %d (wrong [angle, own turn, picture]: %s)" % [n, str(wrong.slice(0, 5))])
	view.queue_free()


## A walled town: a full turn fills each bucket again a few times, not once for each picture.
func _town() -> void:
	for k in ["gpu_units", "gpu_statics"]:
		Settings.set_v(k, true)
	s.season_ticks = 0
	var o := start_tile()
	for id in s.order.duplicate():
		var e: Dictionary = s.ents.get(id, {})
		if not e.is_empty() and e.k != "u" and e.has("tx") and not (e.k == "b" and e.owner == me) and absi(int(e.tx) - o.x) < 12 and absi(int(e.ty) - o.y) < 12:
			s.kill(e)
	var walls := 0
	for k in range(-9, 10):
		for t in [Vector2i(k, -9), Vector2i(k, 9), Vector2i(-9, k), Vector2i(9, k)]:
			if s.area_free(o.x + t.x, o.y + t.y, 1):
				s.spawn_building(me, "brick_wall", o.x + t.x, o.y + t.y, true)
				walls += 1
	check(walls > 50, "a town wall of %d pieces" % walls)
	run(3)
	g.paused = true
	g.zoom_level = 1.0
	g._apply_zoom()
	g.cam.position = g.iso(o.x, o.y)
	for i in 40:
		await frame(g)
	var picked := 0
	for row in g._gs_brow:
		for ck in g._gs_brow[row]:
			for it in g._gs_brow[row][ck]:
				picked += 1 if it[2][13] == -8192.0 else 0
	check(picked >= walls, "the shader turns the wall's parts (%d for %d pieces)" % [picked, walls])
	var cells: int = g._gs_bcells.size()
	var filled := 0
	var at := {}
	for ck in g._gs_bcells:
		at[ck] = g._gs_cell[ck][6]
	var steps := 360
	for i in steps:
		g.set_view_angle(TAU * (i + 1) / steps)
		g.view_target = g.view_angle
		g.cam.position = g.iso(o.x, o.y)
		await frame(g)
		for ck in g._gs_bcells:
			var a: float = g._gs_cell[ck][6]
			if at.get(ck, INF) != a:
				at[ck] = a
				filled += 1
	# (8 times for the shadows, 8 for the order of the walls' parts, and once when a bucket comes back into view)
	check(cells > 0 and filled <= cells * 20, "a full turn filled the %d buckets with buildings %d times" % [cells, filled])
	print("a full turn in %d frames: the %d buckets with buildings were filled again %d times" % [steps, cells, filled])
