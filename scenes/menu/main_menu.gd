class_name MainMenu
extends Control

# The first screen: continue the last game, start a solo one, open the lobby, load a
# save, quit. Started with options for the table or the lobby (`-- seed=7`,
# `-- host=ABCD`), the game goes straight there (LaunchArgs).

const SCENE := "res://scenes/menu/main_menu.tscn"
const MAP := preload("res://assets/textures/Middle Earth Map.jpeg")
const TITLE_FONT := preload("res://assets/fonts/LOTRHeader.ttf")
const EYE_SHADER := preload("res://scenes/player/threat_eye.gdshader")
const GOLD := Color(1.0, 0.78, 0.3)
const QUIET := Color(0.55, 0.5, 0.42)
const BUTTON_SIZE := Vector2(320, 44)

# Tests point it at a file of their own
var last_save_path := SavedGame.LAST

var continue_button: Button
var solo_button: Button
var lobby_button: Button
var load_button: Button
var quit_button: Button
var status_label: Label
var _details_label: Label
var _file_dialog: FileDialog
var _last_save: Dictionary = {}

# Back to the menu from the table or the lobby. Leaves the network game only after the
# scene that shows it is gone
static func open(tree: SceneTree) -> void:
	LaunchArgs.spent = true
	tree.change_scene_to_file(SCENE)
	Net.leave()

func _ready() -> void:
	var asked := LaunchArgs.scene_for(LaunchArgs.current())
	if asked != "":
		get_tree().change_scene_to_file.call_deferred(asked)
		return
	_build()
	_show_last_game()
	(continue_button if not continue_button.disabled else solo_button).grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if GameExit.is_back(event):
		get_tree().quit()

# ---------------------------------------------------------------- Actions

func _play_solo() -> void:
	SavedGame.keep_last(last_save_path)
	LaunchArgs.spent = true
	get_tree().change_scene_to_file(LaunchArgs.TABLE_SCENE)

func _continue_last() -> void:
	_resume(_last_save)

func load_save(path: String) -> void:
	var save := SavedGame.read(path)
	if save.is_empty():
		status_label.text = "%s is not a saved game" % path.get_file()
	elif SavedGame.player_count(save) > 1:
		status_label.text = "%s is a game of %d players: only a solo game can be loaded" % [path.get_file(), SavedGame.player_count(save)]
	else:
		_resume(save)

func _resume(save: Dictionary) -> void:
	LaunchArgs.spent = true
	UndoHistory.resume_from(save, "Saved game")
	get_tree().change_scene_to_file(LaunchArgs.TABLE_SCENE)

func _show_last_game() -> void:
	_last_save = SavedGame.read(last_save_path)
	continue_button.disabled = true
	if _last_save.is_empty():
		_details_label.text = "No saved game yet"
		return
	if SavedGame.player_count(_last_save) > 1:
		_details_label.text = "The last game was not a solo one"
		return
	var engine := GameEngine.from_save(_last_save)
	var state := engine.state
	if state.game_over:
		_details_label.text = "The last game ended in %s, round %d" % [
			"victory" if state.result == GameState.Result.VICTORY else "defeat", state.round_number]
		return
	continue_button.disabled = false
	var phase: String = GameState.Phase.keys()[state.phase].capitalize()
	_details_label.text = "Round %d, %s" % [state.round_number, phase] if state.round_number > 0 else phase
	# The rules changed since it was saved, and the replay stops where they differ
	if engine.history.size() < _last_save["history"].size():
		_details_label.text += " (the rules changed since it was saved)"

# ---------------------------------------------------------------- Building

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var map := TextureRect.new()
	map.texture = MAP
	map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	map.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	map.modulate = Color(0.34, 0.29, 0.23)
	map.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(map)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 14)
	center.add_child(column)

	var eye := ColorRect.new()
	eye.material = ShaderMaterial.new()
	eye.material.shader = EYE_SHADER
	eye.material.set_shader_parameter("heat", 0.5)
	eye.custom_minimum_size = Vector2.ONE * 120
	eye.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(eye)
	column.add_child(_title("The Lord of the Rings", 52))
	column.add_child(_title("The Card Game", 28))

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", ScenarioUI._panel_style())
	panel.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(panel)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	panel.add_child(box)
	continue_button = _button(box, "Continue", GOLD, _continue_last)
	_details_label = _small_label(box)
	solo_button = _button(box, "Solo game", GOLD, _play_solo)
	lobby_button = _button(box, "Online lobby", GOLD, func(): get_tree().change_scene_to_file(LaunchArgs.LOBBY_SCENE))
	load_button = _button(box, "Load a save…", GOLD, func(): _file_dialog.popup_centered_ratio(0.7))
	quit_button = _button(box, "Quit", QUIET, func(): get_tree().quit())
	status_label = _small_label(box)
	status_label.add_theme_color_override("font_color", Color(1.0, 0.55, 0.5))

	var hint := Label.new()
	hint.text = "Shift+ESC quits from anywhere"
	hint.add_theme_font_size_override("font_size", 14)
	hint.add_theme_color_override("font_color", Color(0.85, 0.82, 0.75, 0.6))
	add_child(hint)
	# In the tree already: the theme's font decides its size
	hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT, Control.PRESET_MODE_MINSIZE, 40)

	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.use_native_dialog = true
	_file_dialog.current_dir = ProjectSettings.globalize_path("user://")
	_file_dialog.filters = PackedStringArray(["*.save ; Saved games"])
	_file_dialog.file_selected.connect(load_save)
	add_child(_file_dialog)

func _title(text: String, font_size: int) -> Label:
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
	return label

func _small_label(parent: Node) -> Label:
	var label := Label.new()
	label.custom_minimum_size = Vector2(BUTTON_SIZE.x, 0)
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 14)
	label.add_theme_color_override("font_color", Color(0.85, 0.82, 0.75))
	parent.add_child(label)
	return label

func _button(parent: Node, text: String, accent: Color, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = BUTTON_SIZE
	ScenarioUI._style_button(button, accent)
	# Unlike the table's, these take the focus: arrows and Enter move around the menu
	var focus := StyleBoxFlat.new()
	focus.draw_center = false
	focus.border_color = Color(1.0, 0.95, 0.8)
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(4)
	button.add_theme_stylebox_override("focus", focus)
	button.pressed.connect(action)
	parent.add_child(button)
	return button
