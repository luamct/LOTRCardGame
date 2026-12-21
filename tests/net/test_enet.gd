extends TestCase

# Two NetSessions talking over real ENet sockets on localhost, in this process: each
# lives under its own node with its own MultiplayerAPI, the way two machines would.
# Bots play a whole game; midway the host cuts the client off, and the client
# reconnects by itself and gets its seat and the game back.

const DECK := "res://assets/resources/decks/decklist_1.tres"
# The client's deck shares no hero with the host's: the host wouldn't start otherwise
const OTHER_DECK := "res://assets/resources/decks/mirkwood_tatico.tres"
const MAX_FRAMES := 100000

var tree: SceneTree
var sides: Array[Node] = []

func _session(side_name: String) -> NetSession:
	tree = Engine.get_main_loop()
	var side := Node.new()
	side.name = side_name
	tree.root.add_child(side)
	tree.set_multiplayer(SceneMultiplayer.new(), side.get_path())
	var session := NetSession.new()
	session.name = "Net"
	side.add_child(session)
	sides.append(side)
	return session

func _cleanup(sessions: Array) -> void:
	for session: NetSession in sessions:
		session.leave()
	for side in sides:
		tree.set_multiplayer(null, side.get_path())
		side.queue_free()
	await tree.process_frame

# Waits until `done` is true; false if it never was
func _wait(done: Callable, seconds: float = 5.0) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < until:
		if done.call():
			return true
		await tree.process_frame
	return done.call()

func test_two_sessions_play_a_game_over_enet_and_reconnect() -> void:
	var host := _session("HostSide")
	var client := _session("ClientSide")
	client.retry_seconds = 0.3
	var port := 17000 + randi() % 2000
	assert_eq(host.host_game("Ana", DECK, port), OK)
	assert_eq(client.join_game("Bia", OTHER_DECK, "127.0.0.1", port), OK)
	assert_true(await _wait(func(): return host.seats.size() == 2), "Bia reaches the lobby")
	client.set_ready(true)
	assert_true(await _wait(func(): return host.host.can_start()), "Bia is ready")
	host.start_game(12)
	assert_true(await _wait(func(): return client.in_game), "the client gets the game")
	assert_eq(client.seat, 1)

	var bots := {}
	var reconnected := false
	var lost := [0]
	client.connection_changed.connect(func(on: bool): if not on: lost[0] += 1)
	for frame in MAX_FRAMES:
		var engine := host.engine
		if engine.state.game_over:
			break
		if not reconnected and engine.history.size() > 120:
			host.kick(1)
			reconnected = true
			assert_true(await _wait(func(): return lost[0] == 1 and not client.connected), "the client notices it lost the host")
			assert_true(await _wait(func(): return client.connected and client.engine.history.size() == host.engine.history.size()),
				"the client reconnects by itself and gets the game back")
			continue
		var decision := engine.pending_for(0)
		if decision != null:
			assert_eq(host.submit(0, _bot(bots, 0, engine).answer(decision)), "")
		var theirs := client.engine.pending_for(1) if client.connected else null
		if theirs != null and bots.get("sent") != [client.engine, theirs.id, theirs.version]:
			bots["sent"] = [client.engine, theirs.id, theirs.version]
			assert_eq(client.submit(1, _bot(bots, 1, client.engine).answer(theirs)), "")
		await tree.process_frame

	assert_true(host.engine.state.game_over, "the game ends")
	assert_true(reconnected)
	assert_true(await _wait(func(): return client.engine.history.size() == host.engine.history.size()))
	assert_eq(client.engine.state.snapshot_hash(), host.engine.state.snapshot_hash(), "both machines end in the same state")
	assert_eq(client.client.desyncs, 0)
	await _cleanup([host, client])

func test_a_client_that_was_waiting_gets_in_soon_after_the_host_opens() -> void:
	var host := _session("HostSide")
	var client := _session("ClientSide")
	client.retry_seconds = 0.1
	client.connect_timeout = 0.3
	var port := 19000 + randi() % 2000
	assert_eq(client.join_game("Bia", OTHER_DECK, "127.0.0.1", port), OK)
	await _wait(func(): return false, 2.0)
	assert_eq(host.host_game("Ana", DECK, port), OK)
	assert_true(await _wait(func(): return host.seats.size() == 2, 1.0), "Bia gets in on her next try")
	await _cleanup([host, client])

func _bot(bots: Dictionary, seat: int, engine: GameEngine) -> BotPlayer:
	if not bots.has(seat) or bots[seat].engine != engine:
		bots[seat] = BotPlayer.new(engine, seat, 0.0, 40 + seat)
	return bots[seat]
