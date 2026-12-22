extends "res://tests/kit.gd"
## Alerts (UI-1): the houses full, a material run out (named), each once per time it happens.

var peer := 0


var heard: Array = []       # every message so far (the list on screen drops them after 6 s, or when there are more than 6)


func _count(txt: String) -> int:
	_hear()
	return heard.filter(func(m): return txt in str(m[0])).size()


func _hear() -> void:
	for m in g.messages:
		if not heard.any(func(h): return is_same(h, m)):
			heard.append(m)


func _process(_d: float) -> void:
	if g != null and is_instance_valid(g):
		_hear()


func _ready() -> void:
	process_priority = -100          # (before the HUD, which drops the old ones)
	await start()
	for p in s.peer_slot:
		if s.peer_slot[p] == me:
			peer = p
	g.messages.clear()
	heard.clear()
	# a failed action names the material
	s.players[me].res.wood = 10
	sync_view()     # (multi-core: the message is worked out from what is on screen, a step later)
	var t: String = g.shortage_text(s.build_cost(me, "house"))
	check("wood" in t and "20 more" in t, "a failed build says which material and how much (%s)" % t)
	# the houses fill up: one alert, not one a tick
	give({"food": 5000, "wood": 5000})
	var tc := building("town_center", true)
	s._update_pop()
	while s.players[me].pop < s.players[me].pop_cap:
		unit("villager", 1, 1)
		s._update_pop()
	run(60)
	await wait_for(g, func(): return _count("houses are full") >= 1)      # (multi-core: told some frames after the step)
	check(_count("houses are full") == 1, "the houses full: told once (%d)" % _count("houses are full"))
	run(100)
	await pause(g, 0.3)
	check(_count("houses are full") == 1, "and not again while they stay full (%d)" % _count("houses are full"))
	# auto-training stalls for want of food: told once, naming it
	building("house", true)
	building("house", true)
	s._update_pop()
	s.players[me].res.food = 0
	s.apply_cmd(peer, {"t": "auto_train", "b": tc.id, "u": "villager"})
	run(80)
	await wait_for(g, func(): return _count("out of food") >= 1)
	check(_count("out of food") == 1, "auto-training stalled: 'out of food', once (%d)" % _count("out of food"))
	run(100)
	await pause(g, 0.3)
	check(_count("out of food") == 1, "not repeated while it stays stalled (%d)" % _count("out of food"))
	# cleared, then it happens again (after the cooldown): told again
	s.players[me].res.food = 3000
	run(30)
	# (the game has to have seen that there is food again, or running out is no news: with multi-core it looks in a
	# frame of its own after the step, and steps made by hand have no frames between them)
	check(await wait_for(g, func(): return not g._alerting.has("auto:food")), "food again: the alert is over")
	s.players[me].res.food = 0
	g._alert_ms.clear()
	var t0 := s.tick
	while str(tc.get("auto_wait", "")) != "food" and s.tick - t0 < Sim.TPS * 120:
		run(20)
	run(30)
	await wait_for(g, func(): return _count("out of food") >= 2)
	check(_count("out of food") == 2, "when it happens again, told again (%d)" % _count("out of food"))
	# can be switched off
	Settings.set_v("shortage_alerts", false)
	g._alerting.clear()
	g._alert_ms.clear()
	var n: int = _count("out of food") + _count("houses are full")
	run(40)
	await pause(g, 0.3)
	check(_count("out of food") + _count("houses are full") == n, "switched off in Settings: no alerts")
	Settings.set_v("shortage_alerts", true)
	finish("alerts_qa")
