class_name TitleStrip
extends PanelContainer
## The dark strip along the top of a panel or window, with a name on a thin rule (UITheme.title_strip).

var label := UITheme.label("", "HeadingLabel")
var text: String:
	set(t):
		label.text = t
	get:
		return label.text


func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_theme_stylebox_override("panel", UITheme.tex_box("title_strip", 4, Vector4(8, 3, 8, 6)))
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 8)
	add_child(row)
	row.add_child(UITheme.rule())
	row.add_child(label)
	row.add_child(UITheme.rule())
