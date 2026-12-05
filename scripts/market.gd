class_name MarketWindow
extends PanelContainer
## The Market: swap one material for another, or send materials to another player.
## Opened from a finished Market. Every trade goes through the lockstep commands "trade" and "send".

var game
var _give := "wood"
var _get := "food"
var _amount := 100
var _send_r := "food"
var _send_n := 100
var _give_btns: Dictionary = {}
var _get_btns: Dictionary = {}
var _send_btns: Dictionary = {}
var _amt_btns: Array = []
var _samt_btns: Array = []
var _quote: Label
var _trade_btn: Button
var _send_btn: Button
var _to: OptionButton
var _prices: Label
var _note: Label
var _t := 0.0

const AMOUNTS := [50, 100, 200, 500]


func _init(g) -> void:
	game = g


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.panel_style())
	visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 8)
	v.custom_minimum_size = Vector2(560, 0)
	add_child(v)
	v.add_child(UITheme.title("MARKET", 28))
	v.add_child(UITheme.band())

	var tl := UITheme.title("TRADE", 15)
	tl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(tl)
	v.add_child(_row("Give", _give_btns, func(r): _give = r; _refresh()))
	v.add_child(_row("Get", _get_btns, func(r): _get = r; _refresh()))
	v.add_child(_amount_row(_amt_btns, func(n): _amount = n; _refresh()))
	var qh := HBoxContainer.new()
	_quote = Label.new()
	_quote.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_quote.add_theme_font_size_override("font_size", 17)
	qh.add_child(_quote)
	_trade_btn = Button.new()
	_trade_btn.text = "Trade"
	_trade_btn.custom_minimum_size = Vector2(120, 0)
	_trade_btn.pressed.connect(_do_trade)
	qh.add_child(_trade_btn)
	v.add_child(qh)
	_prices = Label.new()
	_prices.add_theme_font_size_override("font_size", 13)
	_prices.add_theme_color_override("font_color", UITheme.MUTED)
	_prices.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_prices)

	v.add_child(UITheme.band())
	var sl := UITheme.title("SEND TO A PLAYER", 15)
	sl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(sl)
	var th := HBoxContainer.new()
	var tlab := Label.new()
	tlab.text = "To"
	tlab.custom_minimum_size = Vector2(54, 0)
	th.add_child(tlab)
	_to = OptionButton.new()
	_to.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_to.item_selected.connect(func(_i): _refresh())
	th.add_child(_to)
	v.add_child(th)
	v.add_child(_row("Send", _send_btns, func(r): _send_r = r; _refresh()))
	var sh := _amount_row(_samt_btns, func(n): _send_n = n; _refresh())
	_send_btn = Button.new()
	_send_btn.text = "Send"
	_send_btn.custom_minimum_size = Vector2(120, 0)
	_send_btn.pressed.connect(_do_send)
	sh.add_child(_send_btn)
	v.add_child(sh)

	_note = Label.new()
	_note.add_theme_color_override("font_color", Color(1, 0.6, 0.45))
	_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	v.add_child(_note)
	var close := Button.new()
	close.text = "Close"
	close.pressed.connect(func(): visible = false)
	v.add_child(close)


func open() -> void:
	_fill_players()
	visible = true
	_refresh()


func _row(label: String, store: Dictionary, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.text = label
	l.custom_minimum_size = Vector2(54, 0)
	h.add_child(l)
	for r in game.sim.tradeable():
		var b := Button.new()
		b.theme_type_variation = "IconButton"
		b.custom_minimum_size = Vector2(76, 40)
		b.icon = Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, ""))
		b.expand_icon = false
		b.add_theme_font_size_override("font_size", 13)
		b.tooltip_text = Mods.data.game.get("resource_info", {}).get(r, {}).get("name", r)
		b.pressed.connect(func(): cb.call(r))
		h.add_child(b)
		store[r] = b
	return h


func _amount_row(store: Array, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 4)
	var l := Label.new()
	l.text = "Amount"
	l.custom_minimum_size = Vector2(54, 0)
	h.add_child(l)
	for n in AMOUNTS:
		var b := Button.new()
		b.text = str(n)
		b.custom_minimum_size = Vector2(56, 0)
		b.pressed.connect(func(): cb.call(n))
		b.set_meta("n", n)
		h.add_child(b)
		store.append(b)
	return h


func _fill_players() -> void:
	_to.clear()
	var sim: Sim = game.sim
	for p in sim.players:
		if p.slot != game.my_slot and p.alive:
			_to.add_item("%s%s" % [p.name, "  (ally)" if not sim.is_enemy(game.my_slot, p.slot) and int(p.team) > 0 else ""], p.slot)


func _process(delta: float) -> void:
	if not visible:
		return
	_t += delta
	if _t > 0.3:
		_t = 0.0
		_refresh()


func _name(r: String) -> String:
	return str(Mods.data.game.get("resource_info", {}).get(r, {}).get("name", r))


func _refresh() -> void:
	if game == null or game.sim == null:
		return
	var sim: Sim = game.sim
	var res: Dictionary = sim.players[game.my_slot].res
	for r in _give_btns:
		_give_btns[r].text = str(int(res.get(r, 0)))
		_give_btns[r].modulate = Color.WHITE if r == _give else Color(0.7, 0.66, 0.6)
		_get_btns[r].text = str(int(res.get(r, 0)))
		_get_btns[r].modulate = Color.WHITE if r == _get else Color(0.7, 0.66, 0.6)
		_send_btns[r].text = str(int(res.get(r, 0)))
		_send_btns[r].modulate = Color.WHITE if r == _send_r else Color(0.7, 0.66, 0.6)
	for b in _amt_btns:
		b.modulate = Color.WHITE if b.get_meta("n") == _amount else Color(0.7, 0.66, 0.6)
	for b in _samt_btns:
		b.modulate = Color.WHITE if b.get_meta("n") == _send_n else Color(0.7, 0.66, 0.6)
	var market := sim.has_market(game.my_slot)
	var out := sim.trade_quote(_give, _get, _amount)
	if _give == _get:
		_quote.text = "Pick two different materials."
	else:
		_quote.text = "Give %d %s  ->  get %d %s" % [_amount, _name(_give), out, _name(_get)]
	_trade_btn.disabled = not market or _give == _get or int(res.get(_give, 0)) < _amount or out <= 0
	var parts := []
	for r in sim.tradeable():
		parts.append("%s %.2f" % [_name(r), sim.market_value(r)])
	_prices.text = "Market value now (it drops as people sell and rises as they buy, then settles back):  " + "   ".join(parts)
	_send_btn.disabled = not market or _to.item_count == 0 or int(res.get(_send_r, 0)) < _send_n
	if not market:
		_note.text = "You need a finished Market to trade or send."
	elif _to.item_count == 0:
		_note.text = "There's nobody else to send to."
	else:
		_note.text = ""


func _do_trade() -> void:
	game.send({"t": "trade", "give": _give, "get": _get, "n": _amount})
	Sfx.play("ui_select")


func _do_send() -> void:
	if _to.selected < 0:
		return
	game.send({"t": "send", "to": _to.get_item_id(_to.selected), "r": _send_r, "n": _send_n})
	Sfx.play("ui_select")
