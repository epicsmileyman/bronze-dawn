extends "res://tests/kit.gd"
## Fed units heal (game.json "regen"): starving villagers stop losing health and recover once there's
## food again; troops (any player's) heal too, but not right after being hit.
func _ready() -> void:
	await start({"seed": 31}, 1)
	var rg: Dictionary = Mods.data.game.regen
	var pct := int(rg.percent_per_minute)
	check(pct > 0, "regen is on (%d%% of max HP per minute)" % pct)
	for i in 2:
		building("house")
	var v := unit("villager", 3, 3)
	var sp := unit("spearman", 4, 3)
	var foe_slot := 1
	var foe := s.spawn_unit(foe_slot, "axeman", s.start_tiles[foe_slot].x + 3, s.start_tiles[foe_slot].y + 3)
	# 1. starving: no healing, health keeps going down
	give({"food": 0})
	for i in 30:
		if s.players[me].starving:
			break
		give({"food": 0})
		run(20)
	check(s.players[me].starving, "no food: starving")
	v.hp = 15
	for i in 5:
		give({"food": 0})
		run(20)
	check(v.hp <= 15, "starving villagers don't heal (hp %d)" % v.hp)
	check(not s.regen_active(v), "regen off while starving")
	# 2. food again: they heal back, slowly
	give({"food": 3000})
	for i in 30:
		if not s.players[me].starving:
			break
		run(20)
	run(20)
	check(not s.players[me].starving, "fed again")
	var h0: int = v.hp
	var t0: int = s.tick
	run(600)                       # one minute
	var expect: int = h0 + s.max_hp(v) * pct / 100
	check(v.hp >= mini(s.max_hp(v), expect - 2) and v.hp <= mini(s.max_hp(v), expect + 2), "a fed villager heals about %d%% per minute: %d -> %d (expected ~%d)" % [pct, h0, v.hp, expect])
	run(1800)
	check(v.hp == s.max_hp(v), "...back to full health in time (%d/%d)" % [v.hp, s.max_hp(v)])
	# 3. troops heal too, on every side, but not while being hit
	sp.hp = 20
	foe.hp = 20
	run(300)
	check(sp.hp > 20, "my spearman heals (%d)" % sp.hp)
	check(foe.hp > 20 or s.players[foe_slot].starving, "the other player's axeman heals too (%d)" % foe.hp)
	sp.hp = 20
	sp.hurt = s.tick               # just hit
	run(50)
	check(sp.hp == 20, "no healing right after a hit (%d)" % sp.hp)
	run(150)
	check(sp.hp > 20, "...healing again a while after (%d)" % sp.hp)
	finish("regen_qa")
