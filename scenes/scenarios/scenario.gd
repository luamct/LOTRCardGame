class_name Scenario
extends Node3D

# Presentation root. Owns the GameEngine and the scene's nodes, and wires three
# helpers together:
#   TableView       replays the engine's events on the table, rebuilds and audits it
#   LocalController turns the local player's decisions into UI and input into answers
#   UndoHistory     undo and redo, by replaying fewer answers and reloading the scene
#
# In a network game (the autoload `Net` is in a game) the engine is the network's:
# the host's own, or a client's copy of it. Answers and undo go through `Net`, and
# when the network replaces the engine (undo, reconnect, new game) the scene reloads
# and the table is rebuilt from it, as after a solo undo.

const SAVE_PATH := "user://last_game.save"
# The panel under the phases with every player's threat, hand and deck, off for now:
# without it the local threat counter shows instead
const SHOW_PLAYERS_PANEL := false

# The player this table belongs to: 0 alone, the seat in a network game
static var local_player := 0

@export var scenario_data: ScenarioData
# 0 picks a random seed; set one to replay a specific game. `-- seed=<n>` on the
# command line does the same without touching the scene
@export var seed: int = 0

@onready var player: Player = $Player
@onready var encounter_deck: Deck = $EncounterDeck
@onready var quests_area: Marker3D = $QuestsArea
@onready var ui: ScenarioUI = $UI
@onready var staging_area: PlayArea = $StagingArea
@onready var engaged_area: PlayArea = $EngagedArea
@onready var active_location_area: PlayArea = $ActiveLocationArea
@onready var interaction_button: Button = $UI.action_button

var engine := GameEngine.new()
var view: TableView
var controller: LocalController
var undo_history := UndoHistory.new()
# Set in a network game
var net: NetSession

var cards: Dictionary:
	get: return view.cards

func _ready():
	view = TableView.new(self)
	add_child(view)
	view.setup()
	controller = LocalController.new(self)
	ui.action_pressed.connect(controller.press_main_button)
	ui.primary_shortcut.connect(controller.press_main_button.bind(true))
	ui.undo_requested.connect(undo)
	ui.redo_requested.connect(redo)
	ui.new_game_requested.connect(new_game)
	ui.full_control_toggled.connect(controller.toggle_full_control)
	ui.pass_phase_requested.connect(controller.pass_phase)
	ui.seat_tab_pressed.connect(func(direction: int): view.table_camera.step(direction))
	ui.show_full_control(LocalController.full_control)

	if Net.in_game:
		_join_network()
		return
	local_player = 0
	var resume := UndoHistory.take_resume()
	if not resume.is_empty():
		_restore(resume)
		return
	# `-- players=<n>` seats more players at this table; only player 1 is answered here
	# (tools/table_audit.gd answers the others)
	var player_count := 1
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("seed="):
			seed = int(arg.trim_prefix("seed="))
		elif arg.begins_with("players="):
			player_count = clampi(int(arg.trim_prefix("players=")), 1, NetHost.MAX_SEATS)
		elif arg.begins_with("deck="):
			# `-- deck=<name>` plays another deck of assets/resources/decks/
			player.decklist = load("res://assets/resources/decks/%s.tres" % arg.trim_prefix("deck="))
		# `-- load` reopens the last game where it stopped, from the replay saved on disk;
		# `-- load=<path>` opens another saved replay
		elif arg == "load" or arg.begins_with("load="):
			var saved := _load_game(arg.trim_prefix("load=") if arg.begins_with("load=") else SAVE_PATH)
			if not saved.is_empty():
				_restore(saved)
				return
	if seed == 0:
		seed = randi()
	print("Seed: %d" % seed)

	engine.event_emitted.connect(view.enqueue)
	engine.answered.connect(view.on_answered)
	# The other seats get decks that share no hero with this one
	var decklists := GameSetup.seat_decks(player.decklist.resource_path, player_count)
	engine.start(GameSetup.new(seed, scenario_data, decklists))
	_add_players_panel()
	for problem in player.decklist.problems():
		ui.add_log("[color=#fc6]Not a legal deck: %s[/color]" % problem)
	for card_name in engine.excluded_cards:
		ui.add_log("[color=#888]Left out (not implemented): %s[/color]" % card_name)

# The scene was reloaded by undo or redo: rebuild the game, then the table from its state
func _restore(save: Dictionary):
	engine = GameEngine.from_save(save)
	seed = engine.setup.seed
	for line in UndoHistory.restored_log(engine):
		ui.add_log(line)
	_add_players_panel()
	view.rebuild()
	engine.event_emitted.connect(view.enqueue)
	engine.answered.connect(view.on_answered)
	controller.show_current()

# The game is the network's: show it, and follow what the network says
func _join_network():
	net = Net
	local_player = net.seat
	engine = net.engine
	seed = engine.setup.seed
	print("Network game: seat %d, seed %d, %d answers so far" % [local_player, seed, engine.history.size()])
	for line in UndoHistory.restored_network_log(engine):
		ui.add_log(line)
	_add_players_panel()
	view.rebuild()
	engine.event_emitted.connect(view.enqueue)
	engine.answered.connect(view.on_answered)
	controller.show_current()
	net.game_ready.connect(func(label: String): UndoHistory.reload_for_network(self, label))
	net.note.connect(func(text: String): ui.add_log("[color=#8cf]%s[/color]" % text))
	net.refused.connect(func(reason: String):
		ui.add_log("[color=#e66]%s[/color]" % reason)
		view.show_current_decision())
	net.seats_changed.connect(view.refresh_players)
	net.connection_changed.connect(func(_on: bool): view.refresh_players())

func _add_players_panel():
	view.build_seats()
	GameLog.player_names = player_names() if net != null else []
	if SHOW_PLAYERS_PANEL and engine.state.players.size() > 1:
		view.players_panel = PlayersPanel.new()
		ui.add_child(view.players_panel)
		view.players_panel.player_clicked.connect(view.table_camera.go_to)
		player.threat_dial.visible = false

func player_names() -> Array:
	if net != null:
		return net.seats.map(func(seat: Dictionary): return seat["name"])
	return range(engine.state.players.size()).map(func(i: int): return "Player %d" % (i + 1))

# Whether each player's machine is connected (always, at a single table)
func connected_players() -> Array:
	if net != null:
		return net.seats.map(func(seat: Dictionary): return seat["connected"])
	return []

# ESC quits, saving the replay; while a pile is shown it only closes the pile (the UI does).
# A click on a resource coin picks it for the next payment
func _input(event):
	var click := event as InputEventMouseButton
	if click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and not ScenarioUI.viewing_pile:
		var coin := _coin_at(click.position)
		if coin != null and controller.coin_clicked(coin):
			get_viewport().set_input_as_handled()
			return
	var key := event as InputEventKey
	if key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE and not ScenarioUI.viewing_pile:
		_save_game()
		get_tree().quit()

# A click on the encounter deck shows what is left in it. Unhandled, so a click on a
# panel or button drawn over the deck stays theirs
func _unhandled_input(event):
	var click := event as InputEventMouseButton
	if click == null or not click.pressed or click.button_index != MOUSE_BUTTON_LEFT:
		return
	if ScenarioUI.viewing_pile or ui.picker_panel.visible:
		return
	var camera := get_viewport().get_camera_3d()
	if camera != null and encounter_deck.is_hit(camera.project_ray_origin(click.position), camera.project_ray_normal(click.position)):
		view.show_encounter_deck()
		get_viewport().set_input_as_handled()

const COINS_LAYER := 4

func _coin_at(screen_position: Vector2) -> ResourceToken:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return null
	var from := camera.project_ray_origin(screen_position)
	var query := PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(screen_position) * 100.0, COINS_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider") as ResourceToken

# The click that opens a pile is spent here: else the GUI gets it next, and the dimmed
# backdrop the pile has just put up takes it for a click that closes the pile
func on_pile_clicked(card: Card):
	view.show_pile_of(card)
	get_viewport().set_input_as_handled()

func _load_game(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_warning("No saved game at %s" % path)
		return {}
	var saved = str_to_var(file.get_as_text())
	return saved if saved is Dictionary else {}

# Written after every answer too, so a game still open can be replayed elsewhere. Not
# headless: the tests and the table audit play this scene and would overwrite the save
func save_game():
	if DisplayServer.get_name() != "headless":
		_save_game()

func _save_game():
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(var_to_str(engine.to_save()))

# ---------------------------------------------------------------- Entry points
# Called by cards, the UI and tools (tools/table_audit.gd, probes)

# A click the open decision doesn't use, on the quest card, shows the quest's stages
func on_card_clicked(card: Card):
	if controller.card_clicked(card):
		return
	if engine.state.card(card.card_id).zone == GameState.Zone.QUEST:
		view.show_quest_deck(card)
		get_viewport().set_input_as_handled()

func takes_click(card: Card) -> bool:
	return controller.takes_click(card)

# Whether the card was played
func on_card_dropped_to_play(card: Card) -> bool:
	return controller.card_dropped_to_play(card)

func undo():
	if net != null:
		net.request_undo("undo")
	else:
		undo_history.undo(self)

func undo_phase():
	if net != null:
		net.request_undo("phase")
	else:
		undo_history.undo_phase(self)

func redo():
	if net != null:
		net.request_undo("redo")
	else:
		undo_history.redo(self)

func can_redo() -> bool:
	if net != null:
		return net.can_redo()
	return undo_history.can_redo(engine)

func new_game():
	if net != null:
		net.request_new_game()
	else:
		get_tree().reload_current_scene()

# Sends an answer to the engine, or to the host in a network game. "" when accepted
# (or sent), else why not
func submit(player_index: int, value: Variant, auto: bool = false) -> String:
	if net != null:
		return net.submit(player_index, value, auto)
	var error := engine.submit(player_index, value, auto)
	if error == "":
		undo_history.forget_future_if_diverged(engine)
	return error

func answer(value: Variant, auto: bool = false, player_index: int = local_player) -> bool:
	return controller.answer(value, auto, player_index)

func is_settled() -> bool:
	return view.is_settled()

func audit_table() -> Array[String]:
	return view.audit()
