class_name ThreatDial
extends Control

# The local player's threat, top left: a medallion with an eye of fire (the shader in
# threat_eye.gdshader) and the number in the cards' title face. The eye burns hotter
# as the threat nears 50; a rise flashes it, and the number rolls to the new value.
# Shows what the engine says; holds no rules.

const NUMBER_FONT := preload("res://assets/fonts/LOTRHeader.ttf")
const EYE_SHADER := preload("res://scenes/player/threat_eye.gdshader")
const EYE_SIZE := 96.0
const NUMBER_SIZE := Vector2(92, 64)
const ROLL_DURATION := 0.35
const FLARE_DURATION := 0.9
# The threat at which the eye starts to warm, and the one that loses the game
const COOL_THREAT := 10.0
const LOSING_THREAT := 50.0
const GOLD := Color(0.96, 0.82, 0.5)
const EMBER := Color(1.0, 0.36, 0.12)

var value := -1
var _eye := ColorRect.new()
var _material := ShaderMaterial.new()
var _numbers := Control.new()
var _label: Label

func _init():
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 6)
	add_child(row)

	_material.shader = EYE_SHADER
	_eye.material = _material
	_eye.custom_minimum_size = Vector2.ONE * EYE_SIZE
	_eye.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(_eye)

	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.alignment = BoxContainer.ALIGNMENT_CENTER
	column.add_theme_constant_override("separation", -6)
	row.add_child(column)
	var caption := Label.new()
	caption.text = "Threat"
	caption.label_settings = _settings(20, GOLD.darkened(0.15))
	column.add_child(caption)
	# The numbers roll inside a window: the old one leaves up, the new comes from below
	_numbers.custom_minimum_size = NUMBER_SIZE
	_numbers.clip_contents = true
	_numbers.mouse_filter = Control.MOUSE_FILTER_IGNORE
	column.add_child(_numbers)
	_label = _number_label("")
	_numbers.add_child(_label)

func set_threat(threat: int):
	if threat == value:
		return
	var rose := value >= 0 and threat > value
	var instant := value < 0 or not is_inside_tree()
	value = threat
	var heat := clampf((threat - COOL_THREAT) / (LOSING_THREAT - COOL_THREAT), 0.0, 1.0)
	var color := GOLD.lerp(EMBER, clampf((threat - 35.0) / 15.0, 0.0, 1.0))
	if instant:
		_material.set_shader_parameter("heat", heat)
		_label.text = str(threat)
		_label.label_settings.font_color = color
		return
	create_tween().tween_method(func(h: float): _material.set_shader_parameter("heat", h),
		_material.get_shader_parameter("heat"), heat, ROLL_DURATION)
	if rose:
		var flash := create_tween()
		flash.tween_method(func(f: float): _material.set_shader_parameter("flare", f), 1.0, 0.0, FLARE_DURATION) \
			.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_roll(str(threat), color, 1.0 if rose else -1.0)

# Rolls to the new number: up when the threat rises, down when it falls
func _roll(text: String, color: Color, direction: float):
	var old := _label
	_label = _number_label(text)
	_label.label_settings.font_color = color
	_label.position.y = NUMBER_SIZE.y * direction
	_numbers.add_child(_label)
	var tween := create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tween.tween_property(_label, "position:y", 0.0, ROLL_DURATION)
	tween.tween_property(old, "position:y", -NUMBER_SIZE.y * direction, ROLL_DURATION)
	tween.tween_property(old, "modulate:a", 0.0, ROLL_DURATION)
	tween.chain().tween_callback(old.queue_free)

func _number_label(text: String) -> Label:
	var label := Label.new()
	label.text = text
	label.size = NUMBER_SIZE
	label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	label.label_settings = _settings(56, GOLD)
	return label

func _settings(font_size: int, color: Color) -> LabelSettings:
	var settings := LabelSettings.new()
	settings.font = NUMBER_FONT
	settings.font_size = font_size
	settings.font_color = color
	settings.outline_size = 6
	settings.outline_color = Color(0.08, 0.03, 0.01)
	settings.shadow_size = 8
	settings.shadow_color = Color(0, 0, 0, 0.55)
	settings.shadow_offset = Vector2(2, 3)
	return settings
