extends "res://tests/kit.gd"
## The sound mixer (scripts/autoload/audio.gd): variants, limits on world sounds, music by mood (menu, calm, battle and
## back) with what stands in for missing files, ducking, nature sounds, and what it all costs with thousands of units.
## Uses short made-up streams of its own, so it checks the player whatever files are in sounds/.

var _was := {}


func _tone(secs: float) -> AudioStreamWAV:
	var w := AudioStreamWAV.new()
	w.format = AudioStreamWAV.FORMAT_8_BITS
	w.mix_rate = 8000
	var d := PackedByteArray()
	d.resize(int(secs * 8000))
	for i in d.size():
		d[i] = (int(sin(i * 0.3) * 20.0)) & 0xff
	w.data = d
	return w


## Only these files, made up.
func _files(names: Array, secs := 0.4) -> void:
	Sfx.streams = {}
	Sfx._files = {}
	for n in names:
		Sfx.streams[n] = _tone(secs)
	Sfx.sort_files()


## So many seconds go by for the music, a tenth at a time; `n` of my things fighting all along.
func _go(secs: float, n := -1) -> void:
	for i in int(secs * 10.0):
		if n >= 0 and i % 10 == 0:
			Sfx.fighting(n)
		Sfx._process(0.1)


func _track() -> String:
	var k = Sfx.streams.find_key(Sfx.music.stream)
	return "" if k == null or not Sfx.music.playing else str(k)


func _fresh_music() -> void:
	for p in Sfx._players:
		p.stop()
		p.stream = null
	Sfx._kind = ""
	Sfx._amp = [0.0, 0.0]
	Sfx._amp_to = [0.0, 0.0]
	Sfx._loading = ""
	Sfx.mood = "menu"
	Sfx._fight_heat = 0.0


func _ready() -> void:
	check(not Sfx.silent, "the test has something to play on")
	for k in ["ui_click", "ui_select", "alert", "chop", "mine", "hammer", "farm", "melee", "arrow", "death", "victory", "defeat"]:
		check(Sfx.has(k), "the game has a sound for %s" % k)
	check(not Sfx.has("melee2"), "the old melee2 is one of melee's")
	Sfx.set_process(false)            # (by hand from here on)
	_was = {"streams": Sfx.streams, "files": Sfx._files}

	# --- names and variants
	_files(["chop_1", "chop_2", "chop_3", "chop", "mine", "ui_select_1", "ui_select_2", "melee", "melee2_1", "melee2_2", "music_calm_1", "music_2", "amb_day"])
	check(Sfx.variants["chop"] == ["chop_1", "chop_2", "chop_3"], "numbered files, not the plain one beside them (%s)" % [Sfx.variants["chop"]])
	check(Sfx.variants["mine"] == ["mine"], "a file without a number still works")
	check(Sfx.variants["melee"].size() == 3 and not Sfx.variants.has("music_calm") and not Sfx.variants.has("amb_day"), "melee takes melee2 in; music and nature are not sounds")
	check(Sfx.tracks.calm == ["music_calm_1"] and Sfx.tracks.old == ["music_2"], "tracks by kind (%s)" % Sfx.tracks)
	var seen := {}
	var last := ""
	var twice := 0
	for i in 200:
		var f: String = Sfx._pick("chop")
		twice += int(f == last)
		last = f
		seen[f] = true
	check(seen.size() == 3 and twice == 0, "every variant is used, never twice running (%d, %d)" % [seen.size(), twice])
	var lo := 9.0
	var hi := 0.0
	for i in 100:
		Sfx._dress(Sfx._pool[0], "chop", 0.0, 0.0)
		lo = minf(lo, Sfx._pool[0].pitch_scale)
		hi = maxf(hi, Sfx._pool[0].pitch_scale)
		check(absf(Sfx._pool[0].volume_db) <= 1.51, "level within 1.5 dB")
	check(lo >= 0.959 and hi <= 1.041 and hi - lo > 0.03, "pitch within 4%% (%.3f..%.3f)" % [lo, hi])
	Sfx.play("no_such_sound")
	check(not Sfx.play_at("arrow", Vector2.ZERO), "sounds with no file: nothing, and no error")

	# --- place on the screen
	check(Sfx.place_db(Vector2.ZERO, 2.0) == 0.0 and Sfx.place_db(Vector2(1, 0), 2.0) < -6.0, "quieter away from the middle")
	check(Sfx.place_db(Vector2.ZERO, 0.6) < -6.0, "and from high up")
	check(Sfx.pan_bus(0.0) == "Effects" and Sfx.pan_bus(-1.0) == "Pan0" and Sfx.pan_bus(3.0) == "Pan4", "left and right")
	check(AudioServer.get_bus_send(AudioServer.get_bus_index("Pan0")) == &"Effects", "all of them under the Effects volume")

	# --- a racket: every kind asked for all the time for 3 s
	_files(["chop_1", "chop_2", "mine", "hammer", "farm", "melee", "arrow", "death", "splash"], 1.5)
	Sfx.counts.clear()
	var most := 0
	var most_chop := 0
	var until := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < until:
		for k in Sfx.WORLD:
			for i in 20:
				Sfx.play_at(k, Vector2.ZERO)
		Sfx._process(0.016)
		most = maxi(most, Sfx.playing_now())
		most_chop = maxi(most_chop, Sfx.playing_now("chop"))
		await get_tree().process_frame
	print("a racket: ", Sfx.counts, " most at once ", most)
	check(most <= Sfx.WORLD_VOICES and most >= 5, "at most %d world sounds at once (%d)" % [Sfx.WORLD_VOICES, most])
	check(most_chop <= 3 and most_chop > 0, "at most 3 of a kind (%d)" % most_chop)
	check(int(Sfx.counts.get("chop", 0)) <= 15, "and not too often (%d chops in 3 s)" % Sfx.counts.get("chop", 0))

	# --- music
	var all := ["music_calm_1", "music_calm_2", "music_calm_3", "music_battle_1", "music_battle_2", "music_menu_1", "alert", "victory"]
	_files(all, 100.0)
	_fresh_music()
	Sfx.world = null
	_go(1.0)
	check(_track() == "music_menu_1", "the menu's own music (%s)" % _track())
	check(Sfx.music.volume_db < -3.0, "it fades in")
	_go(4.0)
	check(Sfx.music.volume_db > -0.1, "to its full level (%.1f)" % Sfx.music.volume_db)
	await start({"seed": 42, "map": "plains"}, 1)
	g.ais.clear()
	Sfx.set_process(false)
	g.set_process(false)              # (the match stands still: the test says who fights)
	check(Sfx.world == g, "the match is told")
	_go(8.0)
	check(_track().begins_with("music_calm"), "a match: calm music (%s)" % _track())
	var order := []
	for i in 30:
		order.append(_track())
		Sfx.music.stop()
		Sfx._track_over(Sfx.music)
		var gap: float = Sfx._gap_left
		check(gap >= 20.0 and gap <= 60.0, "20-60 s of quiet between tracks (%.0f)" % gap)
		_go(gap - 1.0)
		check(_track() == "", "(quiet)")
		_go(1.5)
	var rep := 0
	var used := {}
	for i in order.size():
		used[order[i]] = true
		rep += int(i > 0 and order[i] == order[i - 1])
	check(rep == 0 and used.size() == 3, "all calm tracks, none twice running (%s)" % [order.slice(0, 7)])
	_go(5.0, 5)
	_go(20.0, 0)
	check(_track().begins_with("music_calm"), "a short skirmish changes nothing")
	_go(30.0, 1)
	check(_track().begins_with("music_calm"), "nor does one man in trouble")
	_go(9.0, 6)
	check(_track().begins_with("music_battle"), "a real fight: battle music (%s)" % _track())
	check(Sfx._players.all(func(p): return p.playing), "over the calm one, fading away")
	_go(5.0, 6)
	check(Sfx._players.filter(func(p): return p.playing).size() == 1, "which is then gone")
	_go(15.0, 0)
	_go(3.0, 4)
	_go(15.0, 0)
	check(_track().begins_with("music_battle"), "a lull in the fight: the battle music stays")
	_go(12.0, 0)
	check(_track().begins_with("music_calm"), "20 s after the fight: calm again (%s)" % _track())
	_go(4.0)
	Sfx.play("victory")
	_go(1.5)
	check(Sfx.music.volume_db < -5.0, "the music makes room for the victory (%.1f)" % Sfx.music.volume_db)
	Sfx._duck_until = -1.0
	_go(5.0)
	check(Sfx.music.volume_db > -0.1, "and comes back")
	# what stands in
	_files(["music_calm_1", "music_calm_2"], 100.0)
	_fresh_music()
	_go(8.0)
	var t := _track()
	_go(15.0, 9)
	check(t != "" and _track() == t and Sfx.mood == "battle", "no battle music: the calm track plays on (%s)" % _track())
	_files(["music_1", "music_2"], 100.0)
	_fresh_music()
	_go(8.0)
	check(_track() in ["music_1", "music_2"], "only the old files: those (%s)" % _track())
	_files([])
	_fresh_music()
	_go(30.0, 9)
	check(_track() == "", "no music at all: quiet, and no error")

	# --- nature
	_files(["amb_day", "amb_desert", "amb_water", "amb_winter"], 5.0)
	var a: Dictionary = Sfx.amb_levels({"winter": false, "desert": false, "water": 0.0, "zoom": 2.0})
	var b: Dictionary = Sfx.amb_levels({"winter": false, "desert": true, "water": 0.3, "zoom": 2.0})
	var c: Dictionary = Sfx.amb_levels({"winter": true, "desert": false, "water": 0.0, "zoom": 2.0})
	check(a.has("amb_day") and a.amb_water == 0.0, "by day (%s)" % a)
	check(b.has("amb_desert") and not b.has("amb_day") and b.amb_water > 0.5, "desert, water in view (%s)" % b)
	check(c.amb_winter > 0.5 and c.amb_day < 0.3, "winter (%s)" % c)
	var scene: Dictionary = g.sound_scene()
	check(scene.has("water") and scene.zoom > 0.0, "the match says what is in view (%s)" % scene)
	_go(6.0)
	check(Sfx._amb.has("amb_day") and Sfx._amb["amb_day"].p.playing, "nature sounds in a match")
	Settings.set_v("vol_ambience", 0.25)
	Settings.set_v("vol_effects", 0.8)
	check(absf(AudioServer.get_bus_volume_db(AudioServer.get_bus_index("Ambience")) - linear_to_db(0.2)) < 0.01, "their volume: a part of the effects'")
	Settings.set_v("vol_ambience", 0.0)
	check(AudioServer.is_bus_mute(AudioServer.get_bus_index("Ambience")), "off at 0")
	Settings.set_v("vol_ambience", 0.5)
	check("vol_ambience" in SettingsPanel.TAB_KEYS["Audio"], "Settings > Audio puts it back too")

	# --- a real fight, seen by the game itself
	Sfx.streams = _was.streams
	Sfx._files = _was.files
	Sfx.sort_files()
	Sfx._fight_n = -1
	run(25)
	check(Sfx._fight_n == 0, "peace: nobody of mine in a fight (%d)" % Sfx._fight_n)
	Sfx.counts.clear()
	checks = false                    # (their health is above what the rules allow)
	var heard := []
	for i in 6:
		heard.append(unit("spearman", 2 + i % 3, 2 + i / 3).id)
		unit("spearman", 5 + i % 3, 2 + i / 3, 1 - me)
	for id in heard:
		s.ents[id]["hp"] = 100000      # (so that it lasts)
	for id in s.active:
		if s.ents[id].owner == 1 - me:
			s.ents[id]["hp"] = 100000
	g.cam.position = g.unit_screen(s.ents[heard[0]])
	var most_n := 0
	for i in 12:
		run(10)
		most_n = maxi(most_n, Sfx._fight_n)
	check(most_n >= 3, "six of mine fighting six others: seen as a fight (%d)" % most_n)
	check(int(Sfx.counts.get("melee", 0)) > 0, "and heard (%s)" % Sfx.counts)

	# --- what it costs: 4000 units of mine at work on screen
	var ids := []
	var acts := PackedInt64Array()
	var idle: int = unit("villager", 1, 1).id
	await frame(g)
	for i in 4000:
		ids.append(idle)              # (the dearest for the fight watch: it stops looking once there clearly is one)
		acts.append(heard[i % 6])
		acts.append(1 + i % 2)
	g._mine = ids
	var us := {}
	for what in ["acts", "fight", "mixer", "scene"]:
		var best := 1 << 30
		for turn in 8:                       # (the best of eight: the machine is busy with other tests too)
			var t0 := Time.get_ticks_usec()
			for i in 30:
				match what:
					"acts":
						Sfx._last.clear()        # (as if nothing had played lately: the dearest case)
						g._play_acts(acts, true, true)
					"fight": g._watch_fight()
					"mixer": Sfx._process(0.0001)
					"scene": g.sound_scene()
			best = mini(best, Time.get_ticks_usec() - t0)
		us[what] = best / 30
	print("cost with 4000 units, microseconds: sounds %d and fight %d a step (0.1 s), mixer %d a frame, scene %d a second" % [us.acts, us.fight, us.mixer, us.scene])
	check(us.acts < 1500 and us.fight < 1500 and us.mixer < 300 and us.scene < 1500, "cheap (%s)" % us)

	# --- back at the menu
	main._back_to_menu()
	await get_tree().process_frame
	await get_tree().process_frame
	check(Sfx.world == null, "the match is over")
	_go(0.1)
	check(Sfx.mood == "menu", "the menu's mood")
	_go(6.0)
	check(Sfx._amb.values().all(func(r): return not r.p.playing), "no nature on the menu")
	finish("audio_qa")
