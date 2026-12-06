extends "res://tests/kit.gd"
## Auto-train (AUTO-1/2): village center villagers, barracks and archery range troops. Keeps training
## while it can, holds off when the houses are full or a material runs short, then carries on.
## OUT=<prefix> saves a picture of the panel.

var peer := 0


func _ready() -> void:
	await start()
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	var tc: Dictionary = {}
	for id in s.buildings_of(me):
		if s.bdef(s.ents[id]).get("is_capital", false):
			tc = s.ents[id]
	if tc.is_empty():
		tc = building("town_center", true)
	give({"food": 2000, "wood": 2000, "clay": 2000, "metal": 2000, "leather": 2000})
	for i in 3:
		building("house", true)
	s.recompute(me)
	s._update_pop()
	# AUTO-1
	s.apply_cmd(peer, {"t": "auto_train", "b": tc.id, "u": "villager"})
	check(str(tc.get("auto", "")) == "villager", "auto-train switched on at the village center")
	var pop0: int = s.players[me].pop
	var t0 := s.tick
	while s.tick - t0 < Sim.TPS * 400 and s.players[me].pop < s.players[me].pop_cap:
		run(50)
	run(Sim.TPS * 30)
	check(s.players[me].pop == s.players[me].pop_cap and s.players[me].pop > pop0, "villagers keep coming until the houses are full (%d/%d, from %d)" % [s.players[me].pop, s.players[me].pop_cap, pop0])
	check(tc.queue.is_empty() and str(tc.get("auto_wait", "")) == "housing", "then it holds off, nothing paid for (%s, %d queued)" % [tc.get("auto_wait", ""), tc.queue.size()])
	await _panel(tc, "auto_tc")
	# a new house: it carries on by itself
	building("house", true)
	s._update_pop()
	var pop1: int = s.players[me].pop
	run(Sim.TPS * 40)
	check(s.players[me].pop > pop1, "a new house: it carries on (%d -> %d)" % [pop1, s.players[me].pop])
	s.apply_cmd(peer, {"t": "auto_train", "b": tc.id, "u": ""})
	check(str(tc.get("auto", "")) == "", "and can be switched off")
	finish("auto_qa")


func _count(u: String) -> int:
	var n := 0
	for id in s.active:
		var e: Dictionary = s.ents[id]
		if e.k == "u" and e.owner == me and (e.type == u or str(s.udef(e).get("upgraded_from", "")) == u):
			n += 1
	return n


func _panel(b: Dictionary, name: String) -> void:
	g.selected = [b.id]
	g.hud._sig = ""
	g.cam.position = g.iso(b.tx + 1, b.ty + 1)
	for i in 5:
		await get_tree().process_frame
	var ab: Button = null
	for c in g.hud.buttons.get_children():
		if c is Button and c.has_meta("auto_train") and not c.is_queued_for_deletion():
			ab = c
	check(ab != null, "the %s panel has an Auto-train button" % s.bdef(b).get("name", b.type))
	if OS.get_environment("OUT") != "":
		get_viewport().get_texture().get_image().save_png("%s_%s.png" % [OS.get_environment("OUT"), name])
