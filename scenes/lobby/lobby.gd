class_name Lobby
extends Control

# Before a network game: host one or join one, pick a deck (DeckPicker),
# say you are ready, and the host starts. When the game starts (or, for someone
# rejoining, as soon as the host sends it) the table takes over: Scenario finds the
# game in the autoload `Net`.
#
# One panel in two steps: before connecting (name, deck, host or join), and in a room
# (the code, who is there, ready or start). `_refresh` shows what the step needs.
#
# Two ways to connect: online, through the relay, with a room code the host gets and
# passes on (the host asks for its last code again, so a host that restarts gets its
# room and its guests back); or directly, by the host's address and port, behind a link.
#
# Open it with: godot --path . res://scenes/lobby/lobby.tscn
# Command line, after `--`, to skip the clicking (testing two windows on one machine):
#   name=<name>  deck=<deck file name>  ready  start
#   online: [relay=<url>]  host[=<code>]  join=<code>
#   direct: port=<n>  host  join=<address>[:<port>]
# `online` or `direct` picks the way (else the saved one); `relay=` means online.
# `start` makes the host start as soon as everyone is ready.
# What comes from the command line is for that run only: the saved settings are the ones
# last used by clicking.

const SCENARIO_SCENE := "res://scenes/scenarios/scenario.tscn"
const SETTINGS_PATH := "user://network.cfg"
const ONLINE := 0
const DIRECT := 1

# Tests point it at a file of their own
var settings_path := SETTINGS_PATH

var _way := ONLINE
var _name_row: Control
var _name_edit: LineEdit
var _deck_button: Button
var _deck_spheres: HBoxContainer
var _host_button: Button
var _code_row: Control
var _code_edit: LineEdit
var _direct_row: Control
var _address_edit: LineEdit
var _port_edit: LineEdit
var _way_link: Button
var _back_button: Button
var _room_row: Control
var _room_label: Label
var _seats_box: VBoxContainer
var _warning_label: Label
var _ready_button: Button
var _start_button: Button
var _leave_button: Button
var _status_label: Label
var _deck_path := DeckCatalog.default_deck()
var _auto_start := false
var _auto_ready := false
var _relay_url := NetSession.RELAY_URL
# The room this machine hosted last, asked for again when it hosts
var _last_room := ""
var _remember_room := false
# What Enter does in the step on screen: it takes the focus when the step changes
var _main_button: Button

func _ready() -> void:
	_build()
	_load_settings()
	Net.seats_changed.connect(_refresh)
	Net.connection_changed.connect(func(on: bool): _status("Connected" if on else "Connection lost, trying again…", not on); _refresh())
	# Deferred: a refusal for good leaves the game right after this
	Net.refused.connect(func(reason: String): _status("The host said: " + reason, true); _refresh.call_deferred())
	Net.note.connect(func(text: String): _status(text))
	Net.game_ready.connect(_enter_game)
	Net.room_opened.connect(_on_room_opened)
	_refresh()
	if _name_edit.text == "":
		_name_edit.grab_focus()
	_apply_command_line()

func _unhandled_key_input(event: InputEvent) -> void:
	if GameExit.is_back(event):
		get_viewport().set_input_as_handled()
		MainMenu.open.call_deferred(get_tree())

# ---------------------------------------------------------------- Actions

func host() -> void:
	if _online():
		var error := Net.host_online(_player_name(), _deck(), _relay_url, _last_room)
		if error != OK:
			_status("Could not reach the relay (%s)" % error_string(error), true)
		else:
			_status("Opening a room on the relay…")
		_refresh()
		return
	var error := Net.host_game(_player_name(), _deck(), _port())
	if error != OK:
		_status("Could not open port %d (%s)" % [_port(), error_string(error)], true)
		return
	_status("Hosting on port %d. Others join with this machine's address" % _port())
	_refresh()

func join() -> void:
	if _online():
		var code := RelayServer.normalize_code(_code_edit.text)
		if code.length() != RelayServer.CODE_LENGTH:
			_status("A room code has %d letters" % RelayServer.CODE_LENGTH, true)
			return
		var error := Net.join_online(_player_name(), _deck(), code, _relay_url)
		if error != OK:
			_status("Could not reach the relay (%s)" % error_string(error), true)
		else:
			_status("Joining room %s…" % code)
		_refresh()
		return
	var error := Net.join_game(_player_name(), _deck(), _address_edit.text.strip_edges(), _port())
	if error != OK:
		_status("Could not connect (%s)" % error_string(error), true)
	else:
		_status("Connecting to %s:%d…" % [_address_edit.text.strip_edges(), _port()])
	_refresh()

func _on_room_opened(code: String) -> void:
	_status("The others join with this code")
	if _remember_room and code != _last_room:
		_last_room = code
		var config := ConfigFile.new()
		config.load(settings_path)
		config.set_value("online", "room", code)
		config.save(settings_path)
	_refresh()

func leave() -> void:
	Net.leave()
	_status("")
	_refresh()

func _online() -> bool:
	return _way == ONLINE

func _port() -> int:
	return clampi(int(_port_edit.text), 1024, 65535) if _port_edit.text.is_valid_int() else NetSession.DEFAULT_PORT

func _enter_game(label: String) -> void:
	UndoHistory.set_network_label(label)
	get_tree().change_scene_to_file(SCENARIO_SCENE)

func _refresh() -> void:
	var in_room := Net.active
	for control: Control in [_name_row, _host_button, _way_link, _back_button]:
		control.visible = not in_room
	_code_row.visible = not in_room and _online()
	_direct_row.visible = not in_room and not _online()
	_way_link.text = "Direct connection" if _online() else "Use a room code"

	_leave_button.visible = in_room
	_room_row.visible = in_room and Net.is_host and Net.online and Net.connected
	_room_label.text = Net.room
	_start_button.visible = in_room and Net.is_host
	_start_button.disabled = not (Net.is_host and Net.host.can_start())
	_ready_button.visible = Net.client != null and not Net.seats.is_empty()
	if Net.client != null:
		_ready_button.set_pressed_no_signal(Net.client.ready)
		_ready_button.text = "Ready ✓" if Net.client.ready else "Ready"
	_show_seats(Net.seats)
	_warning_label.text = "\n".join(_warnings(Net.seats))
	_warning_label.visible = _warning_label.text != ""

	var main_button := _host_button
	if in_room:
		main_button = _start_button if Net.is_host else (_ready_button if _ready_button.visible else _leave_button)
	if main_button != _main_button:
		_main_button = main_button
		_main_button.grab_focus()
	if _auto_start and Net.is_host and Net.host.can_start() and Net.seats.size() > 1:
		Net.start_game()

# A line per player: name, deck, and whether they are ready
func _show_seats(seats: Array) -> void:
	_seats_box.visible = not seats.is_empty()
	for row in _seats_box.get_children():
		_seats_box.remove_child(row)
		row.queue_free()
	for i in seats.size():
		var seat: Dictionary = seats[i]
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 10)
		# The same with and without the taller check mark
		row.custom_minimum_size.y = 28
		_seats_box.add_child(row)
		_cell(row, seat["name"] + (" (you)" if i == Net.seat else ""), 18, MenuStyle.TEXT, 1.0)
		_cell(row, DeckCatalog.title(seat["deck"]), 14, Color(MenuStyle.TEXT, 0.6), 1.0)
		var mark := _cell(row, "✓" if seat["ready"] else "…", 18, MenuStyle.GOLD if seat["ready"] else MenuStyle.QUIET)
		if not seat["connected"]:
			mark.text = "offline"
			mark.add_theme_font_size_override("font_size", 14)
			mark.add_theme_color_override("font_color", MenuStyle.PROBLEM)

# With a `share` of the row it is cut short to fit; without one it takes what it needs
func _cell(row: Control, text: String, font_size: int, color: Color, share := 0.0) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	if share > 0.0:
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		label.size_flags_stretch_ratio = share
		label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	row.add_child(label)
	return label

# Every seat sees them, so whoever has the repeated hero can pick another deck. An
# illegal deck is only a warning: the game can be played with it
static func _warnings(seats: Array) -> Array[String]:
	var lines: Array[String] = []
	var shared := GameSetup.shared_heroes(seats.map(func(seat: Dictionary): return load(seat["deck"])))
	if not shared.is_empty():
		lines.append("%s in more than one deck: pick another to start" % ", ".join(shared))
	var illegal: Array[String] = []
	var problem := ""
	for seat: Dictionary in seats:
		var problems := (load(seat["deck"]) as DeckList).problems()
		if not problems.is_empty():
			illegal.append(seat["name"])
			problem = problems[0]
	if illegal.size() == 1:
		lines.append("%s's deck is not legal: %s" % [illegal[0], problem])
	elif illegal.size() > 1:
		lines.append("Decks not legal: %s" % ", ".join(illegal))
	return lines

func _status(text: String, problem := false) -> void:
	_status_label.text = text
	_status_label.add_theme_color_override("font_color", MenuStyle.PROBLEM if problem else MenuStyle.TEXT)

func _player_name() -> String:
	var text := _name_edit.text.strip_edges()
	return text if text != "" else "Player"

func _deck() -> String:
	return _deck_path

# ---------------------------------------------------------------- Settings and command line

func _load_settings() -> void:
	var config := ConfigFile.new()
	if config.load(settings_path) != OK:
		return
	_name_edit.text = config.get_value("lobby", "name", "")
	_address_edit.text = config.get_value("lobby", "address", "127.0.0.1")
	_port_edit.text = str(config.get_value("lobby", "port", NetSession.DEFAULT_PORT))
	_way = config.get_value("lobby", "way", ONLINE)
	_code_edit.text = config.get_value("lobby", "code", "")
	_last_room = config.get_value("online", "room", "")
	# A deck that left the list is not kept
	var saved: String = config.get_value("lobby", "deck", "")
	if not DeckCatalog.entry_of(saved).is_empty():
		_select_deck(saved)

func _save_settings() -> void:
	_remember_room = true
	var config := ConfigFile.new()
	config.load(settings_path)
	config.set_value("lobby", "way", _way)
	config.set_value("lobby", "code", RelayServer.normalize_code(_code_edit.text))
	config.set_value("lobby", "name", _name_edit.text)
	config.set_value("lobby", "address", _address_edit.text)
	config.set_value("lobby", "port", _port())
	config.set_value("lobby", "deck", _deck())
	config.save(settings_path)

# Any deck file is good on the command line, on the list or not
func _select_deck(path: String) -> void:
	if not ResourceLoader.exists(path):
		push_warning("No deck at %s" % path)
		return
	_deck_path = path
	_deck_button.text = DeckCatalog.title(path)
	for icon in _deck_spheres.get_children():
		_deck_spheres.remove_child(icon)
		icon.queue_free()
	DeckPicker.sphere_icons(_deck_spheres, load(path), 26)

func _choose_deck() -> void:
	DeckPicker.open(self, "Use this deck", _deck_path, func(path: String):
		_select_deck(path)
		Net.set_deck(path))

func _apply_command_line() -> void:
	var act := ""
	var join_to := ""
	for arg in LaunchArgs.current():
		var value := arg.get_slice("=", 1)
		match arg.get_slice("=", 0):
			"name":
				_name_edit.text = value
			"deck":
				_select_deck(DeckCatalog.DIR + value + ".tres")
			"port":
				_port_edit.text = value
			"online":
				_way = ONLINE
			"direct":
				_way = DIRECT
			"relay":
				_relay_url = value
				_way = ONLINE
			"host":
				act = "host"
				if value != "":
					_last_room = value
			"join":
				act = "join"
				join_to = value
			"ready":
				_auto_ready = true
			"start":
				_auto_start = true
	if act == "join":
		if _online():
			_code_edit.text = join_to
		else:
			_address_edit.text = join_to.get_slice(":", 0)
			if join_to.contains(":"):
				_port_edit.text = join_to.get_slice(":", 1)
	_refresh()
	if act == "host":
		host()
	elif act == "join":
		join()
		if _auto_ready:
			Net.set_ready(true)
			_refresh()

# ---------------------------------------------------------------- Building

func _build() -> void:
	var column := MenuStyle.screen(self)
	MenuStyle.eye(column, 72)
	MenuStyle.title(column, "Online lobby", 40)
	var box := MenuStyle.panel(column)

	_room_row = HBoxContainer.new()
	_room_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_room_row.add_theme_constant_override("separation", 12)
	box.add_child(_room_row)
	_room_label = MenuStyle.title(_room_row, "", 40)
	MenuStyle.link(_room_row, "Copy", func(): DisplayServer.clipboard_set(Net.room); _status("Code %s copied" % Net.room)) \
		.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	_seats_box = VBoxContainer.new()
	_seats_box.add_theme_constant_override("separation", 4)
	box.add_child(_seats_box)
	_warning_label = MenuStyle.small_label(box)
	_warning_label.add_theme_color_override("font_color", Color(1.0, 0.8, 0.4))

	_name_row = _row(box, "Name")
	_name_edit = MenuStyle.line_edit(_name_row, "Your name")
	var deck_row := _row(box, "Deck")
	_deck_button = MenuStyle.field_button(deck_row, _choose_deck)
	_deck_spheres = HBoxContainer.new()
	_deck_spheres.add_theme_constant_override("separation", 4)
	deck_row.add_child(_deck_spheres)
	_select_deck(_deck_path)

	_host_button = MenuStyle.button(box, "Host a game", MenuStyle.GOLD, func(): _save_settings(); host())
	_code_row = _row(box)
	_code_edit = MenuStyle.line_edit(_code_row, "Room code")
	_code_edit.max_length = RelayServer.CODE_LENGTH
	_direct_row = _row(box)
	_address_edit = MenuStyle.line_edit(_direct_row, "Host address")
	_address_edit.text = "127.0.0.1"
	_port_edit = MenuStyle.line_edit(_direct_row, "Port")
	_port_edit.text = str(NetSession.DEFAULT_PORT)
	_port_edit.max_length = 5
	_port_edit.size_flags_stretch_ratio = 0.5
	_port_edit.tooltip_text = "The port, to host or to join"
	for field: LineEdit in [_code_edit, _address_edit, _port_edit]:
		field.custom_minimum_size.y = MenuStyle.BUTTON_SIZE.y
		field.text_submitted.connect(func(_text: String): _save_settings(); join())
	for row: Control in [_code_row, _direct_row]:
		var button := MenuStyle.button(row, "Join", MenuStyle.GOLD, func(): _save_settings(); join())
		button.custom_minimum_size.x = 90
	_way_link = MenuStyle.link(box, "", func(): _way = DIRECT if _online() else ONLINE; _refresh())
	_back_button = MenuStyle.button(box, "Back", MenuStyle.QUIET, func(): MainMenu.open.call_deferred(get_tree()))

	_ready_button = MenuStyle.button(box, "Ready", MenuStyle.GOLD, func(): pass)
	_ready_button.toggle_mode = true
	_ready_button.toggled.connect(func(on: bool): Net.set_ready(on); _refresh())
	_start_button = MenuStyle.button(box, "Start the game", MenuStyle.GOLD, func(): Net.start_game())
	_leave_button = MenuStyle.button(box, "Leave", MenuStyle.QUIET, leave)
	_status_label = MenuStyle.small_label(box)

	# Friends compare it when the host turns someone away for a different version
	MenuStyle.corner_hint(self, "Rules version %s" % RulesVersion.fingerprint())

# A line of the panel, as wide as the buttons, with a caption for the field if given
func _row(parent: Node, caption := "") -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 8)
	parent.add_child(row)
	if caption != "":
		var label := _cell(row, caption, 16, Color(MenuStyle.TEXT, 0.8))
		label.custom_minimum_size.x = 52
	return row
