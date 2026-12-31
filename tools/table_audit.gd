extends SceneTree

# Plays on the real table, headless, checking that it shows the state: after every
# batch of events, and after undo, phase undo, redo and canceled plays thrown in at random. Every frame,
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
	var counts := {"undo": 0, "phase": 0, "redo": 0, "games": 1, "cancel": 0}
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
		_check_hand_order(scenario)
		if problems.is_empty() and rng.randf() < 0.15:
			await _drag_in_hand(scenario, rng)
		if not problems.is_empty():
			break
		var engine = scenario.engine
		if engine.state.game_over:
			if ended == engine:
				continue
			counts["games"] += 1
			ended = engine
			_hand_seen = []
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
		var cancels: bool = local and engine.cancel_point(decision.player) >= 0
		if cancels and not scenario.ui.cancel_buttons.any(func(button): return button.is_visible_in_tree()) and scenario.controller.shown_decision() == decision:
			problems.append("no Cancel button for %s" % decision.kind)
			break
		if cancels and rng.randf() < 0.3:
			counts["cancel"] += 1
			_press_escape()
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

	if hand_drags == 0 and max_decisions >= 100:
		problems.append("no card was dragged along the hand")
	print("Table audit: %d decisions, %d audits, %d games, %d undos, %d phase undos, %d redos, %d canceled, %d responses, %d hand drags" % [
		decisions, audits, counts["games"], counts["undo"], counts["phase"], counts["redo"], counts["cancel"], responses, hand_drags])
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

func _press_escape() -> void:
	var key := InputEventKey.new()
	key.keycode = KEY_ESCAPE
	key.pressed = true
	Input.parse_input_event(key)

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

var hand_drags := 0
# The hand as it was last seen, and the seed of its game
var _hand_seen: Array = []
var _hand_seed := 0

func _hand_ids(scenario) -> Array:
	return scenario.player.hand_cards.map(func(card): return card.card_id)

# Undo and redo rebuild the scene: the cards still in the hand keep the player's order
func _check_hand_order(scenario) -> void:
	var now := _hand_ids(scenario)
	if _hand_seed == scenario.seed:
		var kept := _hand_seen.filter(func(id): return id in now)
		var again := now.filter(func(id): return id in _hand_seen)
		# A card that left the hand and was drawn again comes last, so only a scene
		# that was just rebuilt has to agree
		if _hand_scene != scenario.get_instance_id() and kept != again:
			problems.append("the hand was %s and came back as %s" % [_hand_seen, now])
	_hand_seed = scenario.seed
	_hand_seen = now
	_hand_scene = scenario.get_instance_id()

var _hand_scene := 0

# Drags a card along the hand with the mouse: it takes the place under it, stays there
# when let go, and one carried over the table and back out of it loses no place
func _drag_in_hand(scenario, rng: RandomNumberGenerator) -> void:
	var player = scenario.player
	var size: int = player.hand_cards.size()
	if size < 2 or size != scenario.engine.state.zone(scenario.engine.state.Zone.HAND, scenario.local_player).size() \
			or scenario.ui.picker_panel.visible or scenario.ui.table_is_covered():
		return
	var from := rng.randi() % size
	var to := (from + 1 + rng.randi() % (size - 1)) % size
	var card = player.hand_cards[from]
	if scenario.takes_click(card) or player.hand_cards.any(func(other): return other.is_moving()):
		return
	var before := _hand_ids(scenario)
	var expected := before.duplicate()
	expected.erase(card.card_id)
	expected.insert(to, card.card_id)
	var start := _strip(player, from)
	var finish := _strip(player, to)
	await _mouse_to(start)
	await _mouse_button(start, true)
	if card.state != card.State.DRAGGING:
		problems.append("pressing on %s in the hand picked up nothing" % card.data.name)
		return
	await _mouse_to(start + Vector2(2, 0))
	if _hand_ids(scenario) != before:
		problems.append("the hand changed as soon as %s was picked up" % card.data.name)
	await _mouse_to(finish)
	if _hand_ids(scenario) != expected:
		problems.append("dragging %d to %d in %s gave %s" % [from, to, before, _hand_ids(scenario)])
	await _mouse_to(Vector2(finish.x, 200))
	if not card.inside_drop_area or _hand_ids(scenario) != before:
		problems.append("%s over the table left the hand as %s, not %s" % [card.data.name, _hand_ids(scenario), before])
	await _mouse_to(finish)
	await _mouse_button(finish, false)
	for i in 120:
		await process_frame
		if not player.hand_cards.any(func(other): return other.is_moving()):
			break
	if _hand_ids(scenario) != expected or card.state == card.State.DRAGGING:
		problems.append("%s let go at %d in the hand left it as %s, not %s" % [card.data.name, to, _hand_ids(scenario), expected])
	for i in size - 1:
		if player.hand_cards[i].position.x >= player.hand_cards[i + 1].position.x:
			problems.append("the hand doesn't lie in its order after a drag")
	hand_drags += 1
	_hand_seen = expected
	await _mouse_to(Vector2(5, 300))

# The middle of the strip a place of the hand owns, on the screen
func _strip(player, index: int) -> Vector2:
	var place: Vector3 = player.hand_cards[index]._follow_position
	place.x -= player._card_width() * player.card_spacing * 0.5
	return player.camera.unproject_position(player.cards_container.to_global(place))

func _mouse_to(at: Vector2) -> void:
	var move := InputEventMouseMotion.new()
	move.position = at
	move.global_position = at
	root.push_input(move, true)
	await physics_frame
	await process_frame

func _mouse_button(at: Vector2, pressed: bool) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_LEFT
	click.pressed = pressed
	click.position = at
	click.global_position = at
	root.push_input(click, true)
	await physics_frame
	await process_frame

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
