extends SceneTree

# Plays on the real table, headless, checking that it shows the state: after every
# batch of events, and after undo, phase undo and redo thrown in at random. Every frame,
# it checks that the cards drawn or put back don't cut through one another. The
# BotPlayer answers through the scenario's own `_answer`, like the mouse does.
# Usage: godot --headless --path . --fixed-fps 30 -s tools/table_audit.gd -- [decisions] [randomness] [seed=<n>] [players=<n>] [net=host|client]
# The game's seed is printed; pass it back as seed=<n> to replay a failure.
# players=<n> seats more players at the table; bots answer for all of them.
# net=host or net=client plays a network game of two over ENet on localhost: the
# table is this machine's (the autoload Net), the other machine is a NetSession in
# this process, answered by its own bot.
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

var problems: Array[String] = []
var responses := 0

func _initialize() -> void:
	var args: Array[String] = []
	args.assign(OS.get_cmdline_user_args())
	var max_decisions := int(args[0]) if args.size() > 0 else 300
	var randomness := float(args[1]) if args.size() > 1 else 0.3
	var net_role := ""
	var game_seed := 0
	for arg in args:
		if arg.begins_with("net="):
			net_role = arg.trim_prefix("net=")
		if arg.begins_with("seed="):
			game_seed = int(arg.trim_prefix("seed="))

	await process_frame
	var logger := ErrorCounter.new()
	OS.add_logger(logger)
	var bot_script: GDScript = load("res://core/decisions/bot_player.gd")
	var rng := RandomNumberGenerator.new()
	rng.seed = 11
	var other = null
	if net_role != "":
		other = await _start_network(net_role, game_seed if game_seed != 0 else 7)
		if other == null:
			print("Table audit: could not start the network game")
			quit(1)
			return
	if net_role == "client":
		_watch_answers(root.get_node("Net").client)
	change_scene_to_file("res://scenes/scenarios/scenario.tscn")

	var decisions := 0
	var audits := 0
	var counts := {"undo": 0, "phase": 0, "redo": 0, "games": 1}
	var bots := {}
	var idle_frames := 0
	# The engine whose end was seen: in a network game the new one comes from the host
	var ended = null
	while decisions < max_decisions and problems.is_empty() and logger.errors.is_empty():
		await process_frame
		if other != null:
			_answer_for_other(other, bots, bot_script, randomness)
		var scenario = current_scene
		if scenario != null and scenario.has_method("audit_table") and scenario.is_node_ready():
			var crossing := _crossing_cards(scenario)
			if crossing != "":
				problems.append("after %d decisions: %s" % [decisions, crossing])
				break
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
		_open_piles(scenario)
		if not problems.is_empty():
			break
		var engine = scenario.engine
		if engine.state.game_over:
			if ended == engine:
				continue
			counts["games"] += 1
			ended = engine
			scenario.new_game()
			continue
		var decision = engine.pending_for(scenario.local_player) if other != null else engine.pending
		if decision == null or (other != null and root.get_node("Net").is_awaiting(decision)):
			continue
		var local: bool = decision.player == scenario.local_player
		if local and scenario.can_redo() and rng.randf() < 0.5:
			counts["redo"] += 1
			scenario.redo()
			continue
		var roll := rng.randf()
		if local and decisions > 5 and roll < 0.08:
			counts["undo"] += 1
			scenario.undo()
			continue
		if local and decisions > 5 and roll < 0.11:
			counts["phase"] += 1
			scenario.undo_phase()
			continue
		var bot = bots.get(decision.player)
		if bot == null or bot.engine != engine:
			bot = bot_script.new(engine, decision.player, randomness, rng.randi())
			bots[decision.player] = bot
		scenario.ui.hide_options()
		scenario.ui.hide_picker()
		var answer: Variant = bot.answer(decision)
		if local and decision.kind == &"response":
			_respond(scenario, decision, answer)
		else:
			scenario.answer(answer, false, decision.player)
		decisions += 1

	print("Table audit: %d decisions, %d audits, %d games, %d undos, %d phase undos, %d redos, %d responses" % [
		decisions, audits, counts["games"], counts["undo"], counts["phase"], counts["redo"], responses])
	for problem in problems:
		print("  TABLE: " + problem)
	for error in logger.errors:
		print("  ERROR: " + error)
	if other != null:
		var net = root.get_node("Net")
		var desyncs: int = net.client.desyncs if net.client != null else other.client.desyncs
		print("Network: %d desyncs" % desyncs)
		if desyncs > 0:
			problems.append("desync")
	quit(1 if not problems.is_empty() or not logger.errors.is_empty() else 0)

# No decision is answered again while the answer is on its way to the host
func _watch_answers(client) -> void:
	var send: Callable = client.send
	client.refused.connect(func(_reason: String, _fatal: bool): _last_sent = [])
	client.send = func(message: Dictionary):
		if message["t"] == "answer":
			var key := [client.engine, message["decision"]]
			if key == _last_sent:
				problems.append("the answer to decision %d was sent twice" % message["decision"])
			_last_sent = key
		send.call(message)

var _last_sent := []
var _opened_piles := {}

# Opens each discard pile once, like a click on the card enlarged by the hover: the
# enlarged view goes away, and the mouse still over the card doesn't bring it back
func _open_piles(scenario) -> void:
	for pile in [scenario.player.discard_pile, scenario.view._encounter_discard]:
		if _opened_piles.has(pile.name) or pile.get_child_count() == 0:
			continue
		_opened_piles[pile.name] = true
		var card = pile.get_child(pile.get_child_count() - 1)
		card.enter_highlight()
		if card.reading_viewport._shown == null:
			problems.append("the hover doesn't enlarge the top of %s" % pile.name)
		scenario.view.show_pile_of(card)
		card._on_area_3d_input_event(null, null, Vector3.ZERO, Vector3.ZERO, 0)
		if card.reading_viewport._shown != null:
			problems.append("%s opened with its card still enlarged" % pile.name)
		scenario.ui.hide_pile()

# Through the clicks a player would give: on the card that responds, or on PASS
func _respond(scenario, decision, answer: String) -> void:
	var before: int = scenario.engine.history.size()
	var uses: Dictionary = scenario.controller.responses(decision, scenario.engine.state)
	if answer == decision.options[0]:
		scenario.controller.press_main_button()
	else:
		scenario.on_card_clicked(scenario.view.cards[uses.find_key(answer)])
	responses += 1
	if root.get_node("Net").in_game:
		return
	var given: Dictionary = scenario.engine.history[before] if scenario.engine.history.size() > before else {}
	if str(given.get("answer")) != answer:
		problems.append("clicking to answer '%s' gave %s" % [answer, given.get("answer")])

# Two cards of the hand, on their way to it from a deck, or back to a deck, that cut
# through each other in this frame: "" when none do. A dragged card goes where the mouse does
func _crossing_cards(scenario) -> String:
	var shown: Array = scenario.player.cards_container.get_children() + scenario.player.deck.get_children() \
		+ scenario.encounter_deck.get_children()
	shown = shown.filter(func(node): return "card_id" in node and node.visible)
	for i in shown.size():
		for j in range(i + 1, shown.size()):
			if _cross(shown[i].global_transform, shown[j].global_transform):
				return "%s and %s cut through each other" % [shown[i].data.name, shown[j].data.name]
	return ""

# Separating axes between two boxes the size of a card, a little thinner than the mesh
func _cross(a: Transform3D, b: Transform3D) -> bool:
	const HALF := Vector3(2.5, 0.0095, 3.5)
	var between := b.origin - a.origin
	var axes: Array[Vector3] = []
	for i in 3:
		axes.append_array([a.basis[i], b.basis[i]])
		for j in 3:
			axes.append(a.basis[i].cross(b.basis[j]))
	for axis in axes:
		if axis.length() < 0.001:
			continue
		var reach := 0.0
		for i in 3:
			reach += (absf(axis.dot(a.basis[i])) + absf(axis.dot(b.basis[i]))) * HALF[i]
		if absf(axis.dot(between)) >= reach:
			return false
	return true

# Seats two over ENet on localhost: this machine (the autoload Net) as `role`, the
# other one under its own node with its own MultiplayerAPI. Returns the other session
func _start_network(role: String, game_seed: int):
	var net = root.get_node("Net")
	var side := Node.new()
	side.name = "OtherMachine"
	root.add_child(side)
	set_multiplayer(SceneMultiplayer.new(), side.get_path())
	var other = load("res://net/net_session.gd").new()
	other.name = "Net"
	side.add_child(other)
	var deck := "res://assets/resources/decks/decklist_1.tres"
	# The other machine's deck shares no hero with this one: the host wouldn't start
	var other_deck := "res://assets/resources/decks/mirkwood_tatico.tres"
	var port := 17000 + randi() % 2000
	var host = net if role == "host" else other
	var client = other if role == "host" else net
	if host.host_game("Ana", other_deck if host == other else deck, port) != OK or client.join_game("Bia", other_deck if client == other else deck, "127.0.0.1", port) != OK:
		return null
	for i in 600:
		await process_frame
		if host.seats.size() == 2:
			break
	client.set_ready(true)
	for i in 600:
		await process_frame
		if host.host.can_start():
			break
	host.start_game(game_seed)
	for i in 600:
		await process_frame
		if client.in_game:
			break
	if not client.in_game:
		return null
	print("Network game as %s, seed %d" % [role, game_seed])
	return other

# The other machine's bot answers its own decisions, once per answer
func _answer_for_other(other, bots: Dictionary, bot_script: GDScript, randomness: float) -> void:
	var engine = other.engine
	if engine == null or engine.state.game_over:
		return
	var decision = engine.pending_for(other.seat)
	if decision == null or other.is_awaiting(decision):
		return
	var bot = bots.get("other")
	if bot == null or bot.engine != engine:
		bot = bot_script.new(engine, other.seat, randomness, 99)
		bots["other"] = bot
	var error: String = other.submit(other.seat, bot.answer(decision))
	if error != "":
		print("other machine's answer refused: %s" % error)
