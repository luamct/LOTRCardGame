extends TestCase

# Shift+ESC closes the game; ESC alone goes one step back

class FakeTable extends Node:
	var saves := 0
	func save_game() -> void:
		saves += 1

func _key(keycode: Key, shift := false, pressed := true, echo := false) -> InputEventKey:
	var key := InputEventKey.new()
	key.keycode = keycode
	key.shift_pressed = shift
	key.pressed = pressed
	key.echo = echo
	return key

func test_shift_escape_quits_and_is_not_a_step_back() -> void:
	assert_true(GameExit.is_quit(_key(KEY_ESCAPE, true)))
	assert_false(GameExit.is_back(_key(KEY_ESCAPE, true)))

func test_escape_alone_goes_back_and_does_not_quit() -> void:
	assert_true(GameExit.is_back(_key(KEY_ESCAPE)))
	assert_false(GameExit.is_quit(_key(KEY_ESCAPE)))

func test_releases_and_repeats_do_nothing() -> void:
	for shift in [false, true]:
		for key in [_key(KEY_ESCAPE, shift, false), _key(KEY_ESCAPE, shift, true, true)]:
			assert_false(GameExit.is_quit(key))
			assert_false(GameExit.is_back(key))

func test_other_keys_and_the_mouse_do_nothing() -> void:
	for event in [_key(KEY_SPACE, true), _key(KEY_Q), InputEventMouseButton.new()]:
		assert_false(GameExit.is_quit(event))
		assert_false(GameExit.is_back(event))

func test_other_modifiers_do_not_quit() -> void:
	for modifier in ["ctrl_pressed", "alt_pressed", "meta_pressed"]:
		var key := _key(KEY_ESCAPE, true)
		key.set(modifier, true)
		assert_false(GameExit.is_quit(key), modifier)

func test_leaving_saves_the_table() -> void:
	var table := FakeTable.new()
	Exit.leave(table)
	assert_eq(table.saves, 1)
	table.free()

func test_leaving_from_a_scene_without_a_game_is_fine() -> void:
	var menu := Node.new()
	Exit.leave(menu)
	Exit.leave(null)
	menu.free()
