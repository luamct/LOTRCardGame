extends SceneTree

# One side of a network game played by a bot, headless and without the table: run
# it twice, as host and as client, in two processes (or on two machines).
#
#   godot --headless --path . -s tools/net_games.gd -- host [port=7777] [seed=<n>] [deck=<name>]
#   godot --headless --path . -s tools/net_games.gd -- join=<address>[:<port>] [name=Bia] [deck=<name>] [crash_at=<answers>]
#
# Online, through a relay (net/relay/relay_main.gd): `relay=<url>` on both sides, the
# host with `room=<code>` (or a code from the relay, printed) and the client with
# `join=<code>`.
#
# The host starts as soon as one client is ready. Each side prints the end of the
# game and the hash of its final state: the two lines must match. `crash_at` makes
# the client quit without a word after that many answers in the game; started
# again with the same name, it gets its seat and the game back.
# Exits with 1 on an engine error, a desync, or no end within the time limit.

const TIME_LIMIT_MS := 120000

class ErrorCounter extends Logger:
	var errors: Array[String] = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_WARNING:
			errors.append("%s:%d %s %s" % [file, line, code, rationale])

	func _log_message(_message: String, _error: bool) -> void:
		pass

func _initialize() -> void:
	var options := {"port": "7777", "seed": "0", "name": "Bia", "deck": "decklist_1", "crash_at": "-1", "relay": "", "room": ""}
	var role := ""
	for arg in OS.get_cmdline_user_args():
		if arg == "host":
			role = "host"
		elif arg.begins_with("join="):
			role = "join"
			var address := arg.trim_prefix("join=")
			options["address"] = address.get_slice(":", 0)
			if address.contains(":"):
				options["port"] = address.get_slice(":", 1)
		elif arg.contains("="):
			options[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	# The one joining plays a deck that shares no hero with the host's default, or the
	# host would not start
	if role == "join" and not Array(OS.get_cmdline_user_args()).any(func(arg: String): return arg.begins_with("deck=")):
		options["deck"] = "mirkwood_tatico"
	if role == "":
		print("Usage: -- host [port=<n>] [seed=<n>]  or  -- join=<address>[:<port>] [name=<name>]")
		quit(2)
		return

	await process_frame
	var logger := ErrorCounter.new()
	OS.add_logger(logger)
	var net = root.get_node("Net")
	var deck := "res://assets/resources/decks/%s.tres" % options["deck"]
	var port := int(options["port"])
	var error: int
	var relay: String = options["relay"]
	if relay != "":
		net.room_opened.connect(func(code: String): print("  room ", code))
		if role == "host":
			error = net.host_online("Ana", deck, relay, options["room"])
		else:
			error = net.join_online(options["name"], deck, options["address"], relay)
	elif role == "host":
		error = net.host_game("Ana", deck, port)
	else:
		error = net.join_game(options["name"], deck, options["address"], port)
	if error != OK:
		print("Could not %s: %s" % [role, error_string(error)])
		quit(1)
		return
	net.note.connect(func(text: String): print("  ", text))
	net.refused.connect(func(reason: String): print("  refused: ", reason))
	print("%s %s" % ["Hosting" if role == "host" else "Joining", ("through " + relay) if relay != "" else "on port %d" % port])

	var bot_script: GDScript = load("res://core/decisions/bot_player.gd")
	var bot = null
	var sent := []
	var crash_at := int(options["crash_at"])
	var started := Time.get_ticks_msec()
	var ready_sent := false
	while Time.get_ticks_msec() - started < TIME_LIMIT_MS and logger.errors.is_empty():
		await process_frame
		if role == "host" and not net.in_game and net.host.can_start() and net.seats.size() > 1:
			net.start_game(int(options["seed"]))
		if role == "join" and net.connected and not ready_sent:
			net.set_ready(true)
			ready_sent = true
		var engine = net.engine
		if engine == null:
			continue
		if role == "join" and crash_at >= 0 and engine.history.size() >= crash_at:
			print("Crashing on purpose after %d answers" % engine.history.size())
			OS.kill(OS.get_process_id())
		if engine.state.game_over:
			# The host waits for the client to see the end too, then both leave
			if role == "host" and _clients_connected(net):
				continue
			break
		var decision = engine.pending_for(net.seat)
		if decision == null or sent == [engine, decision.id, decision.version]:
			continue
		if bot == null or bot.engine != engine:
			bot = bot_script.new(engine, net.seat, 0.2, 77 + net.seat)
		if net.submit(net.seat, bot.answer(decision)) == "":
			sent = [engine, decision.id, decision.version]

	var engine = net.engine
	var desyncs: int = net.client.desyncs if net.client != null else 0
	for problem in logger.errors:
		print("  ERROR: " + problem)
	if engine == null or not engine.state.game_over:
		print("No end after %d s" % (TIME_LIMIT_MS / 1000))
		quit(1)
		return
	var result := "Victory" if engine.state.result == 1 else "Defeat"
	print("Game over: %s in round %d, %d answers, state hash %d, %d desyncs" % [result, engine.state.round_number,
		engine.history.size(), engine.state.snapshot_hash(), desyncs])
	net.leave()
	quit(1 if desyncs > 0 or not logger.errors.is_empty() else 0)

func _clients_connected(net) -> bool:
	for i in range(1, net.seats.size()):
		if net.seats[i]["connected"]:
			return true
	return false
