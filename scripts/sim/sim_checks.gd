class_name SimChecks
extends RefCounted
## Rules about the game state that must ALWAYS hold. Breaking one means a bug, caught on the tick it
## happens instead of minutes later when something looks wrong. Read-only: never changes the sim.
##
## Where they run:
##   * every tick in tests made with tests/kit.gd (run()), and in tests/invariants_qa
##   * replay viewer with CHECKS=1: every tick, prints the first tick + entity that broke a rule
##   * in real games every 10 s (game.gd): the first time each rule breaks it's written to the log,
##     which F9 bug reports include
## Add a rule here when a bug is found that a rule would have caught.

const STATES := ["drown", "idle", "move", "attack", "gather", "return", "build", "garrison", "inside", "cannibal", "feast", "retire", "craft"]
const MAX_REPORT := 20


## Returns the broken rules as "rule: #id type: detail" lines (empty = all good).
## deep=false skips the whole-map occupancy scan. part/parts: only check the units and buildings whose
## id % parts == part (and the list rules only in part 0), so live games can spread the work out.
static func run(s: Sim, deep := true, part := 0, parts := 1) -> Array:
	var out := []
	if part != 0:
		return _entities(s, out, part, parts)
	# --- players
	for p in s.players:
		for r in p.res:
			if int(p.res[r]) < 0:
				out.append("negative resource: player %d %s = %d" % [p.slot, r, int(p.res[r])])
	# --- entity lists: order and active in creation order, active = every unit and building
	var prev := -1
	for id in s.order:
		if id <= prev:
			out.append("order not ascending at #%d" % id)
			break
		prev = id
	if s.order.size() != s.ents.size():
		out.append("order has %d ids but ents has %d" % [s.order.size(), s.ents.size()])
	prev = -1
	var n_active := 0
	for id in s.active:
		if id <= prev:
			out.append("active not ascending at #%d" % id)
			break
		prev = id
		if not s.ents.has(id):
			out.append("active lists #%d which doesn't exist" % id)
	for id in s.order:
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty():
			out.append("order lists #%d which doesn't exist" % id)
			continue
		if e.k == "u" or e.k == "b":
			n_active += 1
	if n_active != s.active.size():
		out.append("active has %d ids but there are %d units+buildings" % [s.active.size(), n_active])
	if out.size() >= MAX_REPORT:
		return out
	_entities(s, out, part, parts)
	# --- occupancy: every marked tile belongs to something that exists
	if deep and out.size() < MAX_REPORT:
		for i in s.occ.size():
			var o := s.occ[i]
			if o != 0 and not s.ents.has(o):
				out.append("tile %d,%d blocked by #%d which doesn't exist" % [i % s.N, i / s.N, o])
				if out.size() >= MAX_REPORT:
					break
	return out


## Per unit / building rules.
static func _entities(s: Sim, out: Array, part: int, parts: int) -> Array:
	var n_players := s.players.size()
	var lim := s.N * Sim.M
	for id in s.active:
		if parts > 1 and id % parts != part:
			continue
		var e: Dictionary = s.ents.get(id, {})
		if e.is_empty():
			continue
		var tag := "#%d %s" % [id, e.type]
		var hp := int(e.hp)
		var mx := int(s.max_hp(e))
		if hp <= 0:
			out.append("alive with hp %d: %s" % [hp, tag])
		elif hp > mx:
			out.append("hp above max (%d/%d): %s" % [hp, mx, tag])
		if int(e.owner) < -1 or int(e.owner) >= n_players:
			out.append("bad owner %d: %s" % [int(e.owner), tag])
		if e.k == "u":
			if int(e.x) < 0 or int(e.y) < 0 or int(e.x) >= lim or int(e.y) >= lim:
				out.append("off the map (%d,%d): %s" % [int(e.x), int(e.y), tag])
			elif not e.st in STATES:
				out.append("unknown state '%s': %s" % [e.st, tag])
			elif e.st == "inside":
				out.append("garrisoned unit still on the map: %s" % tag)
			else:
				var tx := int(e.x) / Sim.M
				var ty := int(e.y) / Sim.M
				var o := s.occ[s.idx(tx, ty)]
				var w: Dictionary = s.ents.get(o, {})
				# (a building still going up can be walked through; a finished bridge is walked on)
				if not w.is_empty() and w.k == "b" and w.done and not s.bdef(w).get("bridge", false) and not s.bdef(w).get("walkable", false) \
						and not (s.bdef(w).get("gate", false) and s.side_of(int(w.owner)) == s.side_of(int(e.owner))):
					out.append("unit inside building #%d %s: %s at %d,%d (%s)" % [o, w.type, tag, tx, ty, e.st])
			if int(e.get("carry_n", 0)) < 0:
				out.append("negative carry %d: %s" % [int(e.carry_n), tag])
		else:
			if e.get("queue", []).size() > 5:
				out.append("queue of %d (max 5): %s" % [e.queue.size(), tag])
			var n := s.size_of(e)
			for y in range(int(e.ty), int(e.ty) + n):
				for x in range(int(e.tx), int(e.tx) + n):
					if not s.inb(x, y) or s.occ[s.idx(x, y)] != id:
						out.append("footprint tile %d,%d not marked as %s" % [x, y, tag])
						break
			for g in e.get("garrison", []):
				if typeof(g) != TYPE_DICTIONARY or g.get("st", "") != "inside" or s.ents.has(int(g.id)):
					out.append("bad garrison entry in %s" % tag)
					break
			# (s.claims also lists villagers still walking there: they're turned away on arrival)
			var mw := int(s.bdef(e).get("max_workers", 0))
			if mw > 0 and e.done:
				var working := 0
				for uid in s.claims.get(id, []):
					var u: Dictionary = s.ents.get(uid, {})
					if not u.is_empty() and u.st == "gather" and int(u.tgt) == id and int(u.timer) > 0 and u.path.is_empty():
						working += 1
				if working > mw:
					out.append("%d villagers working a field for %d: %s" % [working, mw, tag])
		if out.size() >= MAX_REPORT:
			return out
	return out
