extends SceneTree

# Plays solo games with BotPlayer, headless, and reports results and problems.
# Usage: godot --headless --path . -s tools/bot_games.gd -- [games] [first_seed] [randomness] [log] [deck=<name>]
# deck=<name> plays with assets/resources/decks/<name>.tres instead of the default deck.
# players=<n> seats n bots; with "interleave" they answer open decisions in random order,
# as people choosing at the same time, and each game is replayed from its save to check
# the replay ends in the same state.
# Exits with 1 if any game crashed, got stuck or had an answer refused.
# With "log" as the fourth argument, prints the game log of every game.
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
	var deck := "res://assets/resources/decks/decklist_1.tres"
	var players := 1
	var interleave := false
	for arg: String in args.duplicate():
		if arg.begins_with("deck="):
			deck = "res://assets/resources/decks/%s.tres" % arg.trim_prefix("deck=")
			args.erase(arg)
		elif arg.begins_with("players="):
			players = int(arg.trim_prefix("players="))
			args.erase(arg)
		elif arg == "interleave":
			interleave = true
			args.erase(arg)
	var games := int(args[0]) if args.size() > 0 else 100
	var first_seed := int(args[1]) if args.size() > 1 else 1
	var randomness := float(args[2]) if args.size() > 2 else 0.1
	var print_log := args.size() > 3 and args[3] == "log"

	await process_frame
	var logger := ErrorCounter.new()
	OS.add_logger(logger)
	var match_script: GDScript = load("res://core/decisions/bot_match.gd")
	if match_script == null or not match_script.can_instantiate():
		print("Could not load BotMatch")
		quit(1)
		return

	var results := {"victory": 0, "defeat": 0}
	var reasons := {}
	var problems: Array[String] = []
	var total_rounds := 0
	var started := Time.get_ticks_msec()

	for i in games:
		var seed := first_seed + i
		var errors_before := logger.errors.size()
		var game = match_script.new(seed, randomness, players, deck)
		if interleave:
			game.interleave = RandomNumberGenerator.new()
			game.interleave.seed = seed
		if print_log:
			print("==== Seed %d" % seed)
			var describe: Callable = load("res://core/log/game_log.gd").describe
			game.engine.event_emitted.connect(func(event: Dictionary):
				var line: String = describe.call(game.engine.state, event)
				if line != "":
					print(line))
		game.play(func(): return logger.errors.size())
		if game.problem != "":
			var detail: String = game.problem
			if logger.errors.size() > errors_before:
				detail += ": " + logger.errors[errors_before]
			problems.append("seed %d: %s" % [seed, detail])
			continue
		if interleave:
			var engine_script: GDScript = load("res://core/engine/game_engine.gd")
			var copy = engine_script.from_save(str_to_var(var_to_str(game.engine.to_save())))
			if copy.state.snapshot_hash() != game.engine.state.snapshot_hash():
				problems.append("seed %d: the replay ends in another state" % seed)
				continue
		var result := "victory" if game.won else "defeat"
		results[result] += 1
		reasons[game.engine.state.end_reason] = reasons.get(game.engine.state.end_reason, 0) + 1
		total_rounds += game.engine.state.round_number

	var finished: int = results["victory"] + results["defeat"]
	print("Games: %d  victories: %d  defeats: %d  problems: %d" % [games, results["victory"], results["defeat"], problems.size()])
	if finished > 0:
		print("Average rounds: %.1f   time per game: %d ms" % [float(total_rounds) / finished, (Time.get_ticks_msec() - started) / games])
	for reason in reasons:
		print("  %4d  %s" % [reasons[reason], reason])
	for problem in problems:
		print("PROBLEM ", problem)
	quit(1 if not problems.is_empty() else 0)
