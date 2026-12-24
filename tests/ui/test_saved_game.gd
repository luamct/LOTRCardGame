extends TestCase

const PATH := "user://test_saved_game.save"
const COPY := "user://test_saved_game_copy.save"

func before_each() -> void:
	_delete()

func _delete() -> void:
	for path in [PATH, COPY]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(path)

func _write_text(text: String) -> void:
	var file := FileAccess.open(PATH, FileAccess.WRITE)
	file.store_string(text)

func test_what_was_written_reads_back() -> void:
	var save := GameFixture.solo().engine.to_save()
	SavedGame.write(PATH, save)
	assert_eq(SavedGame.read(PATH), save)
	_delete()

func test_a_missing_file_is_no_save() -> void:
	assert_eq(SavedGame.read(PATH), {})

func test_garbage_is_no_save() -> void:
	for text in ["", "not a save", "[1, 2]", "{}", '{"setup": 3, "history": []}', '{"setup": {}, "history": []}']:
		_write_text(text)
		assert_eq(SavedGame.read(PATH), {}, text)
	_delete()

func test_a_save_without_history_is_no_save() -> void:
	var save := GameFixture.solo().engine.to_save()
	save.erase("history")
	SavedGame.write(PATH, save)
	assert_eq(SavedGame.read(PATH), {})
	_delete()

func test_a_save_with_a_missing_deck_is_no_save() -> void:
	var save := GameFixture.solo().engine.to_save().duplicate(true)
	save["setup"]["decklists"] = ["res://assets/resources/decks/no_such_deck.tres"]
	SavedGame.write(PATH, save)
	assert_eq(SavedGame.read(PATH), {})
	_delete()

func test_a_save_without_decks_is_no_save() -> void:
	var save := GameFixture.solo().engine.to_save().duplicate(true)
	save["setup"]["decklists"] = []
	SavedGame.write(PATH, save)
	assert_eq(SavedGame.read(PATH), {})
	_delete()

func test_player_count() -> void:
	var save := GameFixture.solo().engine.to_save().duplicate(true)
	assert_eq(SavedGame.player_count(save), 1)
	save["setup"]["decklists"].append(save["setup"]["decklists"][0])
	assert_eq(SavedGame.player_count(save), 2)

func test_a_new_game_keeps_the_last_one() -> void:
	SavedGame.keep_last(PATH, COPY)
	assert_false(FileAccess.file_exists(COPY), "nothing to keep")
	var save := GameFixture.solo().engine.to_save()
	SavedGame.write(PATH, save)
	SavedGame.keep_last(PATH, COPY)
	assert_eq(SavedGame.read(COPY), save)
	_delete()
