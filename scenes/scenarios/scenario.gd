class_name Scenario
extends Node3D

# Presentation root. Owns the GameEngine and the scene's nodes, and wires three
# helpers together:
#   TableView       replays the engine's events on the table, rebuilds and audits it
#   LocalController turns the local player's decisions into UI and input into answers
#   UndoHistory     undo and redo, by replaying fewer answers and reloading the scene

const SAVE_PATH := "user://last_game.save"
const LOCAL_PLAYER := 0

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

	var resume := UndoHistory.take_resume()
	if not resume.is_empty():
		_restore(resume)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("seed="):
			seed = int(arg.trim_prefix("seed="))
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
	var decklists: Array[DeckList] = [player.decklist]
	engine.start(GameSetup.new(seed, scenario_data, decklists))
	for card_name in engine.excluded_cards:
		ui.add_log("[color=#888]Left out (not implemented): %s[/color]" % card_name)

# The scene was reloaded by undo or redo: rebuild the game, then the table from its state
func _restore(save: Dictionary):
	engine = GameEngine.from_save(save)
	seed = engine.setup.seed
	for line in UndoHistory.restored_log(engine):
		ui.add_log(line)
	view.rebuild()
	engine.event_emitted.connect(view.enqueue)
	controller.show_decision(engine.pending)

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

const COINS_LAYER := 4

func _coin_at(screen_position: Vector2) -> ResourceToken:
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return null
	var from := camera.project_ray_origin(screen_position)
	var query := PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(screen_position) * 100.0, COINS_LAYER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit.get("collider") as ResourceToken

func on_pile_clicked(card: Card):
	view.show_pile_of(card)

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

func on_card_clicked(card: Card):
	controller.card_clicked(card)

func takes_click(card: Card) -> bool:
	return controller.takes_click(card)

# Whether the card was played
func on_card_dropped_to_play(card: Card) -> bool:
	return controller.card_dropped_to_play(card)

func undo():
	undo_history.undo(self)

func undo_phase():
	undo_history.undo_phase(self)

func redo():
	undo_history.redo(self)

func can_redo() -> bool:
	return undo_history.can_redo(engine)

func answer(value: Variant, auto: bool = false) -> bool:
	return controller.answer(value, auto)

func is_settled() -> bool:
	return view.is_settled()

func audit_table() -> Array[String]:
	return view.audit()
