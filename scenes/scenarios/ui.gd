class_name ScenarioUI
extends CanvasLayer

signal primary_shortcut

# 2D overlay of the scenario: phase list, questing totals, the game log, and the
# panels for decisions that are not answered by clicking cards on the table.

const LOG_LINES := 200
const PICKER_CARD_SIZE := Vector2(150, 210)

@onready var turn_highlight = $TurnHighlight
@onready var instructions_label: Label = %InstructionsLabel
@onready var questing_panel: PanelContainer = $QuestingPanel

@onready var threat_value: Label = %ThreatValue
@onready var quest_power_value: Label = %QuestPowerValue

@onready var phase_labels = {
	Enums.TurnPhase.Resource: find_child("Resource"),
	Enums.TurnPhase.Planning: find_child("Planning"),
	Enums.TurnPhase.Quest: find_child("Quest"),
	Enums.TurnPhase.Travel: find_child("Travel"),
	Enums.TurnPhase.Encounter: find_child("Encounter"),
	Enums.TurnPhase.Combat: find_child("Combat"),
	Enums.TurnPhase.Refresh: find_child("Refresh")
}

var round_label: Label
var log_panel: PanelContainer
var log_label: RichTextLabel
var log_expanded := false
var prompt_panel: PanelContainer
var prompt_label: Label
var options_box: VBoxContainer
var picker_panel: PanelContainer
var picker_label: Label
var picker_cards: HFlowContainer
var picker_confirm: Button
var game_over_panel: PanelContainer
var game_over_label: Label

var _picker_selected: Array[int] = []
var _picker_min := 0
var _picker_max := 0
var _picker_callback: Callable

func _ready():
	_build_round_label()
	_build_log()
	_build_prompt()
	_build_picker()
	_build_game_over()

func set_turn_phase(phase: Enums.TurnPhase) :
	turn_highlight.global_position.y = phase_labels[phase].global_position.y - 8
	instructions_label.text = ""

func set_round(round_number: int):
	round_label.text = "Round %d" % round_number

func set_willpower(power: int):
	quest_power_value.text = str(power)

func set_questing_threat(threat: int):
	threat_value.text = str(threat)

func show_questing_panel():
	questing_panel.visible = true

func hide_questing_panel():
	questing_panel.visible = false

# ---------------------------------------------------------------- Log

func add_log(line: String):
	if line.begins_with("——"):
		log_label.append_text("[b]%s[/b]\n" % line)
	elif line.ends_with(" phase"):
		log_label.append_text("[color=#e8c26a]%s[/color]\n" % line)
	else:
		log_label.append_text(line + "\n")
	if log_label.get_paragraph_count() > LOG_LINES * 2:
		log_label.remove_paragraph(0)

# ---------------------------------------------------------------- Prompts with buttons

# Shows `prompt` with one button per option; `callback` gets the chosen string
func show_options(prompt: String, options: Array, callback: Callable):
	prompt_label.text = prompt
	for child in options_box.get_children():
		options_box.remove_child(child)
		child.queue_free()
	for option: String in options:
		var button := Button.new()
		button.text = "%d. %s" % [options_box.get_child_count() + 1, option] if options.size() > 1 else option
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(0, 40)
		button.pressed.connect(func():
			hide_options()
			callback.call(option))
		options_box.add_child(button)
	prompt_panel.visible = true

func hide_options():
	prompt_panel.visible = false

# ---------------------------------------------------------------- Card picker

# Shows cards that are not on the table (hand, deck, discard...) as images to click.
# `cards` holds {"id", "texture", "name"}; `callback` gets the selected ids.
func show_picker(prompt: String, cards: Array, min_count: int, max_count: int, callback: Callable):
	_picker_selected.clear()
	_picker_min = min_count
	_picker_max = max_count
	_picker_callback = callback
	picker_label.text = prompt
	for child in picker_cards.get_children():
		picker_cards.remove_child(child)
		child.queue_free()
	for entry: Dictionary in cards:
		var button := TextureButton.new()
		button.texture_normal = entry["texture"]
		button.ignore_texture_size = true
		button.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		button.custom_minimum_size = PICKER_CARD_SIZE
		button.tooltip_text = entry["name"]
		button.toggle_mode = true
		button.focus_mode = Control.FOCUS_NONE
		var card_id: int = entry["id"]
		button.toggled.connect(func(on: bool): _on_picker_toggled(button, card_id, on))
		picker_cards.add_child(button)
	_update_picker_confirm()
	picker_panel.visible = true

func hide_picker():
	picker_panel.visible = false

func _on_picker_toggled(button: TextureButton, card_id: int, on: bool):
	if on:
		if _picker_max == 1 and not _picker_selected.is_empty():
			for other in picker_cards.get_children():
				if other != button:
					other.set_pressed_no_signal(false)
					other.modulate = Color.WHITE
			_picker_selected.clear()
		_picker_selected.append(card_id)
	else:
		_picker_selected.erase(card_id)
	button.modulate = Color(0.6, 1.0, 0.7) if on else Color.WHITE
	_update_picker_confirm()

func _update_picker_confirm():
	var count := _picker_selected.size()
	picker_confirm.disabled = count < _picker_min or count > _picker_max
	picker_confirm.text = "Confirm (%d)" % count if count > 0 else ("Confirm" if _picker_min > 0 else "Choose none")

func _on_picker_confirm():
	hide_picker()
	_picker_callback.call(_picker_selected.duplicate())

# ---------------------------------------------------------------- Game over

func show_game_over(victory: bool, reason: String, score: int, rounds: int):
	game_over_label.text = "%s\n\n%s\n\nRounds: %d    Score: %d" % [
		"Victory!" if victory else "Defeat", reason, rounds, score]
	game_over_panel.visible = true

# ---------------------------------------------------------------- Building the panels

static func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(0.07, 0.06, 0.05, 0.86)
	style.border_color = Color(0.55, 0.45, 0.25, 0.9)
	style.set_border_width_all(2)
	style.set_corner_radius_all(6)
	style.set_content_margin_all(12)
	return style

func _panel(anchor_preset: Control.LayoutPreset) -> PanelContainer:
	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", _panel_style())
	add_child(panel)
	panel.set_anchors_and_offsets_preset(anchor_preset)
	return panel

func _build_round_label():
	round_label = Label.new()
	round_label.add_theme_font_size_override("font_size", 22)
	round_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	round_label.add_theme_color_override("font_outline_color", Color.BLACK)
	round_label.add_theme_constant_override("outline_size", 6)
	round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(round_label)
	round_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	round_label.offset_left = -233
	round_label.offset_right = -33
	round_label.offset_top = 16

# The log is a short strip at the top; L expands it into a tall panel
func _build_log():
	log_panel = _panel(Control.PRESET_TOP_LEFT)
	log_panel.self_modulate = Color(1, 1, 1, 0.85)
	_layout_log()
	log_label = RichTextLabel.new()
	log_label.bbcode_enabled = true
	log_label.scroll_following = true
	log_label.add_theme_font_size_override("normal_font_size", 12)
	log_label.add_theme_font_size_override("bold_font_size", 13)
	log_label.mouse_filter = Control.MOUSE_FILTER_PASS
	log_panel.add_child(log_label)

func toggle_log():
	log_expanded = not log_expanded
	_layout_log()

func _layout_log():
	log_panel.offset_left = 16 if log_expanded else 190
	log_panel.offset_top = 80 if log_expanded else 8
	log_panel.offset_right = 420 if log_expanded else 640
	log_panel.offset_bottom = 600 if log_expanded else 84

# L: log. A: table regions. Space/Enter: confirm the picker, start a new game, or the main button (PASS/CONFIRM).
# 1-9: the nth option button, or toggle the nth card in the picker.
func _unhandled_key_input(event: InputEvent):
	var key := event as InputEventKey
	if not key.pressed or key.echo:
		return
	var number := _number_of(key.keycode)
	if key.keycode == KEY_L:
		toggle_log()
	elif key.keycode == KEY_A:
		PlayArea.regions_visible = not PlayArea.regions_visible
	elif key.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		if game_over_panel.visible:
			get_tree().reload_current_scene()
		elif picker_panel.visible:
			if not picker_confirm.disabled:
				_on_picker_confirm()
		elif not prompt_panel.visible:
			primary_shortcut.emit()
	elif number > 0:
		var buttons := (picker_cards if picker_panel.visible else options_box).get_children()
		if not (picker_panel.visible or prompt_panel.visible) or number > buttons.size():
			return
		var button: BaseButton = buttons[number - 1]
		if button.toggle_mode:
			button.button_pressed = not button.button_pressed
		else:
			button.pressed.emit()
	else:
		return
	get_viewport().set_input_as_handled()

static func _number_of(keycode: Key) -> int:
	if keycode >= KEY_1 and keycode <= KEY_9:
		return keycode - KEY_0
	if keycode >= KEY_KP_1 and keycode <= KEY_KP_9:
		return keycode - KEY_KP_0
	return 0

func _build_prompt():
	prompt_panel = _panel(Control.PRESET_CENTER)
	prompt_panel.custom_minimum_size = Vector2(380, 0)
	prompt_panel.offset_left = -190
	prompt_panel.offset_right = 190
	prompt_panel.offset_top = -160
	prompt_panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	prompt_panel.add_child(box)
	prompt_label = Label.new()
	prompt_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.add_theme_font_size_override("font_size", 18)
	box.add_child(prompt_label)
	options_box = VBoxContainer.new()
	box.add_child(options_box)
	prompt_panel.visible = false

func _build_picker():
	picker_panel = _panel(Control.PRESET_CENTER)
	picker_panel.offset_left = -440
	picker_panel.offset_right = 440
	picker_panel.offset_top = -260
	picker_panel.offset_bottom = 200
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	picker_panel.add_child(box)
	picker_label = Label.new()
	picker_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	picker_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	picker_label.add_theme_font_size_override("font_size", 18)
	box.add_child(picker_label)
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	box.add_child(scroll)
	picker_cards = HFlowContainer.new()
	picker_cards.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	picker_cards.alignment = FlowContainer.ALIGNMENT_CENTER
	scroll.add_child(picker_cards)
	picker_confirm = Button.new()
	picker_confirm.focus_mode = Control.FOCUS_NONE
	picker_confirm.custom_minimum_size = Vector2(200, 40)
	picker_confirm.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	picker_confirm.pressed.connect(_on_picker_confirm)
	box.add_child(picker_confirm)
	picker_panel.visible = false

func _build_game_over():
	game_over_panel = _panel(Control.PRESET_CENTER)
	game_over_panel.offset_left = -240
	game_over_panel.offset_right = 240
	game_over_panel.offset_top = -140
	game_over_panel.offset_bottom = 140
	var box := VBoxContainer.new()
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 16)
	game_over_panel.add_child(box)
	game_over_label = Label.new()
	game_over_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	game_over_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	game_over_label.add_theme_font_size_override("font_size", 22)
	box.add_child(game_over_label)
	var again := Button.new()
	again.focus_mode = Control.FOCUS_NONE
	again.text = "New game"
	again.custom_minimum_size = Vector2(200, 44)
	again.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	again.pressed.connect(func(): get_tree().reload_current_scene())
	box.add_child(again)
	game_over_panel.visible = false
