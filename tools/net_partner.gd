extends SceneTree

# A partner for testing a network game with one person: a bot that joins a game
# hosted from the lobby and plays its seat, headless, at a pace that can be followed.
#
#   godot --headless --path . -s tools/net_partner.gd -- [join=<address>[:<port>]] [name=Bia] [deck=<name>] [think=<seconds>]
#   godot --headless --path . -s tools/net_partner.gd -- room=<code> [relay=<url>] ...     (online, through the relay)
#
# It can start before the host: it keeps trying. It stays for undos, new games and a
# host that closes and opens again, until it is stopped (Ctrl+C). Prints the game log,
# as seen from its seat, and what it answered. `think` is how long it waits before an
# answer that does something; passing is quick, so nobody waits for nothing.

const PASS_SECONDS := 0.15
const REJOIN_SECONDS := 3.0

var _net: Node
var _options := {"address": "127.0.0.1", "port": "7777", "name": "Bia", "deck": "mirkwood_tatico", "think": "1.2",
	"room": "", "relay": ""}
var _game_log: GDScript
var _bot_script: GDScript
var _rejoin_in := -1.0

# On stderr, which is not buffered, so that a log file can be followed during the game
func _say(text: String, more: String = "") -> void:
	printerr(text + more)

func _initialize() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("join="):
			var address := arg.trim_prefix("join=")
			_options["address"] = address.get_slice(":", 0)
			if address.contains(":"):
				_options["port"] = address.get_slice(":", 1)
		elif arg.contains("="):
			_options[arg.get_slice("=", 0)] = arg.get_slice("=", 1)
	Engine.max_fps = 30
	await process_frame
	_game_log = load("res://core/log/game_log.gd")
	_bot_script = load("res://core/decisions/bot_player.gd")
	_net = root.get_node("Net")
	if _options["relay"] == "":
		_options["relay"] = _net.get_script().get_script_constant_map()["RELAY_URL"]
	_net.note.connect(func(text: String): _say("  ", text))
	_net.connection_changed.connect(_on_connection_changed)
	_net.game_ready.connect(_on_game_ready)
	_net.refused.connect(_on_refused)
	if _options["room"] != "":
		_say("%s is looking for room %s at %s" % [_options["name"], _options["room"], _options["relay"]])
	else:
		_say("%s is looking for a game at %s:%s" % [_options["name"], _options["address"], _options["port"]])
	_join()
	_play()

func _join() -> void:
	var deck := "res://assets/resources/decks/%s.tres" % _options["deck"]
	if _options["room"] != "":
		_net.join_online(_options["name"], deck, _options["room"], _options["relay"])
		return
	_net.join_game(_options["name"], "res://assets/resources/decks/%s.tres" % _options["deck"], _options["address"], int(_options["port"]))

func _on_connection_changed(on: bool) -> void:
	if on:
		_say("Connected, ready to play")
		# After the client has introduced itself
		_net.set_ready.call_deferred(true)

# Turned away (the name is taken, the game started without it): the client gave up, so
# join again from scratch. An answer refused in the middle of a game is only noted
func _on_refused(reason: String) -> void:
	_say("  refused: ", reason)
	_check_turned_away.call_deferred()

func _check_turned_away() -> void:
	if not _net.active:
		_rejoin_in = REJOIN_SECONDS

func _on_game_ready(label: String) -> void:
	_say("== %s (seat %d, round %d)" % [label, _net.seat + 1, _net.engine.state.round_number])
	_game_log.player_names = _net.seats.map(func(seat: Dictionary): return seat["name"])
	_net.engine.event_emitted.connect(_log_event.bind(_net.engine))

func _log_event(event: Dictionary, engine: Object) -> void:
	var line: String = _game_log.describe(engine.state, event, _net.seat)
	if line != "":
		_say("  ", line)

func _play() -> void:
	var bot = null
	# The decision being answered, and the answer waiting for its time to go
	var thinking := []
	var answer: Variant = null
	var wait := 0.0
	var last := Time.get_ticks_msec()
	while true:
		await process_frame
		var now := Time.get_ticks_msec()
		var delta := (now - last) / 1000.0
		last = now
		if _rejoin_in >= 0.0:
			_rejoin_in -= delta
			if _rejoin_in < 0.0:
				_join()
			continue
		var engine = _net.engine
		if engine == null or not _net.connected:
			thinking = []
			continue
		var decision = engine.pending_for(_net.seat)
		# A refused answer is no longer awaited: it goes again when the decision is open
		if decision == null or _net.is_awaiting(decision):
			continue
		var current := [engine, decision.id, decision.version]
		if thinking != current:
			if bot == null or bot.engine != engine:
				bot = _bot_script.new(engine, _net.seat)
			answer = bot.answer(decision)
			thinking = current
			wait = PASS_SECONDS if _does_nothing(answer) else float(_options["think"])
		wait -= delta
		if wait <= 0.0:
			_net.submit(_net.seat, answer)

func _does_nothing(answer: Variant) -> bool:
	return (answer is Dictionary and answer.get("type") == "pass") or (answer is Array and answer.is_empty())
