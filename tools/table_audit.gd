extends SceneTree

# Plays on the real table, headless, checking that it shows the state: after every
# batch of events, and after undo, phase undo and redo thrown in at random. The
# BotPlayer answers through the scenario's own `_answer`, like the mouse does.
# Usage: Godot --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- [decisions] [randomness] [seed=<n>]
# The game's seed is printed; pass it back as seed=<n> to replay a failure.
# Exits with 1 if the table ever disagreed with the state or the engine logged an error.
#
# Game classes are loaded only after the first frame: scripts given to -s compile
# before autoloads such as CardDatabase exist.

class ErrorCounter extends Logger:
	var errors: Array[String] = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			errors.append("%s:%d %s %s" % [file, line, code, rationale])

	func _log_message(_message: String, _error: bool) -> void:
		pass

func _initialize() -> void:
	var args: Array[String] = []
	args.assign(OS.get_cmdline_user_args())
	var max_decisions := int(args[0]) if args.size() > 0 else 300
	var randomness := float(args[1]) if args.size() > 1 else 0.3

	await process_frame
	var logger := ErrorCounter.new()
	OS.add_logger(logger)
	var bot_script: GDScript = load("res://core/decisions/bot_player.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	change_scene_to_file("res://scenes/scenarios/scenario.tscn")

	var decisions := 0
	var audits := 0
	var counts := {"undo": 0, "phase": 0, "redo": 0, "games": 1}
	var problems: Array[String] = []
	var bot = null
	var bot_engine = null
	var idle_frames := 0
	while decisions < max_decisions and problems.is_empty() and logger.errors.is_empty():
		await process_frame
		var scenario = current_scene
		if scenario == null or not scenario.has_method("audit_table") or not scenario.is_settled():
			idle_frames = 0
			continue
		# Settled for a few frames, so tweens that start next frame have started
		idle_frames += 1
		if idle_frames < 3:
			continue
		idle_frames = 0
		audits += 1
		for problem in scenario.audit_table():
			problems.append("after %d decisions: %s" % [decisions, problem])
		if not problems.is_empty():
			break
		var engine = scenario.engine
		if engine.state.game_over:
			counts["games"] += 1
			reload_current_scene()
			continue
		var decision = engine.pending
		if decision == null or decision.player != 0:
			continue
		if scenario._can_redo() and rng.randf() < 0.5:
			counts["redo"] += 1
			scenario.redo()
			continue
		var roll := rng.randf()
		if decisions > 5 and roll < 0.08:
			counts["undo"] += 1
			scenario.undo()
			continue
		if decisions > 5 and roll < 0.11:
			counts["phase"] += 1
			scenario.undo_phase()
			continue
		if bot_engine != engine:
			bot = bot_script.new(engine, 0, randomness, rng.randi())
			bot_engine = engine
		scenario.ui.hide_options()
		scenario.ui.hide_picker()
		scenario._answer(bot.answer(decision))
		decisions += 1

	print("Table audit: %d decisions, %d audits, %d games, %d undos, %d phase undos, %d redos" % [
		decisions, audits, counts["games"], counts["undo"], counts["phase"], counts["redo"]])
	for problem in problems:
		print("  TABLE: " + problem)
	for error in logger.errors:
		print("  ERROR: " + error)
	quit(1 if not problems.is_empty() or not logger.errors.is_empty() else 0)
