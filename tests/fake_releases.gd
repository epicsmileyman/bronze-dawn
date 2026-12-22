extends RefCounted
## A stand-in for GitHub's release API inside a test, on a thread of its own, so that it runs on every PC (no Python).
## The same answers as tools/fake_release_server.py, which stays for trying the updater by hand:
##   GET /repos/<owner>/<name>/releases/latest   a release with every .zip in the folder (404 for the owner "nobody")
##   GET /dl/<file>                              that file, sent at `rate` KB a second (0: as fast as it goes)
## Only this PC can reach it (127.0.0.1).

var port := 0
var _dir := ""
var _tag := ""
var _rate := 0
var _tcp := TCPServer.new()
var _thread := Thread.new()
var _stop := false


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
			_thread.start(_serve)
			return true
		print("(port %d can't be had: %s)" % [p, error_string(err)])
		_tcp.stop()
	return false


func stop() -> void:
	_stop = true
	if _thread.is_started():
		_thread.wait_to_finish()
	_tcp.stop()


func _serve() -> void:
	while not _stop:
		if _tcp.is_connection_available():
			_answer(_tcp.take_connection())
		else:
			OS.delay_msec(5)


func _answer(c: StreamPeerTCP) -> void:
	c.set_no_delay(true)
	var ask := ""
	var t0 := Time.get_ticks_msec()
	while not "\r\n\r\n" in ask:
		c.poll()
		if _stop or c.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() - t0 > 5000:
			return
		var n := c.get_available_bytes()
		if n > 0:
			ask += c.get_string(n)
		else:
			OS.delay_msec(2)
	var path := ask.get_slice(" ", 1).get_slice("?", 0)
	if path.begins_with("/repos/nobody/"):
		_send(c, 404, "{\"message\": \"Not Found\"}".to_utf8_buffer(), "application/json")
	elif path.begins_with("/repos/") and path.ends_with("/releases/latest"):
		var assets := []
		for f in DirAccess.get_files_at(_dir):
			if f.ends_with(".zip"):
				assets.append({"name": f, "size": FileAccess.get_file_as_bytes(_dir.path_join(f)).size(),
					"browser_download_url": "http://127.0.0.1:%d/dl/%s" % [port, f]})
		_send(c, 200, JSON.stringify({"tag_name": _tag, "name": "Bronze Dawn " + _tag,
			"body": "- Two-wide rivers\n- Bigger hills and short mountain runs", "assets": assets}).to_utf8_buffer(), "application/json")
	elif path.begins_with("/dl/") and FileAccess.file_exists(_dir.path_join(path.get_file())):
		_send(c, 200, FileAccess.get_file_as_bytes(_dir.path_join(path.get_file())), "application/octet-stream", _rate)
	else:
		_send(c, 404, PackedByteArray(), "text/plain")


func _send(c: StreamPeerTCP, code: int, body: PackedByteArray, type: String, rate := 0) -> void:
	c.put_data(("HTTP/1.1 %d %s\r\nContent-Type: %s\r\nContent-Length: %d\r\nConnection: close\r\n\r\n" % [
		code, "OK" if code == 200 else "Not Found", type, body.size()]).to_utf8_buffer())
	var at := 0
	var t0 := Time.get_ticks_msec()
	var moved := t0
	while at < body.size() and not _stop:
		c.poll()
		if c.get_status() != StreamPeerTCP.STATUS_CONNECTED or Time.get_ticks_msec() - moved > 20000:
			return
		# (at a set speed: only what is due by now)
		var due := body.size() if rate <= 0 else mini(body.size(), int((Time.get_ticks_msec() - t0) * 1.024 * rate) + 4096)
		if at < due:
			var r := c.put_partial_data(body.slice(at, mini(due, at + 65536)))
			if r[0] != OK:
				return
			if int(r[1]) > 0:
				at += int(r[1])
				moved = Time.get_ticks_msec()
				continue
		OS.delay_msec(4)
	# (the other side has it all before the line is closed)
	t0 = Time.get_ticks_msec()
	while not _stop and c.get_status() == StreamPeerTCP.STATUS_CONNECTED and Time.get_ticks_msec() - t0 < 300:
		c.poll()
		OS.delay_msec(5)
	c.disconnect_from_host()
