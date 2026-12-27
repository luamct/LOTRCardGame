class_name MenuStyle
extends RefCounted

# The look of the screens outside the table (main menu, lobby): the darkened map, the
# threat eye over a gold title, one centered panel, and the controls that go in it.

const MAP := preload("res://assets/textures/Middle Earth Map.jpeg")
const TITLE_FONT := preload("res://assets/fonts/LOTRHeader.ttf")
const EYE_SHADER := preload("res://scenes/player/threat_eye.gdshader")
const GOLD := Color(1.0, 0.78, 0.3)
const QUIET := Color(0.55, 0.5, 0.42)
const TEXT := Color(0.85, 0.82, 0.75)
const PROBLEM := Color(1.0, 0.55, 0.5)
const BUTTON_SIZE := Vector2(320, 44)
const FIELD_HEIGHT := 36

# The map, and the centered column everything else goes in
static func screen(root: Control) -> VBoxContainer:
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var map := TextureRect.new()
	map.texture = MAP
	map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	map.modulate = Color(0.34, 0.29, 0.23)
	map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(map)
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	root.add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	center.add_child(column)
	return column

static func eye(parent: Node, size: float) -> void:
	var rect := ColorRect.new()
	rect.material = ShaderMaterial.new()
	rect.material.shader = EYE_SHADER
	rect.material.set_shader_parameter("heat", 0.5)
	rect.custom_minimum_size = Vector2.ONE * size
	rect.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(rect)

static func title(parent: Node, text: String, font_size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var settings := LabelSettings.new()
	settings.font = TITLE_FONT
	settings.font_size = font_size
	settings.font_color = ThreatDial.GOLD
	settings.outline_size = 8
	settings.outline_color = Color(0.08, 0.03, 0.01)
	label.label_settings = settings
	parent.add_child(label)
	return label

# Returns the box inside the panel
static func panel(parent: Node) -> VBoxContainer:
	var container := PanelContainer.new()
	container.add_theme_stylebox_override("panel", ScenarioUI._panel_style())
	container.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	parent.add_child(container)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	container.add_child(box)
	return box

static func button(parent: Node, text: String, accent: Color, action: Callable) -> Button:
	var made := Button.new()
	made.text = text
	made.custom_minimum_size = BUTTON_SIZE
	ScenarioUI._style_button(made, accent)
	# Unlike the table's, these take the focus: arrows and Enter move around the menu
	made.add_theme_stylebox_override("focus", _focus_ring())
	made.pressed.connect(action)
	parent.add_child(made)
	return made

# A button that is only its text, for what is rarely used
static func link(parent: Node, text: String, action: Callable) -> Button:
	var made := Button.new()
	made.text = text
	made.flat = true
	made.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	made.add_theme_font_size_override("font_size", 14)
	made.add_theme_color_override("font_color", Color(TEXT, 0.7))
	for state in ["font_hover_color", "font_pressed_color", "font_focus_color"]:
		made.add_theme_color_override(state, GOLD)
	made.add_theme_stylebox_override("focus", _focus_ring())
	made.pressed.connect(action)
	parent.add_child(made)
	return made

static func small_label(parent: Node) -> Label:
	var label := Label.new()
	label.custom_minimum_size = Vector2(BUTTON_SIZE.x, 0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", TEXT)
	parent.add_child(label)
	return label

# A discreet line in the bottom right corner of the screen
static func corner_hint(root: Control, text: String) -> void:
	var hint := Label.new()
	hint.text = text
	hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(TEXT, 0.6))
	root.add_child(hint)
	# In the tree already: the theme's font decides its size
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 40)

static func line_edit(parent: Node, placeholder: String) -> LineEdit:
	var edit := LineEdit.new()
	edit.placeholder_text = placeholder
	edit.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	edit.custom_minimum_size.y = FIELD_HEIGHT
	# The caret is as tall as the font says it is, and this one says only its capitals:
	# this room makes the caret taller than the text, with 4 px left above and below it
	var font := FontVariation.new()
	font.base_font = edit.get_theme_font("font", "Button")
	font.spacing_top = 3
	font.spacing_bottom = 7
	edit.add_theme_font_override("font", font)
	edit.add_theme_constant_override("caret_width", 2)
	edit.caret_blink = true
	edit.caret_blink_interval = 0.5
	edit.add_theme_font_size_override("font_size", 18)
	edit.add_theme_color_override("font_color", TEXT)
	edit.add_theme_color_override("font_placeholder_color", Color(TEXT, 0.4))
	edit.add_theme_color_override("caret_color", GOLD)
	edit.add_theme_stylebox_override("normal", _field_style(0.35))
	edit.add_theme_stylebox_override("focus", _focus_ring())
	parent.add_child(edit)
	return edit

static func option_button(parent: Node) -> OptionButton:
	var option := OptionButton.new()
	option.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	option.custom_minimum_size.y = FIELD_HEIGHT
	# The longest item doesn't widen the panel
	option.fit_to_longest_item = false
	option.clip_text = true
	option.add_theme_font_size_override("font_size", 18)
	for state in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		option.add_theme_color_override(state, TEXT)
	for state in ["normal", "hover", "pressed", "disabled"]:
		option.add_theme_stylebox_override(state, _field_style(0.8 if state == "hover" else 0.35))
	option.add_theme_stylebox_override("focus", _focus_ring())
	var popup := option.get_popup()
	var background := _field_style(0.8)
	background.set_content_margin_all(6)
	popup.add_theme_stylebox_override("panel", background)
	var hover := StyleBoxFlat.new()
	hover.bg_color = Color(GOLD.darkened(0.6), 0.9)
	popup.add_theme_stylebox_override("hover", hover)
	popup.add_theme_font_override("font", option.get_theme_font("font", "Button"))
	popup.add_theme_font_size_override("font_size", 16)
	popup.add_theme_color_override("font_color", TEXT)
	popup.add_theme_color_override("font_hover_color", GOLD)
	parent.add_child(option)
	return option

static func _field_style(border: float) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.15, 0.125, 0.1)
	style.border_color = Color(QUIET, border)
	style.set_border_width_all(1)
	style.set_corner_radius_all(4)
	style.content_margin_left = 10
	style.content_margin_right = 10
	return style

static func _focus_ring() -> StyleBoxFlat:
	var ring := StyleBoxFlat.new()
	ring.draw_center = false
	ring.border_color = Color(1.0, 0.95, 0.8)
	ring.set_border_width_all(2)
	ring.set_corner_radius_all(4)
	return ring
