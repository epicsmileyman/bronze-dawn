extends Node
## A stand-in for GitHub's release API inside a test, so that it runs on every PC (no Python). A node in the test's
## scene that answers a little in every frame: no threads.
## The same answers as tools/fake_release_server.py, which stays for trying the updater by hand:
##   GET /repos/<owner>/<name>/releases/latest   a release with every .zip in the folder (404 for the owner "nobody")
##   GET /dl/<file>                              that file, sent at `rate` KB a second (0: as fast as it goes)
## Only this PC can reach it (127.0.0.1).

const PATIENCE := 20000           # ms a line may stand still before it is closed

var port := 0
var _dir := ""
var _tag := ""
var _rate := 0
var _tcp := TCPServer.new()
var _lines: Array = []            # {c: the connection, ask, out: what is still to be said, at, rate, t0, moved}


## Starts it on any free port (the system picks one: Windows keeps whole ranges of ports for itself, and refuses them),
## or, should that be refused, on one of a few spread wide apart. False: none could be had (said why).
func start(dir: String, tag: String, rate: int) -> bool:
	_dir = dir
	_tag = tag
	_rate = rate
	for p in [0, 18765, 8123, 23456, 34567, 45678, 61234]:
		var err := _tcp.listen(p, "127.0.0.1")
		if err == OK and _tcp.get_local_port() > 0:
			port = _tcp.get_local_port()
			return true
		print("(port %d can't be had: %s)" % [p, error_string(err)])
		_tcp.stop()
	return false


func stop() -> void:
	for l in _lines:
		l.c.disconnect_from_host()
	_lines.clear()
	_tcp.stop()


func _exit_tree() -> void:
	stop()


func _process(_d: float) -> void:
	while _tcp.is_listening() and _tcp.is_connection_available():
		var c := _tcp.take_connection()
		c.set_no_delay(true)
		_lines.append({"c": c, "ask": "", "out": PackedByteArray(), "head": 0, "at": 0, "rate": 0, "t0": 0, "moved": Time.get_ticks_msec()})
	_lines = _lines.filter(_serve)


## A little more on this line. False: it is over.
func _serve(l: Dictionary) -> bool:
	var c: StreamPeerTCP = l.c
	c.poll()
	var now := Time.get_ticks_msec()
	if c.get_status() != StreamPeerTCP.STATUS_CONNECTED:
		return false
	if now - int(l.moved) > PATIENCE:
		c.disconnect_from_host()
		return false
	if l.out.is_empty():          # (the question is still coming in)
		var n := c.get_available_bytes()
		if n > 0:
			l.ask += c.get_string(n)
			l.moved = now
		if "\r\n\r\n" in l.ask:
			_answer(l)
			l.t0 = now
		return true
	# (at a set speed: only what is due by now, a frame's worth at a time)
	var size: int = l.out.size()
	var due: int = size if l.rate <= 0 else mini(size, int(l.head) + int((now - int(l.t0)) * 1.024 * l.rate) + 4096)
	while int(l.at) < due:
		var r := c.put_partial_data(l.out.slice(l.at, mini(due, int(l.at) + 65536)))
		if r[0] != OK:
			return false
		if int(r[1]) <= 0:
			break                 # (the line is full: more in the next frame)
		l.at = int(l.at) + int(r[1])
		l.moved = now
	# (all said: the other side closes the line when it has it all, or it is closed for it a while later)
	if int(l.at) >= size and now - int(l.moved) > 1000:
		c.disconnect_from_host()
		return false
	return true


func _answer(l: Dictionary) -> void:
	var path: String = str(l.ask).get_slice(" ", 1).get_slice("?", 0)
	if path.begins_with("/repos/nobody/"):
		_say(l, 404, "{\"message\": \"Not Found\"}".to_utf8_buffer(), "application/json")
	elif path.begins_with("/repos/") and path.ends_with("/releases/latest"):
		var assets := []
		for f in DirAccess.get_files_at(_dir):
			if f.ends_with(".zip"):
				assets.append({"name": f, "size": FileAccess.get_file_as_bytes(_dir.path_join(f)).size(),
					"browser_download_url": "http://127.0.0.1:%d/dl/%s" % [port, f]})
		_say(l, 200, JSON.stringify({"tag_name": _tag, "name": "Bronze Dawn " + _tag,
			"body": "- Two-wide rivers\n- Bigger hills and short mountain runs", "assets": assets}).to_utf8_buffer(), "application/json")
	elif path.begins_with("/dl/") and FileAccess.file_exists(_dir.path_join(path.get_file())):
		_say(l, 200, FileAccess.get_file_as_bytes(_dir.path_join(path.get_file())), "application/octet-stream", _rate)
	else:
		_say(l, 404, PackedByteArray(), "text/plain")


func _say(l: Dictionary, code: int, body: PackedByteArray, type: String, rate := 0) -> void:
	var head := ("HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
		code, "OK" if code == 200 else "Not Found", type, body.size()]).to_utf8_buffer()
	l.head = head.size()
	l.rate = rate
	head.append_array(body)
	l.out = head
