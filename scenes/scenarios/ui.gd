class_name ScenarioUI
extends CanvasLayer

signal primary_shortcut
signal action_pressed
signal undo_requested
signal redo_requested
# The Cancel button of a choice the player's own card asks for
signal cancel_requested
signal new_game_requested
signal menu_requested
# Ctrl or Cmd pressed and let go alone
signal full_control_toggled
# Shift+Space: pass every chance to act until the phase ends
signal pass_phase_requested
# A tab at the screen's edge: -1 the board on the left, 1 on the right
signal seat_tab_pressed(direction: int)

# 2D overlay of the scenario: phase track, the action banner (with the questing totals),
# the game log, and the panels for decisions that are not answered by clicking
# cards on the table.

const LOG_LINES := 200
const PICKER_CARD_SIZE := Vector2(150, 210)
const ACTION_FONT := preload("res://assets/fonts/Matrix Bold.ttf")
# The column at the bottom right: the phase track and, under it and as wide, the action
# banner. The track stays put, low enough for the card resolving above it to clear the
# encounter deck, and the banner grows downward, as far as the margin below. A text that
# doesn't fit there is written smaller, and cut only at the smallest size, so the button is
# always on screen
const COLUMN_MARGIN := 16.0
const TRACK_TOP := -238.0
const COLUMN_GAP := 8.0
const BANNER_MAX_HEIGHT := -TRACK_TOP - PhaseTrack.HEIGHT - COLUMN_GAP - COLUMN_MARGIN
const BANNER_PADDING := 14
const BANNER_FONT_SIZE := 15
const BANNER_MIN_FONT_SIZE := 10

# Banner tag and accent color by decision kind. Optional windows are calm blue;
# what the game is waiting on gets a warmer color, red for combat.
const ACTION_STYLES := {
	&"action_window": ["YOUR TURN", Color(0.4, 0.65, 1.0)],
	&"commit": ["QUEST", Color(1.0, 0.78, 0.3)],
	&"travel": ["TRAVEL", Color(0.45, 0.85, 0.5)],
	&"optional_engage": ["ENGAGE", Color(1.0, 0.55, 0.2)],
	&"engage_tie": ["ENGAGE", Color(1.0, 0.55, 0.2)],
	&"defend": ["DEFEND", Color(1.0, 0.35, 0.3)],
	&"enemy_order": ["ATTACKED", Color(1.0, 0.35, 0.3)],
	&"undefended_damage": ["DAMAGE", Color(1.0, 0.35, 0.3)],
	&"attack_target": ["ATTACK", Color(1.0, 0.35, 0.3)],
	&"attackers": ["ATTACK", Color(1.0, 0.35, 0.3)],
	&"mulligan": ["SETUP", Color(1.0, 0.78, 0.3)],
	&"response": ["RESPONSE", Color(0.75, 0.5, 1.0)],
}
const DEFAULT_ACTION_STYLE := ["CHOOSE", Color(0.75, 0.5, 1.0)]

var phase_track: PhaseTrack
var round_label: Label
var log_panel: PanelContainer
var log_label: RichTextLabel
var action_panel: PanelContainer
var action_tag: Label
var action_label: Label
var action_button: Button
var full_control_label: Label
var seat_tabs: Array[Button] = []
var _modifier_alone := false
# Quest power against the threat in the staging area, in the banner during the quest phase
var quest_totals: RichTextLabel
# How the attack being decided would end, in the banner too
var outcome_label: RichTextLabel
var quest_power := 0
var questing_threat := 0
var prompt_panel: PanelContainer
var prompt_label: Label
var options_box: VBoxContainer
var picker_panel: PanelContainer
var picker_label: Label
var picker_cards: HFlowContainer
var picker_confirm: Button
var game_over_panel: PanelContainer
var game_over_label: Label

# The log as added, so a rebuilt scene (undo) can show it again
var log_lines: Array[String] = []

# One in each place a choice is asked: the banner, the panel of options, the picker
var cancel_buttons: Array[Button] = []

var _picker_selected: Array[int] = []
var _picker_min := 0
var _picker_max := 0
var _picker_callback: Callable
var _picker_none_text := ""
var _action_style: StyleBoxFlat
var _action_pulse: Tween

func _ready():
	_build_round_label()
	_build_log()
	_build_phase_track()
	_build_action_banner()
	_build_prompt()
	_build_picker()
	_build_pile_viewer()
	_build_game_over()
	_build_seat_tabs()

func set_turn_phase(phase: Enums.TurnPhase):
	phase_track.set_phase(phase)

func set_round(round_number: int):
	round_label.text = "Round %d" % round_number

func set_willpower(power: int):
	quest_power = power
	_show_quest_totals()

func set_questing_threat(threat: int):
	questing_threat = threat
	_show_quest_totals()

func show_questing_panel():
	quest_totals.visible = true

func hide_questing_panel():
	quest_totals.visible = false

func _show_quest_totals():
	var color := "#8fd88a" if quest_power > questing_threat else ("#ff8a7a" if quest_power < questing_threat else "#e8c26a")
	quest_totals.text = "[color=%s]Power %d[/color]  vs  threat %d" % [color, quest_power, questing_threat]

# BBCode, or "" for nothing
func show_outcome(text: String):
	outcome_label.text = text
	outcome_label.visible = text != ""

# ---------------------------------------------------------------- Log

func add_log(line: String):
	log_lines.append(line)
	if log_lines.size() > LOG_LINES:
		log_lines.pop_front()
	if line.begins_with("——"):
		log_label.append_text("[b]%s[/b]\n" % line)
	elif line.ends_with(" phase"):
		log_label.append_text("[color=#e8c26a]%s[/color]\n" % line)
	else:
		log_label.append_text(line + "\n")
	if log_label.get_paragraph_count() > LOG_LINES * 2:
		log_label.remove_paragraph(0)

# ---------------------------------------------------------------- Action banner

# The decision answered on the table, under the phase track, colored by its
# kind, with the main button (PASS / CONFIRM / NONE)
static func accent_of(kind: StringName) -> Color:
	return ACTION_STYLES.get(kind, DEFAULT_ACTION_STYLE)[1]

func show_action(prompt: String, kind: StringName, button_text: String):
	var style: Array = ACTION_STYLES.get(kind, DEFAULT_ACTION_STYLE)
	var accent: Color = style[1]
	action_tag.text = style[0]
	action_tag.get_parent().get_theme_stylebox("panel").bg_color = accent
	_write_prompt(prompt, Color.WHITE)
	action_button.text = button_text
	action_button.visible = button_text != ""
	_style_button(action_button, accent)
	_action_style.border_color = accent
	_action_style.shadow_color = Color(accent, 0.6)
	action_panel.visible = true
	_pulse(accent)

# A passing message in the banner, like a card that can't be played now
func warn_action(text: String):
	_write_prompt(text, Color(1.0, 0.55, 0.5))

# A note in the banner while something is under way, like the payment a dragged card
# would make; `restore` puts the prompt back
func show_hint(text: String):
	_write_prompt(text, Color(1.0, 0.9, 0.6))

func restore_prompt(prompt: String):
	_write_prompt(prompt, Color.WHITE)

# ---------------------------------------------------------------- Boards

# One tab at each top corner of the screen for the boards beside the one in view
func _build_seat_tabs():
	for direction in [-1, 1]:
		var tab := Button.new()
		tab.focus_mode = Control.FOCUS_NONE
		tab.add_theme_font_override("font", ACTION_FONT)
		tab.add_theme_font_size_override("font_size", 15)
		tab.pressed.connect(func(): seat_tab_pressed.emit(direction))
		add_child(tab)
		var preset := Control.PRESET_TOP_LEFT if direction < 0 else Control.PRESET_TOP_RIGHT
		tab.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 10)
		tab.grow_horizontal = Control.GROW_DIRECTION_END if direction < 0 else Control.GROW_DIRECTION_BEGIN
		tab.visible = false
		seat_tabs.append(tab)

# `left` and `right` name the neighbors ("" for none); `lit` says which side has cards
# that answer the decision shown, in its `accent`
func show_seat_tabs(left: String, right: String, lit: Array, accent: Color):
	var texts := ["◀  %s" % left, "%s  ▶" % right]
	for i in 2:
		var tab := seat_tabs[i]
		var name_text: String = [left, right][i]
		tab.visible = name_text != ""
		tab.text = texts[i]
		_style_button(tab, accent if lit[i] else Color(0.55, 0.5, 0.42))

func show_full_control(on: bool):
	full_control_label.visible = on

func hide_action():
	action_panel.visible = false
	if _action_pulse:
		_action_pulse.kill()

func _pulse(accent: Color):
	if _action_pulse:
		_action_pulse.kill()
	_action_pulse = create_tween().set_loops().set_trans(Tween.TRANS_SINE)
	var dim := Color(accent, 0.15)
	var bright := Color(accent, 0.7)
	_action_pulse.tween_property(_action_style, "shadow_color", dim, 0.9)
	_action_pulse.tween_property(_action_style, "shadow_color", bright, 0.9)

# ---------------------------------------------------------------- Prompts with buttons

# Shows `prompt` with one button per option; `callback` gets the chosen string.
# `kind` colors the border like the action banner.
func show_options(prompt: String, options: Array, callback: Callable, kind: StringName = &""):
	prompt_label.text = prompt
	var accent := accent_of(kind)
	prompt_panel.get_theme_stylebox("panel").border_color = accent
	for child in options_box.get_children():
		options_box.remove_child(child)
		child.queue_free()
	for option: String in options:
		var button := Button.new()
		button.text = "%d. %s" % [options_box.get_child_count() + 1, option] if options.size() > 1 else option
		button.focus_mode = Control.FOCUS_NONE
		button.custom_minimum_size = Vector2(0, 40)
		_style_button(button, accent)
		button.pressed.connect(func():
			hide_options()
			callback.call(option))
		options_box.add_child(button)
	prompt_panel.visible = true

# Shows or hides the Cancel button beside the choice, wherever it is asked
func offer_cancel(on: bool):
	for button in cancel_buttons:
		button.visible = on

func _cancel_button(height: float) -> Button:
	var button := Button.new()
	button.text = "Cancel (Esc)"
	button.focus_mode = Control.FOCUS_NONE
	button.custom_minimum_size = Vector2(0, height)
	button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_style_button(button, Color(0.55, 0.5, 0.42))
	button.pressed.connect(func(): cancel_requested.emit())
	button.visible = false
	cancel_buttons.append(button)
	return button

func hide_options():
	prompt_panel.visible = false

# ---------------------------------------------------------------- Card picker

# Shows cards that are not on the table (hand, deck, discard...) as images to click.
# `cards` holds {"id", "texture", "name"}; `callback` gets the selected ids.
func show_picker(prompt: String, cards: Array, min_count: int, max_count: int, callback: Callable, kind: StringName = &"", none_text: String = "Choose none"):
	_picker_selected.clear()
	_picker_none_text = none_text
	picker_panel.get_theme_stylebox("panel").border_color = accent_of(kind)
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
	# A choice of one card is answered by the click, like on the table
	if on and _picker_max == 1:
		_picker_selected = [card_id]
		_on_picker_confirm()
		return
	if on:
		_picker_selected.append(card_id)
	else:
		_picker_selected.erase(card_id)
	button.modulate = Color(0.6, 1.0, 0.7) if on else Color.WHITE
	_update_picker_confirm()

func _update_picker_confirm():
	picker_confirm.visible = not (_picker_max == 1 and _picker_min == 1)
	var count := _picker_selected.size()
	picker_confirm.disabled = count < _picker_min or count > _picker_max
	picker_confirm.text = "Confirm (%d)" % count if count > 0 else ("Confirm" if _picker_min > 0 else _picker_none_text)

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
	round_label.add_theme_font_size_override("font_size", 15)
	round_label.add_theme_color_override("font_color", Color(0.95, 0.85, 0.6))
	round_label.add_theme_color_override("font_outline_color", Color.BLACK)
	round_label.add_theme_constant_override("outline_size", 4)
	round_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(round_label)
	round_label.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	round_label.offset_left = -233
	round_label.offset_right = -33
	round_label.offset_top = 16

# The log starts hidden; L shows it as a tall panel on the left
func _build_log():
	log_panel = _panel(Control.PRESET_TOP_LEFT)
	log_panel.self_modulate = Color(1, 1, 1, 0.85)
	log_panel.offset_left = 16
	log_panel.offset_top = 80
	log_panel.offset_right = 420
	log_panel.offset_bottom = 600
	log_panel.visible = false
	log_label = RichTextLabel.new()
	log_label.bbcode_enabled = true
	log_label.scroll_following = true
	log_label.add_theme_font_size_override("normal_font_size", 12)
	log_label.add_theme_font_size_override("bold_font_size", 13)
	log_label.mouse_filter = Control.MOUSE_FILTER_PASS
	log_panel.add_child(log_label)

func toggle_log():
	log_panel.visible = not log_panel.visible

# `control` in the bottom right column, its top (or, growing upward, its bottom) at `top`
func _put_in_column(control: Control, top: float):
	control.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	control.offset_left = -COLUMN_MARGIN - PhaseTrack.WIDTH
	control.offset_right = -COLUMN_MARGIN
	control.offset_top = top
	control.offset_bottom = top

func _build_phase_track():
	full_control_label = Label.new()
	full_control_label.text = "FULL CONTROL (Ctrl/Cmd)"
	full_control_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	full_control_label.add_theme_font_override("font", ACTION_FONT)
	full_control_label.add_theme_font_size_override("font_size", 14)
	full_control_label.add_theme_color_override("font_color", Color(1.0, 0.75, 0.3))
	full_control_label.add_theme_color_override("font_outline_color", Color.BLACK)
	full_control_label.add_theme_constant_override("outline_size", 4)
	full_control_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	full_control_label.visible = false
	full_control_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	add_child(full_control_label)
	_put_in_column(full_control_label, TRACK_TOP - COLUMN_GAP)
	# After the label, so the open list covers it
	phase_track = PhaseTrack.new()
	add_child(phase_track)
	_put_in_column(phase_track, TRACK_TOP)

func _build_action_banner():
	action_panel = _panel(Control.PRESET_BOTTOM_RIGHT)
	_put_in_column(action_panel, TRACK_TOP + PhaseTrack.HEIGHT + COLUMN_GAP)
	_action_style = action_panel.get_theme_stylebox("panel")
	_action_style.bg_color = Color(0.05, 0.045, 0.04, 0.94)
	_action_style.set_border_width_all(2)
	_action_style.shadow_size = 8
	_action_style.content_margin_left = BANNER_PADDING
	_action_style.content_margin_right = BANNER_PADDING
	_action_style.content_margin_top = 12
	_action_style.content_margin_bottom = 14
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 9)
	action_panel.add_child(box)
	var tag_panel := PanelContainer.new()
	var tag_style := StyleBoxFlat.new()
	tag_style.set_corner_radius_all(3)
	# The font's glyphs reach past its line box: room above and below keeps them inside
	tag_style.content_margin_left = 7
	tag_style.content_margin_right = 7
	tag_style.content_margin_top = 3
	tag_style.content_margin_bottom = 2
	tag_panel.add_theme_stylebox_override("panel", tag_style)
	tag_panel.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	box.add_child(tag_panel)
	action_tag = Label.new()
	action_tag.add_theme_font_override("font", ACTION_FONT)
	action_tag.add_theme_font_size_override("font_size", 11)
	action_tag.add_theme_color_override("font_color", Color(0.08, 0.06, 0.04))
	tag_panel.add_child(action_tag)
	action_label = Label.new()
	action_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	action_label.add_theme_font_override("font", ACTION_FONT)
	action_label.add_theme_font_size_override("font_size", BANNER_FONT_SIZE)
	action_label.add_theme_color_override("font_outline_color", Color.BLACK)
	action_label.add_theme_constant_override("outline_size", 3)
	action_label.add_theme_constant_override("line_spacing", 4)
	box.add_child(action_label)
	quest_totals = _banner_line(box)
	outcome_label = _banner_line(box)
	action_button = Button.new()
	action_button.focus_mode = Control.FOCUS_NONE
	action_button.custom_minimum_size = Vector2(96, 28)
	action_button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	action_button.add_theme_font_override("font", ACTION_FONT)
	action_button.add_theme_font_size_override("font_size", 13)
	action_button.button_down.connect(func(): action_pressed.emit())
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 6)
	box.add_child(buttons)
	buttons.add_child(action_button)
	var cancel := _cancel_button(28)
	cancel.add_theme_font_override("font", ACTION_FONT)
	cancel.add_theme_font_size_override("font_size", 12)
	buttons.add_child(cancel)
	action_panel.visible = false
	action_panel.minimum_size_changed.connect(_fit_banner)

func _write_prompt(text: String, color: Color):
	action_label.text = text
	action_label.add_theme_color_override("font_color", color)
	_fit_banner()

# The largest text that keeps the banner within its height. Runs again whenever anything
# in the banner changes size, like the totals and the outcome coming and going, so it
# measures the text itself: reading the label's size back would never settle
func _fit_banner():
	var room := BANNER_MAX_HEIGHT - _action_style.get_minimum_size().y
	var box := action_label.get_parent()
	for line: Control in box.get_children():
		if line != action_label and line.visible:
			room -= line.get_combined_minimum_size().y + box.get_theme_constant("separation")
	var spacing := action_label.get_theme_constant("line_spacing")
	var font_size := BANNER_FONT_SIZE
	var fitting := _lines_in(room, font_size, spacing)
	while _prompt_lines(font_size) > fitting and font_size > BANNER_MIN_FONT_SIZE:
		font_size -= 1
		fitting = _lines_in(room, font_size, spacing)
	var most := fitting if _prompt_lines(font_size) > fitting else -1
	if action_label.get_theme_font_size("font_size") != font_size:
		action_label.add_theme_font_size_override("font_size", font_size)
	if action_label.max_lines_visible != most:
		action_label.max_lines_visible = most

static func _lines_in(room: float, font_size: int, spacing: int) -> int:
	return maxi(floori(room / (ACTION_FONT.get_height(font_size) + spacing)), 1)

func _prompt_lines(font_size: int) -> int:
	var text := TextParagraph.new()
	text.width = PhaseTrack.WIDTH - 2 * BANNER_PADDING
	text.break_flags = TextServer.BREAK_MANDATORY | TextServer.BREAK_WORD_BOUND | TextServer.BREAK_ADAPTIVE
	text.add_string(action_label.text, ACTION_FONT, font_size)
	return text.get_line_count()

func _banner_line(box: VBoxContainer) -> RichTextLabel:
	var line := RichTextLabel.new()
	line.bbcode_enabled = true
	line.fit_content = true
	line.scroll_active = false
	# The descenders of p and q go past the line box the label measures
	line.clip_contents = false
	line.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	line.add_theme_font_override("normal_font", ACTION_FONT)
	line.add_theme_font_size_override("normal_font_size", 13)
	line.add_theme_constant_override("line_separation", 6)
	line.add_theme_color_override("default_color", Color(0.85, 0.82, 0.75))
	line.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.visible = false
	box.add_child(line)
	return line

# Filled with the accent color, darker text; lighter on hover
static func _style_button(button: Button, accent: Color):
	for state in ["normal", "hover", "pressed", "disabled"]:
		var style := StyleBoxFlat.new()
		style.set_corner_radius_all(4)
		style.content_margin_left = 12
		style.content_margin_right = 12
		style.content_margin_top = 3
		style.content_margin_bottom = 3
		match state:
			"normal": style.bg_color = accent.darkened(0.15)
			"hover": style.bg_color = accent.lightened(0.15)
			"pressed": style.bg_color = accent.darkened(0.35)
			"disabled": style.bg_color = Color(accent.darkened(0.6), 0.8)
		button.add_theme_stylebox_override(state, style)
	for color in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color"]:
		button.add_theme_color_override(color, Color(0.08, 0.06, 0.04))

# Ctrl/Cmd alone: full control on or off. Ctrl/Cmd+Z: undo, with Shift: redo. L: log.
# M: sound on or off. A: table regions. Space/Enter: confirm the picker, start a new game, or the main button
# (PASS/CONFIRM); Shift+Space: pass until the phase ends. 1-9: the nth option button, or
# toggle the nth card in the picker.
func _unhandled_key_input(event: InputEvent):
	var key := event as InputEventKey
	if key.keycode in [KEY_CTRL, KEY_META]:
		if key.pressed and not key.echo:
			_modifier_alone = true
		elif not key.pressed and _modifier_alone:
			_modifier_alone = false
			full_control_toggled.emit()
		return
	if not key.pressed or key.echo:
		return
	_modifier_alone = false
	# Undo and New game reload the scene, which takes this node out of the tree
	var viewport := get_viewport()
	var number := _number_of(key.keycode)
	if pile_viewer.visible:
		if key.keycode in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
			hide_pile()
		viewport.set_input_as_handled()
		return
	if key.keycode == KEY_Z and key.is_command_or_control_pressed():
		if key.shift_pressed:
			redo_requested.emit()
		else:
			undo_requested.emit()
	elif key.keycode == KEY_L:
		toggle_log()
	elif key.keycode == KEY_M:
		TableSounds.toggle_muted()
		add_log("[color=#fc6]Sound %s[/color]" % ("off" if TableSounds.muted else "on"))
	elif key.keycode == KEY_A:
		PlayArea.regions_visible = not PlayArea.regions_visible
	elif key.keycode == KEY_SPACE and key.shift_pressed and not game_over_panel.visible and not picker_panel.visible:
		pass_phase_requested.emit()
	elif key.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER]:
		if game_over_panel.visible:
			new_game_requested.emit()
		elif picker_panel.visible:
			if not picker_confirm.disabled:
				_on_picker_confirm()
		elif not prompt_panel.visible and action_panel.visible:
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
	viewport.set_input_as_handled()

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
	box.add_child(_cancel_button(36))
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
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	buttons.add_theme_constant_override("separation", 12)
	box.add_child(buttons)
	buttons.add_child(picker_confirm)
	buttons.add_child(_cancel_button(40))
	picker_panel.visible = false

# ---------------------------------------------------------------- Pile viewer

# Clicking a discard pile lays its cards out over the dimmed table, newest first, as
# digital card games show a graveyard. The encounter deck (sorted, never in order) and
# the quest (the stage in play and the ones ahead) open the same way. A click off the cards, ESC or the X closes it.
# While it is open the table under it takes no mouse or keys
static var viewing_pile := false

# Whether something laid over the table keeps the mouse from it: a pile being viewed, or
# the coach explaining something
static func table_is_covered() -> bool:
	return viewing_pile or Coach.covering

var pile_viewer: Control
var _pile_title: Label
var _pile_row: HBoxContainer
var _pile_scroll: ScrollContainer
const PILE_CARD_SIZE := Vector2(180, 252)
const PILE_HOVER_SCALE := 1.12

# count: what the number after the title says, by default how many pictures there are
func show_pile(title: String, textures: Array, count: String = "") -> void:
	for child in _pile_row.get_children():
		_pile_row.remove_child(child)
		child.queue_free()
	for texture: Texture2D in textures:
		_pile_row.add_child(_pile_card(texture))
	_pile_title.text = "%s  (%s)" % [title, count if count != "" else str(textures.size())]
	_pile_scroll.scroll_horizontal = 0
	pile_viewer.visible = true
	viewing_pile = true

func hide_pile() -> void:
	pile_viewer.visible = false
	viewing_pile = false

func _pile_card(texture: Texture2D) -> TextureRect:
	var rect := TextureRect.new()
	rect.texture = texture
	rect.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	# As tall as any other card, as wide as the picture: quest sides lie in landscape
	rect.custom_minimum_size = Vector2(PILE_CARD_SIZE.y * texture.get_width() / texture.get_height(), PILE_CARD_SIZE.y) \
		if texture != null else PILE_CARD_SIZE
	# Wheel events go on to the scroll; a click on a card is kept from closing the view
	rect.mouse_filter = Control.MOUSE_FILTER_PASS
	rect.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
			rect.accept_event())
	rect.mouse_entered.connect(func(): _lift_pile_card(rect, true))
	rect.mouse_exited.connect(func(): _lift_pile_card(rect, false))
	return rect

func _lift_pile_card(rect: TextureRect, on: bool):
	rect.pivot_offset = rect.size * 0.5
	rect.z_index = 1 if on else 0
	rect.create_tween().tween_property(rect, "scale", Vector2.ONE * (PILE_HOVER_SCALE if on else 1.0), 0.1) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func _close_on_click(event: InputEvent):
	var button := event as InputEventMouseButton
	if button != null and button.pressed and button.button_index in [MOUSE_BUTTON_LEFT, MOUSE_BUTTON_RIGHT]:
		hide_pile()

func _build_pile_viewer():
	# Static, so a pile left open by an undo (which reloads the scene) must not block the new one
	viewing_pile = false
	pile_viewer = Control.new()
	pile_viewer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(pile_viewer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.72)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.gui_input.connect(_close_on_click)
	pile_viewer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_and_offsets_preset(Control.PRESET_HCENTER_WIDE)
	box.anchor_top = 0.5
	box.anchor_bottom = 0.5
	box.offset_left = 40
	box.offset_right = -40
	box.offset_top = -PILE_CARD_SIZE.y * 0.5 - 70
	box.offset_bottom = PILE_CARD_SIZE.y * 0.5 + 50
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 6)
	pile_viewer.add_child(box)
	var header := HBoxContainer.new()
	header.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(header)
	_pile_title = Label.new()
	_pile_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_pile_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_pile_title.add_theme_font_override("font", ACTION_FONT)
	_pile_title.add_theme_font_size_override("font_size", 22)
	header.add_child(_pile_title)
	var close := Button.new()
	close.text = "✕"
	close.focus_mode = Control.FOCUS_NONE
	close.custom_minimum_size = Vector2(36, 36)
	close.pressed.connect(hide_pile)
	header.add_child(close)
	_pile_scroll = ScrollContainer.new()
	_pile_scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_pile_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_pile_scroll.gui_input.connect(_close_on_click)
	box.add_child(_pile_scroll)
	# Room around the row, so a card lifted by the hover isn't clipped
	var margin := MarginContainer.new()
	margin.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	margin.mouse_filter = Control.MOUSE_FILTER_PASS
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 24)
	_pile_scroll.add_child(margin)
	_pile_row = HBoxContainer.new()
	_pile_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_pile_row.mouse_filter = Control.MOUSE_FILTER_PASS
	_pile_row.add_theme_constant_override("separation", 14)
	margin.add_child(_pile_row)
	pile_viewer.visible = false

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
	game_over_label.add_theme_font_size_override("font_size", 15)
	box.add_child(game_over_label)
	var again := Button.new()
	again.focus_mode = Control.FOCUS_NONE
	again.text = "New game"
	again.custom_minimum_size = Vector2(200, 44)
	again.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	again.pressed.connect(func(): new_game_requested.emit())
	box.add_child(again)
	var menu := Button.new()
	menu.focus_mode = Control.FOCUS_NONE
	menu.text = "Main menu"
	menu.custom_minimum_size = Vector2(200, 44)
	menu.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	menu.pressed.connect(func(): menu_requested.emit())
	box.add_child(menu)
	game_over_panel.visible = false
