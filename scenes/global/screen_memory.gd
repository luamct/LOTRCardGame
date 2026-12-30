class_name ScreenMemory
extends Node

# Opens the game on the monitor it was last moved to. Godot always creates the window on
# the system's primary monitor, and fullscreen stays on the monitor the window is on.
#
# Only a move by the player counts: a monitor plugged in or out makes the system move the
# window by itself, so the memory is left alone and works again when the monitor is back.
# If it is not connected, the game opens where the system puts it.

const SETTINGS_PATH := "user://settings.cfg"
const POLL_SECONDS := 0.5
# Polls on the same monitor before it counts as where the window is
const SETTLE_POLLS := 2
# After a monitor comes or goes, the system may take a few seconds to rearrange the windows
const REARRANGE_POLLS := 10

var path := SETTINGS_PATH

var _screens: Array[Rect2i] = []
var _settled := -1
var _candidate := -1
var _polls_left := 0

# The monitors now, in Godot's order. That order can change between launches, and there is
# no name or serial to ask for, so a monitor is known by its size and place on the desktop.
static func connected() -> Array[Rect2i]:
	var screens: Array[Rect2i] = []
	for i in DisplayServer.get_screen_count():
		screens.append(Rect2i(DisplayServer.screen_get_position(i), DisplayServer.screen_get_size(i)))
	return screens

# The index of the remembered monitor, or -1. The place tells apart two of the same size,
# but it changes when the desktop is rearranged, so the size alone is enough.
static func find(screens: Array[Rect2i], saved: Rect2i) -> int:
	var exact := screens.find(saved)
	if exact != -1:
		return exact
	return screens.find_custom(func(screen: Rect2i): return screen.size == saved.size)

func remembered() -> Rect2i:
	var settings := ConfigFile.new()
	settings.load(path)
	var value: Variant = settings.get_value("window", "screen", Rect2i())
	return value if value is Rect2i else Rect2i()

# Before going fullscreen
func restore() -> void:
	var index := find(connected(), remembered())
	if index != -1 and index != DisplayServer.window_get_current_screen():
		DisplayServer.window_set_current_screen(index)

func _ready() -> void:
	name = "ScreenMemory"
	var timer := Timer.new()
	timer.wait_time = POLL_SECONDS
	timer.ignore_time_scale = true
	timer.process_mode = Node.PROCESS_MODE_ALWAYS
	timer.autostart = true
	timer.timeout.connect(func(): watch(connected(), DisplayServer.window_get_current_screen()))
	add_child(timer)

func watch(screens: Array[Rect2i], current: int) -> void:
	if current < 0 or current >= screens.size():
		return
	if screens != _screens:
		_polls_left = SETTLE_POLLS if _screens.is_empty() else REARRANGE_POLLS
		_screens = screens
		_settled = -1
		_candidate = current
	elif current != _candidate:
		_candidate = current
		_polls_left = maxi(_polls_left, SETTLE_POLLS)
	_polls_left -= 1
	if _polls_left > 0 or current == _settled:
		return
	var moved := _settled != -1
	_settled = current
	if moved:
		_remember(screens[current])

func _remember(screen: Rect2i) -> void:
	var settings := ConfigFile.new()
	settings.load(path)
	settings.set_value("window", "screen", screen)
	settings.save(path)
