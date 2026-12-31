extends TestCase

# The network protocol, with the host and clients wired in memory (NetTable).
# tests/net/test_enet.gd plays the same over real ENet sockets.

func _all_equal(values: Array) -> bool:
	return values.all(func(value): return value == values[0])

func test_two_players_finish_a_game_with_the_same_state() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.start(3)
	assert_eq(table.host.engine.state.players.size(), 2)
	assert_eq(table.client_at(1).seat, 1)
	assert_eq(table.play(5000), "")
	assert_true(table.host.engine.state.game_over, "the game should end")
	assert_true(table.client_at(1).engine.state.game_over, "the client's copy should end too")
	assert_true(_all_equal(table.hashes()), "every machine ends in the same state")
	assert_eq(table.client_at(1).desyncs, 0)

func test_three_players_with_random_answers() -> void:
	var table := NetTable.new()
	table.randomness = 0.3
	table.join("Bia")
	table.join("Caio")
	table.start(8)
	assert_eq(table.host.engine.state.players.size(), 3)
	assert_eq(table.play(8000), "")
	assert_true(table.host.engine.state.game_over)
	assert_true(_all_equal(table.hashes()))
	for client: NetClient in table.clients.values():
		assert_eq(client.desyncs, 0)

# Machines with different rules would replay the same answers into different games:
# the host turns such a client away for good, saying both versions, before it sits
func test_a_client_with_other_rules_is_turned_away() -> void:
	var table := NetTable.new()
	table.host.rules = "0ther000"
	var refused: Array = []
	var peer := table.join("Bia")
	table.clients[peer].refused.connect(func(reason: String, fatal: bool): refused.append([reason, fatal]))
	table.clients[peer].connected()
	table.pump()
	assert_eq(table.host.seats.size(), 1, "Bia doesn't sit")
	assert_true(refused.size() > 0 and refused[0][1], "and is told it is fatal")
	assert_true("0ther000" in refused[0][0] and RulesVersion.fingerprint() in refused[0][0], refused[0][0])
	table.host.rules = RulesVersion.fingerprint()
	table.clients[peer].connected()
	table.pump()
	assert_eq(table.host.seats.size(), 2, "with the same rules she sits")

func test_the_rules_fingerprint_covers_rules_and_cards_but_not_the_table() -> void:
	var files := RulesVersion.files()
	assert_true("res://core/engine/game_engine.gd" in files)
	assert_true("res://cards/scripts/gandalf.gd" in files)
	assert_true("res://net/net_host.gd" in files)
	assert_false("res://net/relay/relay_server.gd" in files)
	assert_false(Array(files).any(func(path: String): return path.begins_with("res://scenes")))
	assert_true(Array(files).any(func(path: String): return path.begins_with("res://assets/resources/cards/")))
	var one := RulesVersion.of_files(files)
	assert_eq(one, RulesVersion.fingerprint())
	assert_ne(RulesVersion.of_files(files.slice(1)), one, "a file less is another version")

func test_lobby_needs_everyone_ready_and_unique_names() -> void:
	var table := NetTable.new()
	table.join("Bia")
	assert_false(table.host.can_start(), "Bia is not ready")
	var refused: Array = []
	var peer := table.join("bia")
	table.clients[peer].refused.connect(func(reason: String, fatal: bool): refused.append([reason, fatal]))
	table.clients[peer].connected()
	table.pump()
	assert_eq(table.host.seats.size(), 2, "a name already taken is turned away")
	assert_true(refused.size() > 0 and refused[0][1], "and the client is told it is fatal")
	table.client_at(1).set_ready(true)
	table.pump()
	assert_true(table.host.can_start())

func test_deck_choice_reaches_the_game() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.client_at(1).set_deck("res://assets/resources/decks/leadership_denethor.tres")
	table.start(5)
	var heroes := table.host.engine.state.heroes(1).map(func(c: CardState): return c.definition.name)
	assert_true("Denethor" in heroes, "leadership_denethor has Denethor: %s" % [heroes])

# A unique hero can't be in play twice, even at different players: the host waits
# until the decks share none
func test_decks_sharing_a_hero_dont_start() -> void:
	var table := NetTable.new()
	table.join("Bia", "res://assets/resources/decks/mirkwood_muralha.tres")
	table.client_at(1).set_ready(true)
	table.pump()
	assert_eq(table.host.shared_heroes(), ["Beravor", "Éowyn", "Théodred"] as Array[String])
	assert_false(table.host.can_start(), "both decks have Beravor, Éowyn and Théodred")
	table.client_at(1).set_deck("res://assets/resources/decks/mirkwood_tatico.tres")
	table.pump()
	assert_true(table.host.can_start())

func test_reconnect_rebuilds_the_game_in_progress() -> void:
	var table := NetTable.new()
	var peer := table.join("Bia")
	table.start(4)
	assert_eq(table.play(60), "")
	table.drop(peer)
	assert_eq(table.host.seats[1]["peer"], 0, "the seat waits for Bia")
	# A stranger cannot take the seat while the game runs
	var stranger := table.join("Zed")
	assert_eq(table.clients[stranger].seat, -1)
	assert_null(table.clients[stranger].engine)
	table.drop(stranger)
	table.join("Bia")
	var client := table.client_at(1)
	assert_not_null(client, "Bia is back in seat 1")
	assert_eq(client.engine.history.size(), table.host.engine.history.size())
	assert_true(_all_equal(table.hashes()))
	assert_eq(table.play(5000), "")
	assert_true(table.host.engine.state.game_over)
	assert_true(_all_equal(table.hashes()))

func test_restarted_client_takes_its_seat_before_the_old_connection_times_out() -> void:
	var table := NetTable.new()
	var old_peer := table.join("Bia")
	table.start(4)
	assert_eq(table.play(40), "")
	# The old connection still counts as connected: the host has not noticed yet
	table.clients.erase(old_peer)
	var dropped: Array = []
	table.host.drop = func(peer: int): dropped.append(peer)
	var peer := table.join("Bia")
	assert_eq(dropped, [old_peer], "the stale connection is dropped")
	assert_eq(table.host.seats[1]["peer"], peer)
	assert_eq(table.client_at(1).engine.history.size(), table.host.engine.history.size())
	table.host.peer_left(old_peer)
	assert_eq(table.host.seats[1]["peer"], peer, "the old connection closing later changes nothing")
	assert_eq(table.play(5000), "")
	assert_true(_all_equal(table.hashes()))

func test_desync_is_detected_and_healed() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.start(6)
	assert_eq(table.play(30), "")
	var client := table.client_at(1)
	var notes: Array = []
	client.note.connect(func(text: String): notes.append(text))
	# Something only this copy of the game did
	client.engine.state.players[1].threat += 3
	assert_eq(table.step(), "")
	assert_eq(client.desyncs, 1, "the next answer shows the hashes differ")
	assert_true(notes.size() > 0 and notes[0].begins_with("Desync"), "and the log says so: %s" % [notes])
	assert_true(_all_equal(table.hashes()), "the client rebuilt the host's game")
	assert_eq(table.play(5000), "")
	assert_eq(client.desyncs, 1)

func test_stale_answer_is_refused() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.start(2)
	# Wait for a decision of Bia's
	for i in 200:
		if table.host.engine.pending_for(1) != null:
			break
		table.step()
	var client := table.client_at(1)
	var refused: Array = []
	client.refused.connect(func(reason: String, _fatal: bool): refused.append(reason))
	var answer: Variant = ScriptedPlayer.new().answer(client.engine.pending_for(1))
	client.submit(1, answer)
	client.submit(1, answer)
	var before := table.host.engine.history.size()
	table.pump()
	assert_eq(table.host.engine.history.size(), before + 1, "only the first one counts")
	assert_eq(refused.size(), 1)
	assert_true(_all_equal(table.hashes()))

# The table doesn't ask again what was answered, until the host refuses it
func test_an_answer_is_awaited_until_the_host_replies() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.start(2)
	var client := table.client_at(1)
	var open := client.engine.pending_for(1)
	assert_false(client.is_awaiting(open))
	client.submit(1, ScriptedPlayer.new().answer(open))
	assert_true(client.is_awaiting(open), "its answer is on the way")
	client.receive({"t": "refused", "reason": "late", "decision": open.id - 1})
	assert_true(client.is_awaiting(open), "the refusal of an older answer changes nothing")
	client.receive({"t": "refused", "reason": "late", "decision": open.id})
	assert_false(client.is_awaiting(open), "it can be answered again")
	client.submit(1, ScriptedPlayer.new().answer(open))
	table.pump()
	assert_false(client.is_awaiting(client.engine.pending_for(1)))
	assert_eq(client.engine.history.size(), 1)

func test_four_players_play_with_the_decks_of_the_game() -> void:
	var table := NetTable.new()
	for player_name in ["Bia", "Caio", "Davi"]:
		table.join(player_name)
	table.start(3)
	assert_eq(table.play(200), "")
	assert_true(_all_equal(table.hashes()))

func test_undo_and_redo_go_back_for_everyone() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.start(9)
	assert_eq(table.play(80), "")
	var client := table.client_at(1)
	var labels: Array = []
	client.game_ready.connect(func(label: String): labels.append(label))
	var size_before := table.host.engine.history.size()
	var point := table.host.engine.undo_point(1)
	assert_true(point >= 0, "Bia has answered something by now")
	client.request_undo("undo")
	table.pump()
	assert_true(table.host.engine.history.size() < size_before)
	assert_eq(client.engine.history.size(), table.host.engine.history.size())
	assert_true(table.host.engine.pending_for(1) != null, "Bia's decision is open again")
	assert_true(_all_equal(table.hashes()))
	assert_eq(labels, ["Undo by Bia"], "every table hears who undid")
	assert_true(table.host.can_redo())
	assert_true(client.can_redo, "the client knows there is something to redo")
	client.request_undo("redo")
	table.pump()
	assert_eq(table.host.engine.history.size(), size_before, "redo brings the game back as it was")
	assert_true(_all_equal(table.hashes()))

func test_new_game_after_the_end() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.start(3)
	assert_eq(table.play(5000), "")
	table.client_at(1).request_new_game()
	table.pump()
	assert_false(table.host.engine.state.game_over)
	assert_eq(table.host.engine.state.players.size(), 2)
	assert_true(_all_equal(table.hashes()))

# Players choosing at the same time: answers cross on the way to the host, each one
# says which decision it answers, and every machine ends in the host's state
func test_answers_sent_at_the_same_time() -> void:
	var table := NetTable.new()
	table.join("Bia")
	table.join("Caio")
	table.start(6)
	var together := 0
	for i in 3000:
		if table.host.engine.state.game_over:
			break
		var accepted := table.step_together()
		if accepted > 1:
			together += 1
		if accepted == 0:
			assert_eq(table.step(), "")
		assert_true(_all_equal(table.hashes()), "same state after round %d" % table.host.engine.state.round_number)
	assert_true(table.host.engine.state.game_over, "the game ends")
	assert_true(together > 10, "several answers were accepted in one exchange %d times" % together)
	for client: NetClient in table.clients.values():
		assert_eq(client.desyncs, 0)
