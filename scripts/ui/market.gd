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
var _worth: Dictionary = {}       # material -> its market value, under the two rows
var _give_icon: TextureRect
var _give_say: Label
var _get_icon: TextureRect
var _get_say: Label
var _trade_btn: Button
var _send_btn: Button
var _to: OptionButton
var _note: Label
var _t := 0.0

const AMOUNTS := [50, 100, 200, 500]
const WORD_W := 74.0              # the words at the left of each row
const TILE := Vector2(80, 56)     # a material's tablet


func _init(g) -> void:
	game = g


func _ready() -> void:
	add_theme_stylebox_override("panel", UITheme.stone_panel())
	visible = false
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 6)
	add_child(v)
	v.add_child(StoneWindow.head("MARKET", game.my_slot, func(): visible = false))

	v.add_child(UITheme.heading("TRADE", 15))
	v.add_child(_row("You give", _give_btns, func(r): _give = r; _refresh()))
	v.add_child(_row("You get", _get_btns, func(r): _get = r; _refresh()))
	v.add_child(_worth_row())
	var qh := _amount_row(_amt_btns, func(n): _amount = n; _refresh())
	v.add_child(qh)
	# the bargain in pictures, and the button that makes it
	var bargain := StoneWindow.field(8)
	bargain.alignment = BoxContainer.ALIGNMENT_CENTER
	bargain.get_parent().size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_give_icon = StoneWindow.icon(null, 28)
	_give_say = StoneWindow.label("", 18)
	_get_icon = StoneWindow.icon(null, 28)
	_get_say = StoneWindow.label("", 18, UITheme.GOLD_TEXT)
	for c in [_give_icon, _give_say, StoneWindow.icon(StoneWindow.sign_tex("arrow"), 22), _get_icon, _get_say]:
		bargain.add_child(c)
	var bh := HBoxContainer.new()
	bh.add_theme_constant_override("separation", 8)
	bh.add_child(bargain.get_parent())
	_trade_btn = Button.new()
	_trade_btn.text = "Trade"
	_trade_btn.custom_minimum_size = Vector2(130, 40)
	_trade_btn.pressed.connect(_do_trade)
	bh.add_child(_trade_btn)
	v.add_child(bh)

	v.add_child(UITheme.heading("SEND TO A PLAYER", 15))
	var th := HBoxContainer.new()
	th.add_theme_constant_override("separation", 6)
	th.add_child(_word("To"))
	_to = OptionButton.new()
	_to.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_to.item_selected.connect(func(_i): _refresh())
	th.add_child(_to)
	v.add_child(th)
	v.add_child(_row("Send", _send_btns, func(r): _send_r = r; _refresh()))
	var sh := _amount_row(_samt_btns, func(n): _send_n = n; _refresh())
	var gap := Control.new()
	gap.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sh.add_child(gap)
	_send_btn = Button.new()
	_send_btn.text = "Send"
	_send_btn.custom_minimum_size = Vector2(130, 0)
	_send_btn.pressed.connect(_do_send)
	sh.add_child(_send_btn)
	v.add_child(sh)

	_note = StoneWindow.label("", 14, Color(1, 0.6, 0.45))
	_note.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.add_child(_note)


func open() -> void:
	_fill_players()
	visible = true
	_refresh()


func _word(text: String) -> Label:
	var l := StoneWindow.label(text, 15)
	l.custom_minimum_size = Vector2(WORD_W, 0)
	return l


## The materials to choose one from: a tablet each, with what you have of it. The chosen one stays pressed.
func _row(label: String, store: Dictionary, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.add_child(_word(label))
	for r in game.sim.tradeable():
		var b := StoneWindow.word_tablet("0", TILE, true)
		b.icon = Mods.tex(Mods.data.game.get("resource_icons", {}).get(r, ""))
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		b.add_theme_constant_override("icon_max_width", 28)
		b.add_theme_font_size_override("font_size", 14)
		b.tooltip_text = _name(r)
		b.pressed.connect(func(): cb.call(r))
		h.add_child(b)
		store[r] = b
	return h


## What each material is worth right now, under its column.
func _worth_row() -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.tooltip_text = UITheme.tip("Market value now: it drops as people sell and rises as they buy, then settles back.")
	h.mouse_filter = Control.MOUSE_FILTER_STOP
	h.add_child(_word("Worth"))
	for r in game.sim.tradeable():
		var cell := StoneWindow.field(0)
		cell.alignment = BoxContainer.ALIGNMENT_CENTER
		cell.get_parent().custom_minimum_size = Vector2(TILE.x, 0)
		_worth[r] = StoneWindow.label("", 13)
		cell.add_child(_worth[r])
		h.add_child(cell.get_parent())
	return h


func _amount_row(store: Array, cb: Callable) -> HBoxContainer:
	var h := HBoxContainer.new()
	h.add_theme_constant_override("separation", 6)
	h.add_child(_word("Amount"))
	for n in AMOUNTS:
		var b := StoneWindow.word_tablet(str(n), Vector2(64, 32), true)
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
	for row in [[_give_btns, _give], [_get_btns, _get], [_send_btns, _send_r]]:
		for r in row[0]:
			row[0][r].text = str(int(res.get(r, 0)))
			row[0][r].set_pressed_no_signal(r == row[1])
	for row in [[_amt_btns, _amount], [_samt_btns, _send_n]]:
		for b in row[0]:
			b.set_pressed_no_signal(b.get_meta("n") == row[1])
	var market := sim.has_market(game.my_slot)
	var out := sim.trade_quote(_give, _get, _amount)
	var icons: Dictionary = Mods.data.game.get("resource_icons", {})
	_give_icon.texture = Mods.tex(icons.get(_give, ""))
	_get_icon.texture = Mods.tex(icons.get(_get, ""))
	_give_say.text = "%d %s" % [_amount, _name(_give)]
	_get_say.text = "%d %s" % [out, _name(_get)]
	_trade_btn.disabled = not market or _give == _get or int(res.get(_give, 0)) < _amount or out <= 0
	for r in _worth:
		_worth[r].text = "%.2f" % sim.market_value(r)
	_send_btn.disabled = not market or _to.item_count == 0 or int(res.get(_send_r, 0)) < _send_n
	if not market:
		_note.text = "You need a finished Market to trade or send."
	elif _give == _get:
		_note.text = "Pick two different materials to trade."
	elif _to.item_count == 0:
		_note.text = "There's nobody else to send to."
	elif _trade_btn.disabled:
		_note.text = "Not enough %s for this trade." % _name(_give).to_lower()
	else:
		_note.text = " "           # (its line stays, so nothing in the window moves)


func _do_trade() -> void:
	game.send({"t": "trade", "give": _give, "get": _get, "n": _amount})
	Sfx.play("ui_select")


func _do_send() -> void:
	if _to.selected < 0:
		return
	game.send({"t": "send", "to": _to.get_item_id(_to.selected), "r": _send_r, "n": _send_n})
	Sfx.play("ui_select")
