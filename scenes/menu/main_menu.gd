class_name MainMenu
extends Control

# The first screen: continue the last game, start a solo one, open the lobby, load a
# save, quit. Started with options for the table or the lobby (`-- seed=7`,
# `-- host=ABCD`), the game goes straight there (LaunchArgs).

const SCENE := "res://scenes/menu/main_menu.tscn"
const BUTTON_HEIGHT := 38

# Tests point it at a file of their own
var last_save_path := SavedGame.LAST

var continue_button: Button
var solo_button: Button
var lobby_button: Button
var tutorial_button: Button
var load_button: Button
var quit_button: Button
var status_label: Label
var update_label: Label
var update_button: Button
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
	Updates.changed.connect(_show_update)
	_show_update()
	# A new player starts with the tutorial; one with a game going has other things to do
	(continue_button if not continue_button.disabled else tutorial_button).grab_focus()

func _unhandled_key_input(event: InputEvent) -> void:
	if GameExit.is_back(event):
		get_tree().quit()

# ---------------------------------------------------------------- Actions

func _choose_deck() -> void:
	DeckPicker.open(self, "Play this deck", Scenario.solo_deck, _play_solo)

func _play_solo(deck_path: String) -> void:
	Scenario.solo_deck = deck_path
	SavedGame.keep_last(last_save_path)
	LaunchArgs.spent = true
	get_tree().change_scene_to_file(LaunchArgs.TABLE_SCENE)

func _play_tutorial() -> void:
	Coach.request()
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
	elif GameEngine.from_old_save(save) == null:
		status_label.text = "%s was saved by an older version of the rules and can't be opened" % path.get_file()
	else:
		_resume(save)

func _resume(save: Dictionary) -> void:
	Coach.start_over()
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
	var engine := GameEngine.from_old_save(_last_save)
	if engine == null:
		_details_label.text = "The last game was saved by an older version of the rules"
		return
	var state := engine.state
	if state.game_over:
		_details_label.text = "The last game ended in %s, round %d" % [
			"victory" if state.result == GameState.Result.VICTORY else "defeat", state.round_number]
		return
	continue_button.disabled = false
	var phase: String = GameState.Phase.keys()[state.phase].capitalize()
	_details_label.text = "Round %d, %s" % [state.round_number, phase] if state.round_number > 0 else phase

# How the update is going (Updater). The lobby waits for it: the host turns away whoever
# has other rules, and everyone else is being updated too. Solo doesn't have to wait
func _show_update() -> void:
	lobby_button.disabled = Updates.busy
	# Out of the way of "Restart to update": the panel has no room for one more button
	lobby_button.visible = Updates.status != Updater.Status.READY
	update_button.visible = Updates.status in [Updater.Status.READY, Updater.Status.REINSTALL]
	match Updates.status:
		Updater.Status.CHECKING:
			update_label.text = "Checking for updates…"
		Updater.Status.DOWNLOADING:
			update_label.text = "Downloading version %d… %d%%" % [Updates.new_version, floori(Updates.progress() * 100)]
		Updater.Status.READY:
			update_label.text = "Version %d is ready. Restart to play online" % Updates.new_version
			update_button.text = "Restart to update"
		Updater.Status.REINSTALL:
			update_label.text = "Version %d has to be installed again" % Updates.new_version
			update_button.text = "Open the download page"
		Updater.Status.FAILED:
			update_label.text = "Could not update the game"
		_:
			update_label.text = ""
	update_label.visible = update_label.text != ""

func _use_update() -> void:
	if Updates.status == Updater.Status.READY:
		Updates.restart()
	else:
		OS.shell_open(Updates.install_page())

# ---------------------------------------------------------------- Building

func _build() -> void:
	var column := MenuStyle.screen(self)
	MenuStyle.eye(column, 88)
	MenuStyle.title(column, "The Lord of the Rings", 52)
	MenuStyle.title(column, "The Card Game", 28)

	var box := MenuStyle.panel(column)
	update_label = MenuStyle.small_label(box)
	update_button = MenuStyle.button(box, "Restart to update", MenuStyle.GOLD, _use_update)
	continue_button = MenuStyle.button(box, "Continue", MenuStyle.GOLD, _continue_last)
	_details_label = MenuStyle.small_label(box)
	tutorial_button = MenuStyle.button(box, "Tutorial", MenuStyle.GOLD, _play_tutorial)
	solo_button = MenuStyle.button(box, "Solo game", MenuStyle.GOLD, _choose_deck)
	lobby_button = MenuStyle.button(box, "Online lobby", MenuStyle.GOLD, func(): get_tree().change_scene_to_file(LaunchArgs.LOBBY_SCENE))
	load_button = MenuStyle.button(box, "Load a save…", MenuStyle.GOLD, func(): _file_dialog.popup_centered_ratio(0.7))
	quit_button = MenuStyle.button(box, "Quit", MenuStyle.QUIET, func(): get_tree().quit())
	# Seven of them when there's an update: a little lower than elsewhere, to fit the screen
	for button in [update_button, continue_button, tutorial_button, solo_button, lobby_button, load_button, quit_button]:
		button.custom_minimum_size.y = BUTTON_HEIGHT
	status_label = MenuStyle.small_label(box)
	status_label.add_theme_color_override("font_color", MenuStyle.PROBLEM)
	var version := "Version %d. " % UpdateBoot.version if UpdateBoot.enabled() else ""
	MenuStyle.corner_hint(self, version + "Shift+ESC quits from anywhere")

	_file_dialog = FileDialog.new()
	_file_dialog.file_mode = FileDialog.FILE_MODE_OPEN_FILE
	_file_dialog.access = FileDialog.ACCESS_FILESYSTEM
	_file_dialog.use_native_dialog = true
	_file_dialog.current_dir = ProjectSettings.globalize_path("user://")
	_file_dialog.filters = PackedStringArray(["*.save ; Saved games"])
	_file_dialog.file_selected.connect(load_save)
	add_child(_file_dialog)
