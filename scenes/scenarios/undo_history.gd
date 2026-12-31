class_name UndoHistory
extends RefCounted

# Undo and redo. Going back is playing the game again with fewer answers
# (GameEngine.undo_save / phase_start_point / save_until), then reloading the
# scene, so nothing from the old table survives: no tween, timer or stale node. The
# reloaded scene finds here, in static variables, the game to rebuild, the log so far
# and the answers redo can bring back (the history as it was before undoing, kept
# while play still follows it).

static var _resume: Dictionary = {}
static var _resume_log: Array[String] = []
static var _resume_label := ""
static var _redo := UndoStack.new()

# The save to rebuild after a reload, or an empty one for a new game. Taking it
# clears it, so the next reload ("New game") starts fresh
static func take_resume() -> Dictionary:
	var save := _resume
	_resume = {}
	if save.is_empty():
		_redo.clear()
	return save

# Has the next table open `save`, a game from the disk, instead of starting a new one
static func resume_from(save: Dictionary, label: String):
	_redo.clear()
	_resume = save
	_resume_log.clear()
	_resume_label = label

# The log lines to show again, and the line saying where the game went back to
static func restored_log(engine: GameEngine) -> Array[String]:
	var lines := _resume_log.duplicate()
	var open := engine.pending_for(Scenario.local_player)
	if open == null:
		open = engine.pending
	var back_to := open.prompt if open != null else "the end of the game"
	lines.append("[color=#8cf]%s: back to \"%s\" (round %d, %s)[/color]" % [_resume_label, back_to,
		engine.state.round_number, GameState.Phase.keys()[engine.state.phase].capitalize()])
	return lines

# A network game replaced its engine (undo by anyone, reconnect, new game): reload
# the scene, keeping the log, and say what happened
static func reload_for_network(scenario: Scenario, label: String):
	_resume_log = scenario.ui.log_lines.duplicate()
	_resume_label = label
	scenario.get_tree().reload_current_scene.call_deferred()

static func restored_network_log(engine: GameEngine) -> Array[String]:
	var lines := _resume_log.duplicate()
	if _resume_label != "":
		var now_at := engine.pending.prompt if engine.pending != null else "the end of the game"
		lines.append("[color=#8cf]%s — now at \"%s\" (round %d, %s)[/color]" % [_resume_label, now_at,
			engine.state.round_number, GameState.Phase.keys()[engine.state.phase].capitalize()])
	_resume_log.clear()
	_resume_label = ""
	return lines

# The label for the first table of a network game, set before switching to the scene
static func set_network_label(label: String):
	_resume_log.clear()
	_resume_label = label

func undo(scenario: Scenario):
	var save := scenario.engine.undo_save(Scenario.local_player)
	if not save.is_empty():
		_rewind(scenario, GameEngine.from_save(save, true).to_save(), "Undo")

# Takes back the card whose choice is open (GameEngine.cancel_point)
func cancel(scenario: Scenario):
	var save := scenario.engine.cancel_save(Scenario.local_player)
	if not save.is_empty():
		_rewind(scenario, GameEngine.from_save(save, true).to_save(), "Canceled")

func undo_phase(scenario: Scenario):
	var count := scenario.engine.phase_start_point(Scenario.local_player)
	if count >= 0:
		_rewind(scenario, scenario.engine.save_until(count), "Back to the start of the phase")

func redo(scenario: Scenario):
	var history := _redo.pop(scenario.engine.history)
	if not history.is_empty():
		_reload(scenario, {"setup": scenario.engine.setup.to_dict(), "history": history}, "Redo")

func can_redo(engine: GameEngine) -> bool:
	return _redo.can_redo(engine.history)

func forget_future_if_diverged(engine: GameEngine):
	_redo.forget_if_diverged(engine.history)

func _rewind(scenario: Scenario, save: Dictionary, label: String):
	_redo.push(scenario.engine.history, save["history"])
	_reload(scenario, save, label)

func _reload(scenario: Scenario, save: Dictionary, label: String):
	_resume = save
	_resume_log = scenario.ui.log_lines.duplicate()
	_resume_label = label
	scenario.get_tree().reload_current_scene.call_deferred()
