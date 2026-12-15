extends TestCase

# Steps everyone plays at once (GameEngine.in_parallel): several decisions open
# together, answered in any order, and undo taking back one player's answer only

func _hand_card(game: GameFixture, card_name: String, player: int) -> CardState:
	return game.card_named(card_name, GameState.Zone.HAND, player)

func test_every_player_plans_at_the_same_time() -> void:
	var game := GameFixture.multi(2)
	assert_true(game.advance_to_phase(GameState.Phase.PLANNING))
	var open := game.engine.pendings()
	assert_eq(open.size(), 2)
	assert_eq(open.map(func(d: Decision): return d.player), [0, 1])
	assert_eq(game.engine.submit(1, {"type": "pass"}), "", "the second player may answer first")
	assert_eq(game.engine.pending_for(0).context["step"], &"planning", "the first player is still planning")
	assert_eq(game.engine.pending_for(1), null)

func test_mulligans_are_answered_in_any_order() -> void:
	var game := GameFixture.multi(2, 1, false)
	assert_eq(game.engine.pendings().size(), 2)
	assert_eq(game.engine.submit(1, "Mulligan"), "")
	assert_eq(game.engine.pending_for(0).kind, &"mulligan")
	assert_eq(game.engine.submit(0, "Keep"), "")
	assert_eq(game.engine.history.map(func(e: Dictionary): return e["player"]), [1, 0])

func _to_optional_engagement(game: GameFixture, enemies: Array) -> Array[CardState]:
	assert_true(game.advance_to_phase(GameState.Phase.TRAVEL))
	game.clear_encounter_area()
	var placed: Array[CardState] = []
	for enemy_name in enemies:
		placed.append(game.put_encounter(enemy_name, GameState.Zone.STAGING_AREA))
	for player in game.state.players:
		player.threat = 20
	assert_true(game.advance_to_decision(&"optional_engage"))
	return placed

func test_an_enemy_someone_engages_leaves_the_others_choices() -> void:
	var game := GameFixture.multi(2)
	var enemies := _to_optional_engagement(game, ["King Spider", "East Bight Patrol"])
	assert_eq(game.engine.pendings().size(), 2)
	assert_eq(game.engine.submit(1, [enemies[0].id]), "")
	var mine := game.engine.pending_for(0)
	assert_eq(mine.options, [enemies[1].id], "the engaged enemy is no longer offered")
	assert_eq(mine.version, 1)
	assert_ne(game.engine.submit(0, [enemies[0].id]), "", "nor accepted")

func test_a_choice_with_nothing_left_is_closed() -> void:
	var game := GameFixture.multi(2)
	var enemies := _to_optional_engagement(game, ["King Spider"])
	var before := game.engine.history.size()
	assert_eq(game.engine.submit(1, [enemies[0].id]), "")
	assert_true(game.engine.pending_for(0) == null or game.engine.pending_for(0).kind != &"optional_engage")
	assert_eq(game.engine.history.size(), before + 1, "closed by the engine, not answered")

# Hasty Stroke in the second player's hand answers the shadow of an attack on the
# first player: while they decide, the others wait, their own attack included
func test_a_response_by_another_player_holds_everyone() -> void:
	var game := GameFixture.multi(2)
	assert_true(game.advance_to_phase(GameState.Phase.TRAVEL))
	game.clear_encounter_area()
	game.put_encounter("King Spider", GameState.Zone.ENGAGED, 0)
	game.put_encounter("Hummerhorns", GameState.Zone.ENGAGED, 1)
	game.stack_encounter("Forest Gate")
	game.stack_encounter("East Bight Patrol")
	for card in game.state.zone_cards(GameState.Zone.HAND, 0):
		if card.definition.name == "Hasty Stroke":
			game.engine.move_card(card, GameState.Zone.DECK)
	game.put_in_hand("Hasty Stroke", 1)
	assert_true(game.advance_to_decision(&"defend"))
	assert_eq(game.engine.pendings().map(func(d: Decision): return d.kind), [&"defend", &"defend"])
	assert_eq(game.engine.submit(0, []), "")
	var open := game.engine.pendings()
	assert_eq(open.size(), 1, "only the response can be answered")
	assert_eq(open[0].player, 1)
	assert_eq(open[0].kind, &"response")
	assert_ne(game.engine.submit(1, []), "", "the second player's own attack waits")
	assert_eq(game.engine.submit(1, "Pass"), "")
	assert_eq(game.engine.pending_for(1).kind, &"defend")
	assert_eq(game.engine.pending_for(0).kind, &"undefended_damage")

func test_undo_takes_back_only_my_answer_in_a_parallel_step() -> void:
	var game := GameFixture.multi(2)
	assert_true(game.advance_to_decision(&"commit"))
	var mine := game.hero("Beravor")
	var theirs := game.card_named("Beravor", GameState.Zone.PLAY_AREA, 1)
	assert_eq(game.engine.submit(0, [mine.id]), "")
	assert_eq(game.engine.submit(1, [theirs.id]), "")
	var undone := game.engine.undone(0)
	assert_eq(undone.pending_for(0).kind, &"commit", "my commit is open again")
	assert_true(undone.state.card(theirs.id).committed, "theirs stays")
	assert_false(undone.state.card(mine.id).committed)

func test_undo_drops_what_others_did_in_later_steps() -> void:
	var game := GameFixture.multi(2)
	assert_true(game.advance_to_decision(&"commit"))
	var theirs := game.card_named("Beravor", GameState.Zone.PLAY_AREA, 1)
	assert_eq(game.engine.submit(0, [game.hero("Beravor").id]), "")
	assert_eq(game.engine.submit(1, [theirs.id]), "")
	assert_eq(game.engine.pending_for(1).context["step"], &"after_commit")
	assert_eq(game.engine.submit(1, {"type": "pass"}), "")
	var save := game.engine.undo_save(0)
	assert_eq(save["history"].size(), game.engine.history.size() - 2, "my commit and their pass after it go")
	var undone := GameEngine.from_save(save, true)
	assert_true(undone.state.card(theirs.id).committed)
	assert_eq(undone.pending_for(1), null, "they wait for me to commit")

func test_redo_brings_back_the_undone_game_until_someone_chooses() -> void:
	var stack := UndoStack.new()
	var before := [{"player": 0, "answer": 1}, {"player": 1, "answer": 2}]
	var after := [{"player": 1, "answer": 2}]
	stack.push(before, after)
	assert_true(stack.can_redo(after))
	assert_true(stack.can_redo(after + [{"player": 0, "answer": 3, "auto": true}]), "automatic answers don't count")
	assert_false(stack.can_redo(after + [{"player": 0, "answer": 3}]))
	assert_eq(stack.pop(after), before)
	assert_false(stack.can_redo(after))

# Bots answering open decisions in random order: the games end, and a replay of the
# saved history is the same game
func test_games_with_answers_in_any_order_replay_the_same() -> void:
	for seed in range(1, 9):
		var players := 2 + seed % 2
		var game := BotMatch.new(seed, 0.2, players)
		game.interleave = RandomNumberGenerator.new()
		game.interleave.seed = seed
		game.play()
		assert_eq(game.problem, "", "seed %d" % seed)
		var copy := GameEngine.from_save(str_to_var(var_to_str(game.engine.to_save())))
		assert_eq(copy.state.snapshot_hash(), game.engine.state.snapshot_hash(), "seed %d replays the same" % seed)
