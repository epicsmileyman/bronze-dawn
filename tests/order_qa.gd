extends "res://tests/kit.gd"
## Regressions found by the rule checks (2026-12-05):
##  * destroying one half of a gate left the other half "half removed" (in active, not in ents),
##    which crashed the population count
##  * units let out of a tower went to the end of the unit list instead of back in id order
func _ready() -> void:
	await start({"seed": 12}, 0)
	var st := start_tile()
	var g0: Dictionary = s._spawn_gate(me, "wood_gate", _two_free(st + Vector2i(6, 8)), true)
	var g1: Dictionary = s.ents.get(int(g0.get("pair", 0)), {})
	check(not g1.is_empty(), "a two-piece gate")
	s.kill(g0)
	check(not s.ents.has(g0.id) and not s.ents.has(g1.id), "both halves gone")
	check(not s.active.has(g0.id) and not s.active.has(g1.id) and not s.order.has(g1.id), "no half-removed piece left in the lists")
	check(SimChecks.run(s).is_empty(), "rules hold after a gate falls: %s" % [SimChecks.run(s)])
	# a gate dying in battle (both halves hit in the same tick)
	var h0: Dictionary = s._spawn_gate(me, "wood_gate", _two_free(st + Vector2i(6, 12)), true)
	var h1: Dictionary = s.ents[int(h0.pair)]
	h0.hp = 0
	h1.hp = 0
	s.dying[h0.id] = true
	s.dying[h1.id] = true
	run(2)
	check(not s.ents.has(h0.id) and not s.ents.has(h1.id), "a gate destroyed in battle goes completely")

	# tower: archers go in, come out, and the lists stay in id order
	var tw := building("wood_tower")
	var a1 := unit("archer", 2, 6)
	var later := unit("villager", 3, 6)        # made after the archer: a higher id
	cmd({"t": "garrison", "ids": [a1.id], "tgt": tw.id})
	run(150)
	check(tw.get("garrison", []).any(func(u): return u.id == a1.id), "the archer went into the tower")
	s.eject(tw)
	var sorted_a := s.active.duplicate()
	sorted_a.sort()
	var sorted_o := s.order.duplicate()
	sorted_o.sort()
	check(s.active == sorted_a and s.order == sorted_o, "units let out of a tower go back in id order")
	check(s.active.find(a1.id) < s.active.find(later.id), "the archer is before the villager made after it")
	finish("order_qa")


func _two_free(near: Vector2i) -> Array:
	for r in 20:
		for dy in range(-r, r + 1):
			for dx in range(-r, r + 1):
				var a := near + Vector2i(dx, dy)
				if s.area_free(a.x - 1, a.y - 1, 4):
					return [a, a + Vector2i(1, 0)]
	return []
