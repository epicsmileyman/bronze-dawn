class_name WordSwitch
extends HBoxContainer
## A choice between two words with a switch between them: No [ ] Yes (UITheme.word_switch). The chosen word is lit; a
## click on a word chooses it.

var switch := CheckButton.new()
var _words: Array[Label] = []


func _init() -> void:
	alignment = BoxContainer.ALIGNMENT_CENTER
	add_theme_constant_override("separation", 6)
	for i in 2:
		var l := Label.new()
		l.mouse_filter = Control.MOUSE_FILTER_STOP
		l.gui_input.connect(func(ev: InputEvent):
			if ev is InputEventMouseButton and ev.pressed and ev.button_index == MOUSE_BUTTON_LEFT and not switch.disabled:
				switch.button_pressed = i == 1)
		_words.append(l)
	for c in [_words[0], switch, _words[1]]:
		add_child(c)
	switch.toggled.connect(_light)
	_light(false)


func set_words(off_word: String, on_word: String) -> void:
	_words[0].text = off_word
	_words[1].text = on_word


func _light(on: bool) -> void:
	for i in 2:
		_words[i].add_theme_color_override("font_color", UITheme.GOLD_TEXT if on == (i == 1) else UITheme.MUTED)
