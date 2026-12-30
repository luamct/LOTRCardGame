extends TestCase

const PATH := "user://test_screen_memory.cfg"
const LAPTOP := Rect2i(0, 0, 3024, 1964)
const BIG := Rect2i(3024, -900, 5120, 2880)

var both: Array[Rect2i] = [LAPTOP, BIG]
var alone: Array[Rect2i] = [LAPTOP]
var memory: ScreenMemory

func before_each() -> void:
	DirAccess.remove_absolute(PATH)
	memory = _memory()

func _memory() -> ScreenMemory:
	var node := ScreenMemory.new()
	node.path = PATH
	Engine.get_main_loop().root.add_child(node)
	node.get_child(0).stop()
	node.queue_free()
	return node

func _watch(screens: Array[Rect2i], current: int, polls: int = 20) -> void:
	for i in polls:
		memory.watch(screens, current)

func test_the_monitor_the_game_was_moved_to_is_remembered():
	_watch(both, 0)
	_watch(both, 1)
	assert_eq(_memory().remembered(), BIG)
	_watch(both, 0)
	assert_eq(_memory().remembered(), LAPTOP)

func test_opening_somewhere_is_not_a_move():
	_watch(both, 0)
	assert_eq(memory.remembered(), Rect2i())
	assert_eq(ScreenMemory.find(both, memory.remembered()), -1, "nothing remembered: the system decides")

func test_a_monitor_unplugged_and_plugged_back_changes_nothing():
	_watch(both, 0)
	_watch(both, 1)
	_watch(alone, 0)
	assert_eq(memory.remembered(), BIG, "the system moved the window, not the player")
	_watch(both, 0, 3)
	_watch(both, 1)
	assert_eq(memory.remembered(), BIG)

func test_passing_through_a_monitor_is_not_a_move():
	_watch(both, 0)
	memory.watch(both, 1)
	_watch(both, 0)
	assert_eq(memory.remembered(), Rect2i())

func test_the_monitor_is_found_in_another_order_or_place():
	assert_eq(ScreenMemory.find([BIG, LAPTOP] as Array[Rect2i], BIG), 0)
	assert_eq(ScreenMemory.find([LAPTOP, Rect2i(-5120, 0, 5120, 2880)] as Array[Rect2i], BIG), 1)
	var twin := Rect2i(8144, -900, 5120, 2880)
	assert_eq(ScreenMemory.find([BIG, twin] as Array[Rect2i], twin), 1)

func test_a_monitor_not_connected_is_not_found():
	assert_eq(ScreenMemory.find(alone, BIG), -1)

func test_the_other_settings_are_kept():
	var settings := ConfigFile.new()
	settings.set_value("sound", "muted", true)
	settings.save(PATH)
	_watch(both, 0)
	_watch(both, 1)
	settings.load(PATH)
	assert_eq(settings.get_value("sound", "muted"), true)
	assert_eq(settings.get_value("window", "screen"), BIG)
	DirAccess.remove_absolute(PATH)
