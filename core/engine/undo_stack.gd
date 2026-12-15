class_name UndoStack
extends RefCounted

# What redo brings back: the history as it was before each undo. Redo restores it
# while play still follows the undone game, that is, nothing was chosen since the
# undo (answers a table gave by itself don't count). Used by the solo table
# (UndoHistory) and by the host of a network game (NetHost)

var _entries: Array[Dictionary] = []

# `before` is the history that was undone, `after` the one played from now
func push(before: Array, after: Array) -> void:
	_entries.append({"before": before.duplicate(true), "after": after.duplicate(true)})

func can_redo(history: Array) -> bool:
	return not _entries.is_empty() and _follows(history, _entries[-1]["after"])

# The history to rebuild for a redo, or an empty array
func pop(history: Array) -> Array:
	if not can_redo(history):
		return []
	return _entries.pop_back()["before"]

func clear() -> void:
	_entries.clear()

# Forgets every redo once play left the undone game
func forget_if_diverged(history: Array) -> void:
	if not _entries.is_empty() and not _follows(history, _entries[-1]["after"]):
		_entries.clear()

static func _follows(history: Array, after: Array) -> bool:
	if history.size() < after.size():
		return false
	for i in after.size():
		if var_to_str(history[i]) != var_to_str(after[i]):
			return false
	for i in range(after.size(), history.size()):
		if not history[i].get("auto", false):
			return false
	return true
