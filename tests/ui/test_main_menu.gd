extends TestCase

const PATH := "user://test_main_menu.save"

func before_each() -> void:
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)

func _open_menu() -> MainMenu:
	var spent_before := LaunchArgs.spent
	LaunchArgs.spent = true
	var menu: MainMenu = load(MainMenu.SCENE).instantiate()
	menu.last_save_path = PATH
	(Engine.get_main_loop() as SceneTree).root.add_child(menu)
	LaunchArgs.spent = spent_before
	return menu

func _close(menu: MainMenu) -> void:
	menu.free()
	if FileAccess.file_exists(PATH):
		DirAccess.remove_absolute(PATH)

func test_without_a_save_there_is_nothing_to_continue() -> void:
	var menu := _open_menu()
	assert_true(menu.continue_button.disabled)
	assert_eq(menu._details_label.text, "No saved game yet")
	assert_false(menu.solo_button.disabled)
	assert_true(menu.tutorial_button.has_focus(), "a new player starts with the tutorial")
	_close(menu)

func test_a_game_in_progress_can_be_continued() -> void:
	var game := GameFixture.solo()
	game.advance_to_phase(GameState.Phase.QUEST)
	SavedGame.write(PATH, game.engine.to_save())
	var menu := _open_menu()
	assert_false(menu.continue_button.disabled)
	assert_eq(menu._details_label.text, "Round 1, Quest")
	assert_true(menu.continue_button.has_focus())
	_close(menu)

func test_a_game_still_in_setup_shows_no_round() -> void:
	var game := GameFixture.solo()
	SavedGame.write(PATH, game.engine.save_until(0))
	var menu := _open_menu()
	assert_false(menu.continue_button.disabled)
	assert_eq(menu._details_label.text, "Setup")
	_close(menu)

func test_a_game_of_two_cannot_be_continued_or_loaded() -> void:
	SavedGame.write(PATH, GameFixture.multi(2).engine.to_save())
	var menu := _open_menu()
	assert_true(menu.continue_button.disabled)
	menu.load_save(PATH)
	assert_true(menu.status_label.text.contains("2 players"), menu.status_label.text)
	_close(menu)

func test_loading_something_else_says_so() -> void:
	var menu := _open_menu()
	menu.load_save("user://no_such_file.save")
	assert_eq(menu.status_label.text, "no_such_file.save is not a saved game")
	_close(menu)

# An answer the rules no longer allow, as in a save of an older version
func test_a_save_that_no_longer_fits_the_rules_is_not_offered() -> void:
	var game := GameFixture.solo()
	game.advance_to_phase(GameState.Phase.QUEST)
	var save := game.engine.to_save()
	save["history"][-1]["answer"] = "Use a card that changed"
	assert_null(GameEngine.from_old_save(save))
	SavedGame.write(PATH, save)
	var menu := _open_menu()
	assert_true(menu.continue_button.disabled)
	assert_eq(menu._details_label.text, "The last game was saved by an older version of the rules")
	menu.load_save(PATH)
	assert_true(menu.status_label.text.contains("older version"), menu.status_label.text)
	assert_eq(SavedGame.read(PATH), save, "the file stays as it was")
	_close(menu)

func test_the_menu_shows_the_update_and_holds_the_lobby_for_it() -> void:
	var menu := _open_menu()
	assert_false(menu.update_label.visible)
	assert_false(menu.update_button.visible)
	assert_false(menu.lobby_button.disabled)
	Updates.new_version = 12
	# status: label, button, lobby closed
	var expected := {
		Updater.Status.CHECKING: ["Checking", false, true],
		Updater.Status.DOWNLOADING: ["Downloading version 12", false, true],
		Updater.Status.READY: ["Version 12 is ready", true, true],
		Updater.Status.REINSTALL: ["installed again", true, false],
		Updater.Status.FAILED: ["Could not update", false, false],
		Updater.Status.CURRENT: ["", false, false],
	}
	for status in expected:
		Updates.status = status
		Updates.changed.emit()
		assert_true(expected[status][0] == "" or menu.update_label.text.contains(expected[status][0]), menu.update_label.text)
		assert_eq(menu.update_label.visible, expected[status][0] != "")
		assert_eq(menu.update_button.visible, expected[status][1], menu.update_label.text)
		assert_eq(menu.lobby_button.disabled, expected[status][2], menu.update_label.text)
		assert_eq(menu.lobby_button.visible, status != Updater.Status.READY)
		assert_false(menu.solo_button.disabled)
	Updates.status = Updater.Status.OFF
	Updates.new_version = 0
	_close(menu)

func test_a_solo_game_asks_for_the_deck_first() -> void:
	var menu := _open_menu()
	menu.solo_button.pressed.emit()
	var picker := menu.get_child(-1) as DeckPicker
	assert_not_null(picker)
	assert_eq(picker.choose_button.text, "Play this deck")
	picker.close()
	assert_true(menu.solo_button.is_visible_in_tree())
	_close(menu)
