extends Node
## Lobby + lockstep message passing.
##
## Everyone runs the same simulation. Each player only sends the commands
## they gave (move, build, train...) tagged with the tick they apply on;
## the game waits until it has every player's commands for a tick.

signal lobby_changed
signal game_started(seed: int)
signal status(msg: String)
signal cmds_received(peer: int, tick: int, cmds: Array)
signal checksum_received(peer: int, tick: int, value: int)
signal hashes_received(peer: int, tick: int, hashes: PackedInt64Array)   # desync diagnosis
signal peer_left(peer: int)
signal codes_changed
signal connection_lost(reason: String)
## Someone tried to join with a different game version. out_of_date: it's this player's game that's
## older (they should update); other: who's on the other side ("the host" or the joining player's name).
signal version_mismatch(mine: String, theirs: String, out_of_date: bool, other: String)

const PORT := 7777
var VERSION := OS.get_environment("BD_FAKE_VERSION") if OS.get_environment("BD_FAKE_VERSION") != "" \
		else str(ProjectSettings.get_setting("application/config/version", "0"))   # friends must match (fake: tests)
const MAX_PLAYERS := 8

var players: Dictionary = {}   # peer id -> {name, civ, ai?, difficulty?}
var pings: Dictionary = {}     # peer id -> round-trip time to the host in ms (host shares it with everyone)
var _ping_timer := 0.0
var settings: Dictionary = {}  # map, size, resources, start_res, seed (chosen by the host)
var my_name := "Player"
var in_game := false
var online := false

# ---- invite codes
# A code is the host's address (IPv4 + port + a check byte) written in 12
# easy-to-read characters. Nothing is sent to any outside server: the
# friend's game decodes it and connects straight to the host's PC.
const CODE_ALPHABET := "23456789ABCDEFGHJKLMNPQRSTUVWXYZ"
var invite_code := ""      # works over the internet (router port opened by UPnP)
var lan_code := ""         # works on the same Wi-Fi / network
var vpn_code := ""         # works over Tailscale / ZeroTier style virtual LANs
var upnp_state := ""       # "", "working", "ok", or an error message
var _upnp: UPNP
var _upnp_thread: Thread
var _upnp_threads := {}    # attempt -> its port-opening thread (a quick leave and re-host can overlap two)
var _attempt := 0          # bumped by every host/join/leave: late answers from an older attempt are ignored
var _port_mapped := false


func _ready() -> void:
	if multiplayer.peer_connected.is_connected(_on_peer_connected):
		return
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected)
	multiplayer.connection_failed.connect(func(): status.emit("Could not connect."); leave())
	multiplayer.server_disconnected.connect(func():
		var was_in_game := in_game
		leave()
		status.emit("The host left the game.")
		if was_in_game:
			connection_lost.emit("The host left the game."))


## Players are ordered: humans by join order (host first), then computers.
## Order of slots in a match: teammates sit next to each other (so they start side by side),
## then everyone on their own; within that, the lobby order.
static func play_order(a: int, b: int) -> bool:
	var ta := int(Net.players.get(a, {}).get("team", 0))
	var tb := int(Net.players.get(b, {}).get("team", 0))
	var ka := ta if ta > 0 else 100
	var kb := tb if tb > 0 else 100
	if ka != kb:
		return ka < kb
	return slot_order(a, b)


static func slot_order(a: int, b: int) -> bool:
	if (a < 0) != (b < 0):
		return a > 0
	return absi(a) < absi(b)


func _process(delta: float) -> void:
	if not _lag_queue.is_empty():
		_flush_lagged()
	if not online or not (multiplayer.multiplayer_peer is ENetMultiplayerPeer):
		return
	_ping_timer += delta
	if _ping_timer < 1.0:
		return
	_ping_timer = 0.0
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if is_host():
		var table := {1: 0}
		for id in multiplayer.get_peers():
			var pp := enet.get_peer(id)
			if pp:
				table[id] = int(pp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))
		pings = table
		recv_pings.rpc(table)
	else:
		# our own link to the host is measured directly; the others come from the host
		var hp := enet.get_peer(1)
		if hp:
			pings[my_id()] = int(hp.get_statistic(ENetPacketPeer.PEER_ROUND_TRIP_TIME))


@rpc("authority", "unreliable")
func recv_pings(table: Dictionary) -> void:
	var mine = pings.get(my_id())
	pings = table
	if mine != null:
		pings[my_id()] = mine


## Ping to show for a player: ms, or -1 if unknown / not a human player.
func ping_of(peer: int) -> int:
	if peer < 0 or not online:
		return -1
	return int(pings.get(peer, -1))


func my_id() -> int:
	return multiplayer.get_unique_id()


func is_host() -> bool:
	return multiplayer.is_server()


func single_player(name: String) -> void:
	leave()
	my_name = name
	online = false
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players = {1: {"name": name, "civ": _default_civ(), "color": 0}}
	_default_settings()
	lobby_changed.emit()


# The benchmark's two-computer game: both copies are on this PC, so the port is opened for this PC
# only (Windows Firewall then has nothing to ask about) and the router is left alone.
# The tests run with BD_THIS_PC_ONLY=1 (tools/check.sh, tools/testkit): the same for every game they host.
var lan_only := OS.get_environment("BD_THIS_PC_ONLY") == "1"
func host(name: String) -> int:
	leave()
	my_name = name
	var peer := ENetMultiplayerPeer.new()
	if lan_only:
		peer.set_bind_ip("127.0.0.1")
	var err := peer.create_server(PORT, MAX_PLAYERS - 1)
	if err != OK:
		status.emit("Could not host on port %d (is it already in use?)" % PORT)
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	players = {1: {"name": name, "civ": _default_civ(), "color": 0}}
	_default_settings()
	_make_local_codes()
	status.emit("Lobby open. Share your invite code with friends.")
	if not lan_only:
		_start_upnp()
	lobby_changed.emit()
	return OK


func join(code_or_ip: String, name: String) -> int:
	var ip := code_or_ip.strip_edges()
	var port := PORT
	var hp := _split_host_port(ip)
	if not hp.is_empty():
		ip = hp.ip
		port = hp.port
	elif not ip.is_valid_ip_address():
		var d := decode_code(ip)
		if d.is_empty():
			status.emit("That code isn't valid. Check for typos (codes look like K7QM-3XPA-9TRD).")
			return ERR_INVALID_PARAMETER
		ip = d.ip
		port = d.port
	leave()
	my_name = name
	var peer := ENetMultiplayerPeer.new()
	var err := peer.create_client(ip, port)
	if err != OK:
		status.emit("Could not start connection.")
		return err
	multiplayer.multiplayer_peer = peer
	online = true
	status.emit("Joining lobby...")
	var attempt := _attempt
	get_tree().create_timer(10.0).timeout.connect(func():
		if attempt == _attempt and online and players.is_empty() and multiplayer.multiplayer_peer is ENetMultiplayerPeer \
				and multiplayer.multiplayer_peer.get_connection_status() != MultiplayerPeer.CONNECTION_CONNECTED:
			status.emit("Couldn't reach that lobby. If the host is on T-Mobile Home Internet, Starlink or a phone hotspot, nobody can connect in to them: they need a playit.gg tunnel (Use tunnel in their lobby) or Tailscale - or someone with regular home internet hosts instead.")
			leave())
	return OK


func leave() -> void:
	_attempt += 1
	_close_port()
	invite_code = ""
	lan_code = ""
	vpn_code = ""
	upnp_state = ""
	blocked = false
	codes_changed.emit()
	if multiplayer.multiplayer_peer and not (multiplayer.multiplayer_peer is OfflineMultiplayerPeer):
		multiplayer.multiplayer_peer.close()
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	players = {}
	pings = {}
	in_game = false
	online = false
	lobby_changed.emit()


func _default_civ() -> String:
	var civs: Array = Mods.data.civs.keys()
	return civs[0] if civs.size() > 0 else ""


func _on_connected() -> void:
	hello.rpc_id(1, my_name, Mods.content_hash, VERSION)


func _on_peer_connected(_id: int) -> void:
	pass


func _on_peer_disconnected(id: int) -> void:
	if players.has(id):
		var n: String = players[id].name
		players.erase(id)
		status.emit("%s left." % n)
		peer_left.emit(id)
		if is_host() and not in_game:
			sync_lobby.rpc(players, settings)
		lobby_changed.emit()


# ------------------------------------------------------------------ lobby rpcs
@rpc("any_peer", "reliable")
func hello(name: String, mod_hash: String, ver: String) -> void:
	if not is_host():
		return
	var sid := multiplayer.get_remote_sender_id()
	var reason := ""
	if ver != VERSION:
		# (the wording carries both versions: the joining game reads them back out, and older games,
		# which don't know to, still show it as it is)
		reason = "Your game version doesn't match the host's (host v%s, you v%s). Please update the game." % [VERSION, ver]
		if _newer(ver, VERSION):
			version_mismatch.emit(VERSION, ver, true, name)
		else:
			status.emit("%s couldn't join: their game is out of date (v%s, you have v%s)." % [name, ver, VERSION])
	elif mod_hash != Mods.content_hash:
		reason = "Your mods don't match the host's. Install the same mods (host mod hash %s, yours %s)." % [Mods.content_hash, mod_hash]
	elif in_game:
		reason = "That game has already started."
	elif players.size() >= MAX_PLAYERS:
		reason = "The lobby is full."
	if reason != "":
		rejected.rpc_id(sid, reason)
		get_tree().create_timer(0.5).timeout.connect(func():
			if multiplayer.multiplayer_peer is ENetMultiplayerPeer:
				(multiplayer.multiplayer_peer as ENetMultiplayerPeer).disconnect_peer(sid))
		return
	players[sid] = {"name": name, "civ": _default_civ(), "color": _free_color()}
	sync_lobby.rpc(players, settings)
	lobby_changed.emit()


@rpc("authority", "reliable")
func rejected(reason: String) -> void:
	# a version mismatch: work out whose game is older (games before 1.1 called themselves 0.1.0)
	var re := RegEx.create_from_string("host v?([0-9][0-9.]*), you v?([0-9][0-9.]*)")
	var m := re.search(reason)
	if m != null:
		var host_v := m.get_string(1)
		var old := _newer(host_v, VERSION)
		version_mismatch.emit(VERSION, host_v, old, "the host")
		if old:
			reason = "Your game version doesn't match the host's (you have v%s, the host has v%s). Please update the game." % [VERSION, host_v]
		else:
			reason = "The host's game is out of date (v%s, you have v%s). Ask them to update." % [host_v, VERSION]
	status.emit(reason)
	leave()


## Is version a newer than b? (1.10 is newer than 1.9)
static func _newer(a: String, b: String) -> bool:
	var pa := a.trim_prefix("v").split(".")
	var pb := b.trim_prefix("v").split(".")
	for i in maxi(pa.size(), pb.size()):
		var x := int(pa[i]) if i < pa.size() else 0
		var y := int(pb[i]) if i < pb.size() else 0
		if x != y:
			return x > y
	return false


@rpc("authority", "reliable")
func sync_lobby(p: Dictionary, gs: Dictionary) -> void:
	players = p
	settings = gs
	status.emit("Connected. Waiting for the host to start.")
	lobby_changed.emit()


func set_civ(civ: String) -> void:
	if is_host():
		players[1].civ = civ
		if online:
			sync_lobby.rpc(players, settings)
		lobby_changed.emit()
	else:
		req_civ.rpc_id(1, civ)


@rpc("any_peer", "reliable")
func req_civ(civ: String) -> void:
	var sid := multiplayer.get_remote_sender_id()
	if is_host() and players.has(sid) and Mods.data.civs.has(civ):
		players[sid].civ = civ
		sync_lobby.rpc(players, settings)
		lobby_changed.emit()


func add_ai() -> void:
	if not is_host() or players.size() >= MAX_PLAYERS:
		return
	var n := 1
	while players.has(-n):
		n += 1
	var civs: Array = Mods.data.civs.keys()
	players[-n] = {"name": "Computer %d" % n, "civ": civs[n % civs.size()] if civs.size() else "", "ai": true, "difficulty": "normal",
		"color": _free_color()}
	if online:
		sync_lobby.rpc(players, settings)
	lobby_changed.emit()


func remove_ai(id: int = 0) -> void:
	if not is_host():
		return
	if id == 0:
		var ids: Array = players.keys()
		ids.sort()
		if ids.size() == 0 or ids[0] >= 0:
			return
		id = ids[0]
	if id < 0 and players.has(id):
		players.erase(id)
		_broadcast()


# ------------------------------------------------------------------ player colours
## The palette colour this player picked (an index into team_colors).
func color_index(peer: int) -> int:
	return int(players.get(peer, {}).get("color", 0))


func color_of(peer: int) -> Color:
	return Mods.palette_color(color_index(peer))


func color_taken(i: int, except_peer: int) -> bool:
	for p in players:
		if p != except_peer and int(players[p].get("color", -1)) == i:
			return true
	return false


func _free_color() -> int:
	for i in Mods.palette_size():
		if not color_taken(i, 0):
			return i
	return 0


## Pick a colour: for yourself, or (host only) for a computer player. Each colour can only be used once.
func set_color(peer: int, i: int) -> void:
	if is_host():
		if players.has(peer) and (peer == 1 or peer < 0) and i >= 0 and i < Mods.palette_size() and not color_taken(i, peer):
			players[peer].color = i
			_broadcast()
	elif peer == my_id():
		req_color.rpc_id(1, i)


@rpc("any_peer", "reliable")
func req_color(i: int) -> void:
	var sid := multiplayer.get_remote_sender_id()
	if is_host() and players.has(sid) and i >= 0 and i < Mods.palette_size() and not color_taken(i, sid):
		players[sid].color = i
		_broadcast()


# ------------------------------------------------------------------ teams
const MAX_TEAMS := 4


func team_of(peer: int) -> int:
	return int(players.get(peer, {}).get("team", 0))


## Pick a team (0 = no team): for yourself, or (host only) for a computer player.
func set_team(peer: int, t: int) -> void:
	if t < 0 or t > MAX_TEAMS:
		return
	if is_host():
		if players.has(peer) and (peer == 1 or peer < 0):
			players[peer].team = t
			_broadcast()
	elif peer == my_id():
		req_team.rpc_id(1, t)


@rpc("any_peer", "reliable")
func req_team(t: int) -> void:
	var sid := multiplayer.get_remote_sender_id()
	if is_host() and players.has(sid) and t >= 0 and t <= MAX_TEAMS:
		players[sid].team = t
		_broadcast()


## A game needs at least two sides. Returns why it can't start, or "" if it can.
func teams_problem() -> String:
	if players.size() < 2:
		return ""
	var sides := {}
	for p in players:
		var t := team_of(p)
		sides[t if t > 0 else -1000 - p] = true
	return "Everyone is on the same team. Put someone on another team (or No team)." if sides.size() < 2 else ""


func set_ai_difficulty(id: int, diff: String) -> void:
	if is_host() and players.has(id) and id < 0:
		players[id].difficulty = diff
		_broadcast()


func _default_settings() -> void:
	settings = {"map": "river", "size": "medium", "resources": "normal", "start_res": "standard", "seasons": "10", "disasters": "off", "pop_limit": "150", "fog": "explored", "slavery": "off",
		"seed": randi() % 1000000000}


func set_setting(key: String, value) -> void:
	if not is_host():
		return
	settings[key] = value
	_broadcast()


func reroll_map() -> void:
	set_setting("seed", randi() % 1000000000)


func _broadcast() -> void:
	if online:
		sync_lobby.rpc(players, settings)
	lobby_changed.emit()


func start_game() -> void:
	if not is_host():
		return
	var why := teams_problem()
	if why != "":
		status.emit(why)
		return
	if online:
		begin.rpc(players, settings)
	else:
		begin(players, settings)


@rpc("authority", "call_local", "reliable")
func begin(p: Dictionary, gs: Dictionary) -> void:
	players = p
	settings = gs
	in_game = true
	game_started.emit(int(gs.get("seed", 1)))


# ------------------------------------------------------------------ lockstep rpcs
func send_cmds(tick: int, cmds: Array) -> void:
	cmds_received.emit(my_id(), tick, cmds)
	if online:
		if _lag_ms > 0:
			# (testing only: hold our commands back like a slow, uneven internet link would)
			var at := maxi(_lag_last, Time.get_ticks_msec() + _lag_ms + (randi() % maxi(1, _jitter_ms) if _jitter_ms > 0 else 0))
			_lag_last = at
			_lag_queue.append([at, tick, cmds])
		else:
			recv_cmds.rpc(tick, cmds)


## Command delay: each player asks for what their own link needs; everyone plays with the largest, so a
## slow link anywhere gets room (the player on it rarely waits themselves: the others wait for them).
var delay_wants: Dictionary = {}     # peer id -> the command delay (ticks) that player asked for


func share_delay(ticks: int) -> void:
	if online:
		recv_delay.rpc(ticks)


@rpc("any_peer", "call_remote", "reliable")
func recv_delay(ticks: int) -> void:
	delay_wants[multiplayer.get_remote_sender_id()] = clampi(ticks, 0, 20)


## Testing aid: NET_LAG_MS / NET_JITTER_MS make this computer's commands arrive late and unevenly.
var _lag_ms := int(OS.get_environment("NET_LAG_MS")) if OS.get_environment("NET_LAG_MS") != "" else 0
var _jitter_ms := int(OS.get_environment("NET_JITTER_MS")) if OS.get_environment("NET_JITTER_MS") != "" else 0
var _lag_queue: Array = []
var _lag_last := 0


func _flush_lagged() -> void:
	var now := Time.get_ticks_msec()
	while not _lag_queue.is_empty() and _lag_queue[0][0] <= now:
		var q: Array = _lag_queue.pop_front()
		if online:
			recv_cmds.rpc(q[1], q[2])


@rpc("any_peer", "call_remote", "reliable")
func recv_cmds(tick: int, cmds: Array) -> void:
	cmds_received.emit(multiplayer.get_remote_sender_id(), tick, cmds)


func send_checksum(tick: int, value: int) -> void:
	if online:
		recv_checksum.rpc(tick, value)


@rpc("any_peer", "call_remote", "reliable")
func recv_checksum(tick: int, value: int) -> void:
	checksum_received.emit(multiplayer.get_remote_sender_id(), tick, value)


## Out of sync with `peer`: send them our per-entity fingerprints for that tick so both can see which
## units differ (game.gd _on_hashes).
func send_hashes(peer: int, tick: int, hashes: PackedInt64Array) -> void:
	if online:
		recv_hashes.rpc_id(peer, tick, hashes)


@rpc("any_peer", "call_remote", "reliable")
func recv_hashes(tick: int, hashes: PackedInt64Array) -> void:
	hashes_received.emit(multiplayer.get_remote_sender_id(), tick, hashes)


# ------------------------------------------------------------------ invite codes
static func encode_code(ip: String, port: int) -> String:
	var parts := ip.split(".")
	if parts.size() != 4:
		return ""
	var bytes := []
	for p in parts:
		bytes.append(int(p) & 255)
	bytes.append((port >> 8) & 255)
	bytes.append(port & 255)
	var chk := 0
	for b in bytes:
		chk = (chk * 31 + b + 7) & 255
	bytes.append(chk)
	var v := 0
	for b in bytes:
		v = (v << 8) | b
	var s := ""
	for i in 12:
		s = CODE_ALPHABET[v & 31] + s
		v >>= 5
	return "%s-%s-%s" % [s.substr(0, 4), s.substr(4, 4), s.substr(8, 4)]


static func decode_code(code: String) -> Dictionary:
	var c := code.to_upper().replace("-", "").replace(" ", "").strip_edges()
	if c.length() != 12:
		return {}
	var v := 0
	for ch in c:
		var i := CODE_ALPHABET.find(ch)
		if i < 0:
			return {}
		v = (v << 5) | i
	var b := []
	b.resize(7)
	for k in 7:
		b[6 - k] = v & 255
		v >>= 8
	var chk := 0
	for k in 6:
		chk = (chk * 31 + b[k] + 7) & 255
	if chk != b[6] or v != 0:
		return {}
	return {"ip": "%d.%d.%d.%d" % [b[0], b[1], b[2], b[3]], "port": (b[4] << 8) | b[5]}


func _make_local_codes() -> void:
	lan_code = ""
	vpn_code = ""
	for a in IP.get_local_addresses():
		if not a.is_valid_ip_address() or a.contains(":"):
			continue
		var p := a.split(".")
		var o1 := int(p[0])
		var o2 := int(p[1])
		if o1 == 100 and o2 >= 64 and o2 <= 127:
			if vpn_code == "":
				vpn_code = encode_code(a, PORT)        # Tailscale range
		elif o1 == 192 and o2 == 168 or o1 == 10 or (o1 == 172 and o2 >= 16 and o2 <= 31):
			if o1 == 10 and o2 in [144, 147] and vpn_code == "":
				vpn_code = encode_code(a, PORT)        # ZeroTier / Radmin ranges
			elif lan_code == "":
				lan_code = encode_code(a, PORT)
		elif o1 == 26 and vpn_code == "":
			vpn_code = encode_code(a, PORT)            # Radmin VPN
	codes_changed.emit()


func _start_upnp() -> void:
	upnp_state = "working"
	codes_changed.emit()
	var th := Thread.new()
	_upnp_threads[_attempt] = th
	_upnp_thread = th
	th.start(_upnp_work.bind(_attempt))


func _upnp_work(attempt: int) -> void:
	var u := UPNP.new()
	var err := u.discover(2000, 2, "InternetGatewayDevice")
	var result := {}
	if err != UPNP.UPNP_RESULT_SUCCESS or u.get_gateway() == null or not u.get_gateway().is_valid_gateway():
		result = {"error": BLOCKED_MSG, "blocked": true}
	else:
		var m := u.add_port_mapping(PORT, PORT, "Bronze Dawn", "UDP", 0)
		var ext := u.query_external_address()
		if m != UPNP.UPNP_RESULT_SUCCESS:
			result = {"error": "Your router refused to open port %d (UPnP error %d). Forward UDP %d to this PC in your router, or use one of the fixes below." % [PORT, m, PORT], "ext": ext, "blocked": true}
		elif ext == "" or _is_private(ext):
			result = {"error": BLOCKED_MSG, "upnp": u, "blocked": true}
		else:
			result = {"ext": ext, "upnp": u}
	call_deferred("_upnp_done", result, attempt)


## Said when friends from outside can't reach this PC (no working internet code).
const BLOCKED_MSG := "Friends outside your home can't reach this PC directly. Internet like T-Mobile Home Internet, Starlink, phone hotspots and some fiber plans shares one address between many homes (CGNAT), so nobody can connect in - there's nothing to fix on your side. Pick one of these:"
var blocked := false      # the host can't take players from the internet without a tunnel


func _upnp_done(r: Dictionary, attempt: int) -> void:
	var th: Thread = _upnp_threads.get(attempt)
	if th:
		th.wait_to_finish()
		_upnp_threads.erase(attempt)
	if th == _upnp_thread:
		_upnp_thread = null
	# from a lobby that's since been left (or a newer one): close what it opened and say nothing
	if not online or attempt != _attempt:
		if r.has("upnp") and not _port_mapped:     # (the same port: don't close a newer lobby's)
			r.upnp.delete_port_mapping(PORT, "UDP")
		return
	if r.has("upnp"):
		_upnp = r.upnp
		_port_mapped = true
	# a tunnel address pasted while this was still working stays the invite code
	if upnp_state == "tunnel":
		return
	blocked = r.get("blocked", false)
	if r.has("error"):
		upnp_state = r.error
	else:
		upnp_state = "ok"
		invite_code = encode_code(r.ext, PORT)
	codes_changed.emit()


func _is_private(ip: String) -> bool:
	var p := ip.split(".")
	if p.size() != 4:
		return true
	var a := int(p[0])
	var b := int(p[1])
	var c := int(p[2])
	# private, carrier-shared (100.64/10), 464XLAT (192.0.0/24 - T-Mobile's gateways report this one),
	# link-local, benchmarking and other addresses no one on the internet can reach
	return a == 0 or a == 10 or a == 127 or a >= 224 or (a == 192 and b == 168) or (a == 172 and b >= 16 and b <= 31) \
		or (a == 100 and b >= 64 and b <= 127) or (a == 192 and b == 0 and c == 0) or (a == 169 and b == 254) \
		or (a == 198 and (b == 18 or b == 19))


func _close_port() -> void:
	if _port_mapped and _upnp:
		_upnp.delete_port_mapping(PORT, "UDP")
	_port_mapped = false
	_upnp = null


func _exit_tree() -> void:
	for a in _upnp_threads:
		(_upnp_threads[a] as Thread).wait_to_finish()
	_upnp_threads.clear()
	_close_port()


# ------------------------------------------------------------------ tunnels (playit.gg etc.)
## "name.at.ply.gg:12345" or "1.2.3.4:12345" -> {ip, port}; {} if it isn't an address.
func _split_host_port(text: String) -> Dictionary:
	var t := text.strip_edges().trim_prefix("udp://")
	var i := t.rfind(":")
	if i <= 0 or not t.substr(i + 1).is_valid_int() or t.count(":") > 1:
		return {}
	var host := t.substr(0, i)
	var port := int(t.substr(i + 1))
	var ip := host if host.is_valid_ip_address() else IP.resolve_hostname(host, IP.TYPE_IPV4)
	if ip == "" or port <= 0 or port > 65535:
		return {}
	return {"ip": ip, "port": port}


## The host pastes the public address their tunnel app gave them; it becomes the invite code.
func set_tunnel_address(text: String) -> bool:
	var hp := _split_host_port(text)
	if hp.is_empty():
		status.emit("Couldn't read that address. Paste it exactly as playit.gg shows it, e.g. name.at.ply.gg:12345")
		return false
	invite_code = encode_code(hp.ip, hp.port)
	upnp_state = "tunnel"
	blocked = false
	codes_changed.emit()
	status.emit("Tunnel code ready. Share it with your friends.")
	return true
