extends TestCase

# Canceling a play takes back the card the player is using, while it asks them something
# (GameEngine.cancel_point): the card, its cost and its limits are as they were before.
# What the game imposes can't be canceled, nor a card that has shown a card of a deck

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

# In planning, with resources to play anything
func _to_planning(resources: int = 5) -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	for hero in game.state.heroes(0):
		game.engine.add_resources(hero, resources)

# Cards put on the table by a test aren't in the history, so the save can't rebuild them:
# what is checked is where the cancel goes back to
func _use(option: Dictionary) -> int:
	game.reopen_action_window()
	var at := game.engine.history.size()
	assert_eq(game.answer(option), "")
	return at

func test_an_event_that_asks_for_a_card_can_be_canceled() -> void:
	_to_planning()
	game.create("Northern Tracker", GameState.Zone.DISCARD)
	var at := _use({"type": "play", "card": game.create("Stand and Fight").id})
	assert_eq(game.pending_kind(), &"stand_and_fight")
	assert_eq(game.engine.cancel_point(0), at)

func test_an_attachment_can_be_canceled_while_choosing_its_host() -> void:
	_to_planning()
	var at := _use({"type": "play", "card": game.create("Unexpected Courage").id})
	assert_eq(game.pending_kind(), &"attach_target")
	assert_eq(game.engine.cancel_point(0), at)

func test_an_ability_can_be_canceled_after_its_cost() -> void:
	_to_planning()
	var at := _use({"type": "activate", "card": game.hero("Éowyn").id, "action": "discard"})
	assert_eq(game.pending_kind(), &"discard")
	assert_eq(game.engine.cancel_point(0), at)
	assert_eq(game.answer([game.engine.pending.options[0]]), "")
	assert_eq(game.engine.cancel_point(0), -1, "nothing is being chosen")

func test_the_second_choice_of_a_card_cancels_all_of_it() -> void:
	_to_planning()
	game.engine.exhaust(game.hero("Beravor"))
	var at := _use({"type": "play", "card": game.create("Common Cause").id})
	assert_eq(game.answer([game.engine.pending.options[0]]), "")
	assert_eq(game.pending_kind(), &"ready_hero")
	assert_eq(game.engine.cancel_point(0), at)

func test_an_ally_that_asks_when_it_enters_play_goes_back_to_the_hand() -> void:
	_to_planning()
	game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	var at := _use({"type": "play", "card": game.create("Gandalf").id})
	assert_eq(game.pending_kind(), &"gandalf")
	assert_eq(game.engine.cancel_point(0), at)
	game.answer("Deal 4 damage to 1 enemy in play")
	assert_eq(game.pending_kind(), &"damage_enemy")
	assert_eq(game.engine.cancel_point(0), at, "the damage is part of the same play")

func test_a_search_can_be_canceled_until_it_shows_the_cards() -> void:
	_to_planning()
	var at := _use({"type": "play", "card": game.create("Gandalf's Search").id})
	assert_eq(game.engine.cancel_point(0), at, "choosing X")
	game.answer("3")
	assert_eq(game.pending_kind(), &"gandalfs_search")
	assert_eq(game.engine.cancel_point(0), -1, "the cards were seen")
	assert_true(game.engine.undo_point(0) > at, "undo still goes back")

func test_looking_at_the_encounter_deck_can_not_be_canceled() -> void:
	_to_planning()
	_use({"type": "activate", "card": game.create("Denethor", GameState.Zone.PLAY_AREA).id, "action": "look"})
	assert_eq(game.pending_kind(), &"denethor")
	assert_eq(game.engine.cancel_point(0), -1)

func test_what_an_enemy_imposes_during_a_play_can_not_be_canceled() -> void:
	_to_planning()
	var horns := game.put_encounter("Hummerhorns", GameState.Zone.STAGING_AREA)
	var at := _use({"type": "play", "card": game.create("Son of Arnor").id})
	assert_eq(game.pending_kind(), &"engage")
	assert_eq(game.engine.cancel_point(0), at)
	game.answer([horns.id])
	assert_eq(game.pending_kind(), &"damage_hero")
	assert_eq(game.engine.cancel_point(0), -1)

func test_the_response_of_another_card_is_declined_instead() -> void:
	_to_planning()
	var gandalf := game.create("Gandalf")
	_use({"type": "play", "card": game.create("Sneak Attack").id})
	game.answer([gandalf.id])
	assert_eq(game.pending_kind(), &"gandalf")
	assert_eq(game.engine.cancel_point(0), -1)
	assert_true(Decision.DECLINE in game.engine.pending.options)

func test_a_card_is_no_longer_in_use_once_it_resolved() -> void:
	_to_planning()
	_use({"type": "play", "card": game.create("Unexpected Courage").id})
	game.answer([game.hero("Beravor").id])
	assert_eq(game.pending_kind(), &"action_window")
	assert_true(game.engine._track_of(game.engine.pending).uses.is_empty())

func test_steps_of_the_game_can_not_be_canceled() -> void:
	assert_eq(game.engine.cancel_point(0), -1, "action window")
	game.setup_attack("Dol Guldur Orcs")
	assert_eq(game.engine.cancel_point(0), -1, "defend")

func test_there_is_nothing_to_cancel_before_the_game_begins() -> void:
	var fresh := GameFixture.multi(1, 1, false)
	assert_eq(fresh.pending_kind(), &"mulligan")
	assert_eq(fresh.engine.cancel_point(0), -1)
	assert_eq(fresh.engine.cancel_save(0), {})

# In real games: canceling rebuilds exactly the moment before the card was used
func test_canceling_in_bot_games_rebuilds_the_moment_before() -> void:
	var seen := {}
	for deck in ["solo_revised_core", "mirkwood_tatico", "mirkwood_vigia", "leadership_denethor"]:
		for seed in range(1, 7):
			var match_game := BotMatch.new(seed, 0.3, 1, "res://assets/resources/decks/%s.tres" % deck)
			var engine := match_game.engine
			var hashes: Array[int] = [engine.state.snapshot_hash()]
			while not engine.state.game_over and engine.pending != null and hashes.size() < 1500:
				var decision := engine.pending
				var at := engine.cancel_point(0)
				if at >= 0 and int(seen.get(decision.kind, 0)) < 4:
					seen[decision.kind] = int(seen.get(decision.kind, 0)) + 1
					var back := GameEngine.from_save(engine.cancel_save(0), true)
					assert_eq(back.state.snapshot_hash(), hashes[at], "%s, seed %d, %s" % [deck, seed, decision.kind])
					# A card put into play by another (Gandalf by Sneak Attack) goes back to its own question
					assert_true(back.pending.kind in [&"action_window", &"response"] or back.pending.context.has("responders"), String(decision.kind))
				engine.submit(0, match_game.bots[0].answer(decision))
				hashes.append(engine.state.snapshot_hash())
	assert_true(seen.size() >= 10, "few kinds of choices were canceled: %s" % [seen.keys()])

# The others' answers given meanwhile stay
func test_canceling_in_a_network_game_goes_back_for_everyone() -> void:
	var table := NetTable.new()
	table.randomness = 0.3
	table.join("Bia")
	table.start(9)
	var canceled := 0
	for i in 600:
		if table.host.engine.state.game_over or canceled >= 5:
			break
		var client := table.client_at(1)
		var at := client.engine.cancel_point(1)
		if at >= 0:
			canceled += 1
			assert_eq(table.host.engine.cancel_point(1), at, "both machines agree")
			var others := table.host.engine.history.filter(func(entry: Dictionary): return entry["player"] == 0).size()
			client.request_undo("cancel")
			table.pump()
			assert_true(table.host.can_redo())
			assert_eq(client.engine.pending_for(1).type, Decision.Type.ACTION_WINDOW)
			assert_eq(table.host.engine.history.filter(func(entry: Dictionary): return entry["player"] == 0).size(), others)
			assert_eq(client.engine.state.snapshot_hash(), table.host.engine.state.snapshot_hash())
			# Move on: the bot would only use the card again
			client.request_undo("redo")
			table.pump()
		assert_eq(table.step(), "")
	assert_true(canceled > 0, "Bia used a card that asked something")
