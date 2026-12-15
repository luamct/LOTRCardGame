class_name UndoHistory
extends RefCounted

# Undo and redo. Going back is playing the game again with fewer answers
# (GameEngine.undo_point / phase_start_point / save_until), then reloading the
# scene, so nothing from the old table survives: no tween, timer or stale node. The
# reloaded scene finds here, in static variables, the game to rebuild, the log so far
# and the answers redo can bring back (the history as it was before undoing, kept
# while play still follows it).

static var _resume: Dictionary = {}
static var _resume_log: Array[String] = []
static var _resume_label := ""
static var _future: Array = []

# The save to rebuild after a reload, or an empty one for a new game. Taking it
# clears it, so the next reload ("New game") starts fresh
static func take_resume() -> Dictionary:
	var save := _resume
	_resume = {}
	if save.is_empty():
		_future.clear()
	return save

# The log lines to show again, and the line saying where the game went back to
static func restored_log(engine: GameEngine) -> Array[String]:
	var lines := _resume_log.duplicate()
	var back_to := engine.pending.prompt if engine.pending != null else "the end of the game"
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
	_rewind(scenario, scenario.engine.undo_point(Scenario.local_player), "Undo")

func undo_phase(scenario: Scenario):
	_rewind(scenario, scenario.engine.phase_start_point(Scenario.local_player), "Back to the start of the phase")

# Forward to the next decision of the local player that was undone
func redo(scenario: Scenario):
	var engine := scenario.engine
	if not can_redo(engine):
		return
	var target := _future.size()
	for i in range(engine.history.size() + 1, _future.size()):
		if GameEngine._is_choice_of(_future[i], Scenario.local_player):
			target = i
			break
	_reload(scenario, {"setup": engine.setup.to_dict(), "history": _future.slice(0, target).duplicate(true)}, "Redo")

func can_redo(engine: GameEngine) -> bool:
	return _future.size() > engine.history.size()

# Redo follows the undone answers only while play repeats them
func forget_future_if_diverged(engine: GameEngine):
	var last := engine.history.size() - 1
	if last < 0 or last >= _future.size() or var_to_str(_future[last]) != var_to_str(engine.history[last]):
		_future.clear()

func _rewind(scenario: Scenario, count: int, label: String):
	if count < 0:
		return
	if not can_redo(scenario.engine):
		_future = scenario.engine.history.duplicate(true)
	_reload(scenario, scenario.engine.save_until(count), label)

func _reload(scenario: Scenario, save: Dictionary, label: String):
	_resume = save
	_resume_log = scenario.ui.log_lines.duplicate()
	_resume_label = label
	scenario.get_tree().reload_current_scene.call_deferred()
