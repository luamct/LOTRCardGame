class_name Lobby
extends Control

# Before a network game: host one or join one by address and port, pick a deck from
# assets/resources/decks/, say you are ready, and the host starts. When the game
# starts (or, for someone rejoining, as soon as the host sends it) the table takes
# over: Scenario finds the game in the autoload `Net`.
#
# Open it with: Godot --path . res://scenes/lobby/lobby.tscn
# Command line, after `--`, to skip the clicking (testing two windows on one machine):
#   name=<name>  deck=<deck file name>  port=<n>  host  join=<address>[:<port>]  ready  start
# `start` makes the host start as soon as everyone is ready.
# What comes from the command line is for that run only: the saved settings are the ones
# last used by clicking.

const DECKS_DIR := "res://assets/resources/decks/"
const SCENARIO_SCENE := "res://scenes/scenarios/scenario.tscn"
const SETTINGS_PATH := "user://network.cfg"

var _name_edit: LineEdit
var _deck_option: OptionButton
var _address_edit: LineEdit
var _port_edit: SpinBox
var _host_button: Button
var _join_button: Button
var _ready_check: CheckButton
var _start_button: Button
var _seats_label: RichTextLabel
var _status_label: Label
var _decks: Array[String] = []
var _auto_start := false

func _ready() -> void:
	_build()
	_load_settings()
	Net.seats_changed.connect(_refresh)
	Net.connection_changed.connect(func(on: bool): _status("Connected" if on else "Connection lost, trying again…"); _refresh())
	Net.refused.connect(func(reason: String): _status("The host said: " + reason); _refresh())
	Net.note.connect(_status)
	Net.game_ready.connect(_enter_game)
	_refresh()
	_apply_command_line()

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
		Net.leave()
		get_tree().quit()

# ---------------------------------------------------------------- Actions

func host() -> void:
	var error := Net.host_game(_player_name(), _deck(), int(_port_edit.value))
	if error != OK:
		_status("Could not open port %d (%s)" % [int(_port_edit.value), error_string(error)])
		return
	_status("Hosting on port %d. Others join with this machine's address" % int(_port_edit.value))
	_refresh()

func join() -> void:
	var error := Net.join_game(_player_name(), _deck(), _address_edit.text.strip_edges(), int(_port_edit.value))
	if error != OK:
		_status("Could not connect (%s)" % error_string(error))
	else:
		_status("Connecting to %s:%d…" % [_address_edit.text.strip_edges(), int(_port_edit.value)])
	_refresh()

func _enter_game(label: String) -> void:
	UndoHistory.set_network_label(label)
	get_tree().change_scene_to_file(SCENARIO_SCENE)

func _refresh() -> void:
	var active := Net.active
	_host_button.disabled = active
	_join_button.disabled = active
	_name_edit.editable = not active
	_address_edit.editable = not active
	_ready_check.visible = Net.client != null
	_start_button.visible = Net.is_host
	_start_button.disabled = not (Net.is_host and Net.host.can_start())
	var lines: Array[String] = []
	var seats := Net.seats
	for i in seats.size():
		var seat: Dictionary = seats[i]
		var state := "ready" if seat["ready"] else "not ready"
		if not seat["connected"]:
			state = "offline"
		lines.append("%d. [b]%s[/b]  —  %s  —  %s%s" % [i + 1, seat["name"], _deck_name(seat["deck"]), state,
			"  (you)" if i == Net.seat else ""])
	_seats_label.text = "\n".join(lines) if not lines.is_empty() else "[color=#888]No game yet: host one, or join one[/color]"
	if _auto_start and Net.is_host and Net.host.can_start() and Net.seats.size() > 1:
		Net.start_game()

func _status(text: String) -> void:
	_status_label.text = text

func _player_name() -> String:
	var text := _name_edit.text.strip_edges()
	return text if text != "" else "Player"

func _deck() -> String:
	return _decks[_deck_option.selected] if _deck_option.selected >= 0 else ""

static func _deck_name(path: String) -> String:
	return path.get_file().get_basename()

# ---------------------------------------------------------------- Settings and command line

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(SETTINGS_PATH) != OK:
		return
	_name_edit.text = config.get_value("lobby", "name", "")
	_address_edit.text = config.get_value("lobby", "address", "127.0.0.1")
	_port_edit.value = config.get_value("lobby", "port", NetSession.DEFAULT_PORT)
	_select_deck(config.get_value("lobby", "deck", ""))

func _save_settings() -> void:
	var config := ConfigFile.new()
	config.set_value("lobby", "name", _name_edit.text)
	config.set_value("lobby", "address", _address_edit.text)
	config.set_value("lobby", "port", int(_port_edit.value))
	config.set_value("lobby", "deck", _deck())
	config.save(SETTINGS_PATH)

func _select_deck(path_or_name: String) -> void:
	for i in _decks.size():
		if _decks[i] == path_or_name or _deck_name(_decks[i]) == path_or_name:
			_deck_option.select(i)

func _apply_command_line() -> void:
	var act := ""
	for arg in OS.get_cmdline_user_args():
		var value := arg.get_slice("=", 1)
		match arg.get_slice("=", 0):
			"name":
				_name_edit.text = value
			"deck":
				_select_deck(value)
			"port":
				_port_edit.value = int(value)
			"host":
				act = "host"
			"join":
				act = "join"
				_address_edit.text = value.get_slice(":", 0)
				if value.contains(":"):
					_port_edit.value = int(value.get_slice(":", 1))
			"ready":
				_ready_check.button_pressed = true
			"start":
				_auto_start = true
	if act == "host":
		host()
	elif act == "join":
		join()
		if _ready_check.button_pressed:
			Net.set_ready(true)

# ---------------------------------------------------------------- Building

func _build() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color(0.09, 0.08, 0.07)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(background)

	var panel := PanelContainer.new()
	panel.add_theme_stylebox_override("panel", ScenarioUI._panel_style())
	panel.custom_minimum_size = Vector2(560, 0)
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	panel.add_child(box)

	var title := Label.new()
	title.text = "Passage Through Mirkwood — network game"
	title.add_theme_font_size_override("font_size", 22)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	box.add_child(title)

	var form := GridContainer.new()
	form.columns = 2
	form.add_theme_constant_override("h_separation", 12)
	box.add_child(form)
	_name_edit = _field(form, "Name", LineEdit.new())
	_name_edit.placeholder_text = "Your name"
	_deck_option = _field(form, "Deck", OptionButton.new())
	for file in DirAccess.get_files_at(DECKS_DIR):
		var path := DECKS_DIR + file.trim_suffix(".remap")
		if path.ends_with(".tres") and path not in _decks:
			_decks.append(path)
			_deck_option.add_item(_deck_name(path))
	_select_deck("decklist_1")
	_deck_option.item_selected.connect(func(_i: int): Net.set_deck(_deck()))
	_address_edit = _field(form, "Host address", LineEdit.new())
	_address_edit.text = "127.0.0.1"
	_port_edit = _field(form, "Port", SpinBox.new())
	_port_edit.min_value = 1024
	_port_edit.max_value = 65535
	_port_edit.value = NetSession.DEFAULT_PORT

	var buttons := HBoxContainer.new()
	buttons.add_theme_constant_override("separation", 8)
	box.add_child(buttons)
	_host_button = _button(buttons, "Host a game", func(): _save_settings(); host())
	_join_button = _button(buttons, "Join", func(): _save_settings(); join())
	_button(buttons, "Leave", func(): Net.leave(); _status(""); _refresh())
	_button(buttons, "Play alone", func(): Net.leave(); get_tree().change_scene_to_file(SCENARIO_SCENE))

	var players_title := Label.new()
	players_title.text = "Players"
	box.add_child(players_title)
	_seats_label = RichTextLabel.new()
	_seats_label.bbcode_enabled = true
	_seats_label.fit_content = true
	_seats_label.custom_minimum_size = Vector2(0, 90)
	box.add_child(_seats_label)

	var bottom := HBoxContainer.new()
	box.add_child(bottom)
	_ready_check = CheckButton.new()
	_ready_check.text = "Ready"
	_ready_check.focus_mode = Control.FOCUS_NONE
	_ready_check.toggled.connect(func(on: bool): Net.set_ready(on))
	bottom.add_child(_ready_check)
	_start_button = _button(bottom, "Start the game", func(): Net.start_game())

	_status_label = Label.new()
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_status_label.add_theme_color_override("font_color", Color(0.75, 0.8, 0.9))
	box.add_child(_status_label)

func _field(form: GridContainer, label_text: String, control: Control) -> Variant:
	var label := Label.new()
	label.text = label_text
	form.add_child(label)
	control.custom_minimum_size = Vector2(320, 0)
	form.add_child(control)
	return control

func _button(parent: Node, text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.focus_mode = Control.FOCUS_NONE
	button.pressed.connect(action)
	parent.add_child(button)
	return button
