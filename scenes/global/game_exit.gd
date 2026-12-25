class_name GameExit
extends Node

# The ways out of the game, the autoload `Exit`. Shift+ESC closes it at once from
# anywhere: the menu, the lobby, the table, with a text field focused or a panel open.
# Closing the window (its button, or Cmd+Q on macOS) leaves the same way.
#
# The current scene gets `_input` before the autoloads do, so whoever handles ESC asks
# is_back() and lets Shift+ESC through.

# Shift+ESC, and no other modifier: Ctrl+Shift+ESC is the Task Manager on Windows
static func is_quit(event: InputEvent) -> bool:
	var key := event as InputEventKey
	return _is_escape(key) and key.shift_pressed and not (key.ctrl_pressed or key.alt_pressed or key.meta_pressed)

# ESC alone: one step back (close the pile, go to the menu, quit from the menu)
static func is_back(event: InputEvent) -> bool:
	var key := event as InputEventKey
	return _is_escape(key) and not key.shift_pressed

# A held key repeats: only the press counts
static func _is_escape(key: InputEventKey) -> bool:
	return key != null and key.pressed and not key.echo and key.keycode == KEY_ESCAPE

func _input(event: InputEvent) -> void:
	if is_quit(event):
		get_viewport().set_input_as_handled()
		leave(get_tree().current_scene)
		get_tree().quit()

# Godot quits by itself after this notification
func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		leave(get_tree().current_scene)

# Saves the table, if that is what is open, and leaves the network game
func leave(scene: Node) -> void:
	if scene != null and scene.has_method(&"save_game"):
		scene.save_game()
	Net.leave()
