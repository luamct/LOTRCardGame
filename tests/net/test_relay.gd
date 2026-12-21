extends TestCase

# Online games: a RelayServer on localhost, in this process, and two NetSessions that
# reach each other only through it, by room code. Bots play a whole game; midway the
# host drops the client, and later the host itself loses the relay and opens the room
# again, and the client gets its seat and the game back both times.

const DECK := "res://assets/resources/decks/decklist_1.tres"
# The client's deck shares no hero with the host's: the host wouldn't start otherwise
const OTHER_DECK := "res://assets/resources/decks/mirkwood_tatico.tres"
const MAX_FRAMES := 100000

var tree: SceneTree
var relay: RelayServer
var url := ""
var sessions: Array[NetSession] = []

func before_each() -> void:
	tree = Engine.get_main_loop()
	relay = RelayServer.new()
	relay.log_line = func(_text: String): pass
	var port := 21000 + randi() % 2000
	assert_eq(relay.listen(port, "127.0.0.1"), OK)
	url = "ws://127.0.0.1:%d" % port
	tree.process_frame.connect(relay.poll)

func _session(side_name: String) -> NetSession:
	var session := NetSession.new()
	session.name = side_name
	session.retry_seconds = 0.2
	tree.root.add_child(session)
	sessions.append(session)
	return session

func _cleanup() -> void:
	for session in sessions:
		session.leave()
		session.queue_free()
	sessions.clear()
	tree.process_frame.disconnect(relay.poll)
	relay.stop()
	await tree.process_frame

# Waits until `done` is true; false if it never was
func _wait(done: Callable, seconds: float = 5.0) -> bool:
	var until := Time.get_ticks_msec() + int(seconds * 1000)
	while Time.get_ticks_msec() < until:
		if done.call():
			return true
		await tree.process_frame
	return done.call()

func test_two_sessions_play_a_game_through_the_relay_and_reconnect() -> void:
	var host := _session("Host")
	var client := _session("Client")
	var codes: Array[String] = []
	host.room_opened.connect(func(code: String): codes.append(code))
	assert_eq(host.host_online("Ana", DECK, url), OK)
	assert_true(await _wait(func(): return codes.size() == 1), "the relay gives the host a room")
	assert_eq(codes[0].length(), RelayServer.CODE_LENGTH)
	assert_eq(client.join_online("Bia", OTHER_DECK, codes[0].to_lower(), url), OK)
	assert_true(await _wait(func(): return host.seats.size() == 2), "Bia reaches the lobby with the code")
	client.set_ready(true)
	assert_true(await _wait(func(): return host.host.can_start()), "Bia is ready")
	host.start_game(12)
	assert_true(await _wait(func(): return client.in_game), "the client gets the game")
	assert_eq(client.seat, 1)

	var bots := {}
	var dropped := false
	var host_left := false
	for frame in MAX_FRAMES:
		var engine := host.engine
		if engine.state.game_over:
			break
		if not dropped and engine.history.size() > 40:
			dropped = true
			host.kick(1)
			assert_true(await _wait(func(): return not client.connected), "the client notices it was dropped")
			assert_true(await _wait(func(): return client.connected and client.engine.history.size() == host.engine.history.size()),
				"the client joins the room again and gets the game back")
			continue
		if not host_left and engine.history.size() > 90:
			host_left = true
			host._link.close()
			host._on_relay_closed()
			assert_true(await _wait(func(): return not client.connected), "the client sees its host leave the room")
			var back := func(): return codes.size() == 2 and client.connected and client.engine.history.size() == host.engine.history.size()
			assert_true(await _wait(back), "the host opens the same room again, and the client is back")
			assert_eq(codes[1], codes[0])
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
	assert_true(dropped and host_left)
	assert_true(await _wait(func(): return client.engine.history.size() == host.engine.history.size()))
	assert_eq(client.engine.state.snapshot_hash(), host.engine.state.snapshot_hash(), "both machines end in the same state")
	assert_eq(client.client.desyncs, 0)
	await _cleanup()

func test_a_guest_waits_in_the_room_until_its_host_opens_it() -> void:
	var host := _session("Host")
	var client := _session("Client")
	assert_eq(client.join_online("Bia", OTHER_DECK, "K7PX", url), OK)
	await _wait(func(): return false, 0.5)
	assert_false(client.connected)
	assert_eq(relay.room_count(), 1)
	assert_eq(host.host_online("Ana", DECK, url, "K7PX"), OK)
	assert_true(await _wait(func(): return host.seats.size() == 2, 2.0), "Bia gets in as soon as the room opens")
	assert_eq(host.room, "K7PX")
	await _cleanup()

func test_a_code_of_the_wrong_length_is_refused_for_good() -> void:
	var client := _session("Client")
	var reasons: Array[String] = []
	client.refused.connect(func(reason: String): reasons.append(reason))
	assert_eq(client.join_online("Bia", OTHER_DECK, "K7", url), OK)
	assert_true(await _wait(func(): return reasons.size() == 1), "the relay turns the code away")
	assert_false(client.active, "and the client stops trying")
	await _wait(func(): return false, 0.3)
	assert_eq(relay.room_count(), 0)
	await _cleanup()

func _bot(bots: Dictionary, seat: int, engine: GameEngine) -> BotPlayer:
	if not bots.has(seat) or bots[seat].engine != engine:
		bots[seat] = BotPlayer.new(engine, seat, 0.0, 40 + seat)
	return bots[seat]
