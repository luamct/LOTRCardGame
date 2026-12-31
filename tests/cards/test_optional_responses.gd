extends TestCase

# "Response:" on player cards: always optional, offered only when it does something, in
# one window per trigger (GameEngine._offer_response), and taken by the table itself when
# it only helps (CardScript.only_helps)

const PASS := {"type": "pass"}

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	_empty_table()

# No encounter effects, and no card in hand that could respond too
func _empty_table() -> void:
	game.quiet_encounter_deck()
	for player in game.state.players:
		for card in game.state.zone_cards(GameState.Zone.HAND, player.index):
			game.engine.move_card(card, GameState.Zone.REMOVED)

func _two_players() -> void:
	game = GameFixture.multi(2)
	game.advance_until(func(): return game.state.phase == GameState.Phase.PLANNING and game.engine.pending_for(1) != null)
	_empty_table()

# Puts the ally into play as an effect does, and goes on to what that asks
func _enter(card_name: String) -> CardState:
	var card := game.create(card_name)
	game.engine.put_into_play(card, 0)
	_pass_windows()
	return card

func _pass_windows() -> void:
	for player in game.state.players.size():
		assert_eq(game.engine.submit(player, PASS), "")

func _commit(cards: Array) -> void:
	assert_true(game.advance_to_decision(&"commit"))
	assert_eq(game.answer(cards.map(func(c: CardState): return c.id)), "")

func _is_offered(card_name: String) -> bool:
	return game.pending_kind() == &"response" and "Use %s" % card_name in game.engine.pending.options

# The question is the choice the card asks for, with a way to decline in it
func _asks_choice(card: CardState) -> bool:
	return game.engine.pending != null and game.engine.pending.context.get("responders", []) == [card.id] \
		and game.pending_kind() != &"response"

func _horn(host: CardState) -> CardState:
	var horn := game.create("Horn of Gondor", GameState.Zone.HAND, host.controller)
	game.engine.attach(horn, host, host.controller)
	return horn

func _kill_an_ally() -> void:
	game.engine.deal_damage(game.create("Gléowine", GameState.Zone.PLAY_AREA), 9)

# ---------------------------------------------------------------- Each card

func test_gandalf_may_do_nothing() -> void:
	var threat := game.state.players[0].threat
	assert_true(_asks_choice(_enter("Gandalf")))
	assert_eq(game.engine.pending.options, [Decision.DECLINE, "Draw 3 cards", "Reduce your threat by 5"])
	game.answer(Decision.DECLINE)
	assert_ne(game.pending_kind(), &"gandalf", "asked once")
	assert_eq(game.state.players[0].threat, threat)
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), 0)

func test_snowbourn_scout_places_progress_or_not() -> void:
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	var bridge := game.put_encounter("Necromancer's Pass", GameState.Zone.STAGING_AREA)
	assert_true(_asks_choice(_enter("Snowbourn Scout")))
	assert_eq(game.engine.pending.options, [road.id, bridge.id])
	assert_eq(game.answer([road.id]), "")
	assert_eq(bridge.progress, 0)
	assert_eq(road.progress, 1)

func test_snowbourn_scout_may_decline() -> void:
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	assert_true(_asks_choice(_enter("Snowbourn Scout")), "even with a single location")
	assert_eq(game.engine.pending.automatic, null)
	assert_eq(game.answer([]), "")
	assert_eq(road.progress, 0)

func test_son_of_arnor_may_leave_the_enemy_alone() -> void:
	var spider := game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	assert_true(_asks_choice(_enter("Son of Arnor")))
	assert_eq(game.engine.pending.automatic, null, "an enemy is not always welcome")
	game.answer([])
	assert_eq(spider.zone, GameState.Zone.STAGING_AREA)

func test_longbeard_orc_slayer_may_decline() -> void:
	var orcs := game.put_encounter("Dol Guldur Orcs", GameState.Zone.STAGING_AREA)
	_enter("Longbeard Orc Slayer")
	assert_true(_is_offered("Longbeard Orc Slayer"))
	game.answer("Pass")
	assert_eq(orcs.damage, 0)

func test_miner_of_the_iron_hills_may_keep_the_condition() -> void:
	var favor := game.create("The Favor of the Lady")
	game.engine.attach(favor, game.hero("Éowyn"), 0)
	assert_true(_asks_choice(_enter("Miner of the Iron Hills")))
	assert_eq(game.engine.pending.automatic, [], "the only Condition is a good one")
	assert_eq(LocalController.offered_card(game.engine.pending), -1, "nothing is shown")
	assert_eq(game.engine.submit(0, game.engine.pending.automatic, true), "")
	assert_eq(favor.zone, GameState.Zone.ATTACHED)

func test_miner_of_the_iron_hills_asks_when_a_condition_hurts() -> void:
	for harmful in ["Caught in a Web", "Dark Knowledge"]:
		before_each()
		var courage := game.create("Unexpected Courage")
		game.engine.attach(courage, game.hero("Beravor"), 0)
		var bad: CardState
		if harmful == "Dark Knowledge":
			bad = game.create(harmful)
			game.engine.attach(bad, game.hero("Éowyn"), 0)
		else:
			bad = game.put_encounter(harmful, GameState.Zone.SET_ASIDE)
			game.engine.attach(bad, game.hero("Éowyn"))
		var miner := _enter("Miner of the Iron Hills")
		assert_true(_asks_choice(miner), harmful)
		assert_eq(game.engine.pending.automatic, null, harmful)
		assert_eq(LocalController.offered_card(game.engine.pending), miner.id)
		assert_eq(game.engine.pending.options.size(), 2)
		assert_eq(game.answer([bad.id]), "")
		assert_ne(bad.zone, GameState.Zone.ATTACHED)
		assert_eq(courage.zone, GameState.Zone.ATTACHED)

func test_erebor_hammersmith_may_decline() -> void:
	var plate := game.create("Citadel Plate", GameState.Zone.DISCARD)
	var smith := game.create("Erebor Hammersmith")
	game.engine.add_resources(game.hero("Beravor"), 2)
	game.reopen_action_window()
	assert_eq(game.answer({"type": "play", "card": smith.id}), "")
	assert_true(_asks_choice(smith))
	assert_eq(game.engine.pending.automatic, [plate.id], "a single attachment leaves nothing to choose")
	game.answer([])
	assert_eq(plate.zone, GameState.Zone.DISCARD)

func test_aragorn_may_stay_exhausted() -> void:
	var aragorn := game.create("Aragorn", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(aragorn, 1)
	_commit([aragorn])
	assert_eq(game.engine.pending.options, ["Pass", "Use Aragorn"], "one question, with one way to decline")
	game.answer("Pass")
	assert_true(aragorn.exhausted)
	assert_eq(aragorn.resources, 1)

func test_theodred_gives_a_resource_or_not() -> void:
	for accept in [true, false]:
		before_each()
		var theodred := game.hero("Théodred")
		var before := theodred.resources
		_commit([theodred])
		assert_true(_asks_choice(theodred))
		game.answer([theodred.id] if accept else [])
		assert_eq(theodred.resources, before + (1 if accept else 0))

func test_northern_tracker_may_decline() -> void:
	var tracker := game.create("Northern Tracker", GameState.Zone.PLAY_AREA)
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	_commit([tracker])
	assert_true(_is_offered("Northern Tracker"))
	game.answer("Pass")
	assert_eq(road.progress, 0)

func test_lorien_guide_may_decline() -> void:
	var guide := game.create("Lórien Guide", GameState.Zone.PLAY_AREA)
	var road := game.put_encounter("Old Forest Road", GameState.Zone.ACTIVE_LOCATION)
	_commit([guide])
	assert_true(_is_offered("Lórien Guide"))
	game.answer("Pass")
	assert_eq(road.progress, 0)

func test_horn_of_gondor_may_decline() -> void:
	var beravor := game.hero("Beravor")
	var before := beravor.resources
	_horn(beravor)
	_kill_an_ally()
	_pass_windows()
	assert_eq(game.engine.pending.prompt, "Gléowine was destroyed. Add 1 resource to Beravor?")
	game.answer("Pass")
	assert_eq(beravor.resources, before)

func test_horn_of_gondor_ignores_an_ally_that_leaves_undestroyed_and_enemies() -> void:
	_horn(game.hero("Beravor"))
	game.engine.discard(game.create("Gléowine", GameState.Zone.PLAY_AREA))
	game.engine.destroy(game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA))
	_pass_windows()
	assert_false(_is_offered("Horn of Gondor"))

# With nothing to do the response is not offered, so nothing is asked
func test_a_response_that_would_do_nothing_is_not_offered() -> void:
	for ally in ["Snowbourn Scout", "Son of Arnor", "Longbeard Orc Slayer", "Miner of the Iron Hills"]:
		before_each()
		_enter(ally)
		assert_ne(game.pending_kind(), &"response", ally)
	before_each()
	game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	_enter("Longbeard Orc Slayer")
	assert_ne(game.pending_kind(), &"response", "no Orc among the enemies")
	for ally in ["Northern Tracker", "Lórien Guide"]:
		before_each()
		var card := game.create(ally, GameState.Zone.PLAY_AREA)
		game.advance_to_decision(&"commit")
		game.clear_encounter_area()
		_commit([card])
		assert_ne(game.pending_kind(), &"response", ally)

# ---------------------------------------------------------------- Entering play and being played

func test_an_ally_put_into_play_enters_but_is_not_played() -> void:
	var seen := _watch([&"entered_play", &"played"])
	_enter("Gléowine")
	assert_eq(seen, [&"entered_play"])

func test_an_ally_played_from_the_hand_enters_and_is_played() -> void:
	var seen := _watch([&"entered_play", &"played"])
	var ally := game.create("Gléowine")
	game.engine.add_resources(game.hero("Beravor"), 2)
	game.reopen_action_window()
	assert_eq(game.answer({"type": "play", "card": ally.id}), "")
	assert_eq(seen, [&"entered_play", &"played"])

func test_sneak_attack_still_lets_an_ally_respond_to_entering_play() -> void:
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	var scout := game.create("Snowbourn Scout")
	var sneak := game.create("Sneak Attack")
	game.engine.add_resources(game.hero("Théodred"), 1)
	game.reopen_action_window()
	assert_eq(game.answer({"type": "play", "card": sneak.id}), "")
	game.answer([scout.id])
	assert_eq(scout.zone, GameState.Zone.PLAY_AREA)
	game.answer([road.id])
	assert_eq(road.progress, 1)

func test_an_explored_location_is_announced() -> void:
	var seen := _watch([&"explored"])
	game.engine.add_progress(game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA), 9)
	_pass_windows()
	assert_eq(seen, [&"explored"])

# A card in play that reacts to everything, by the callable given to it. The script holds
# no state of the game: it is only for tests
class Probe extends CardScript:
	var on_any: Callable

	func on_trigger(engine: GameEngine, _card: CardState, trigger: StringName, context: Dictionary) -> void:
		on_any.call(engine, trigger, context)

func _forced(reaction: Callable) -> void:
	var probe := Probe.new()
	probe.on_any = reaction
	CardScripts._cache["Probe Test Card"] = probe
	var definition := CardData.new()
	definition.name = "Probe Test Card"
	definition.type = "Location"
	game.engine.create_card(definition, -1, GameState.Zone.STAGING_AREA)

# The triggers among `names`, in the order they happen
func _watch(names: Array) -> Array:
	var seen := []
	_forced(func(_engine: GameEngine, trigger: StringName, _context: Dictionary):
		if trigger in names:
			seen.append(trigger))
	return seen

# ---------------------------------------------------------------- The window

func test_forced_effects_come_before_responses() -> void:
	var aragorn := game.create("Aragorn", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(aragorn, 1)
	_forced(func(engine: GameEngine, trigger: StringName, context: Dictionary):
		if trigger == &"committed" and context["card"] == aragorn:
			engine.add_resources(aragorn, -1))
	_commit([aragorn])
	assert_eq(aragorn.resources, 0)
	assert_false(_is_offered("Aragorn"), "the forced effect took the resource first")

func test_the_window_goes_round_until_everyone_passes_in_a_row() -> void:
	_two_players()
	var mine := game.hero("Beravor")
	var theirs := game.card_named("Legolas", GameState.Zone.PLAY_AREA, 1)
	var before := [mine.resources, theirs.resources]
	_horn(mine)
	_horn(mine)
	_horn(theirs)
	_kill_an_ally()
	_pass_windows()
	assert_eq(game.engine.pending.player, 0, "the first player goes first")
	game.answer("Pass")
	assert_eq(game.engine.pending.player, 1)
	game.answer("Use Horn of Gondor")
	assert_true(_is_offered("Horn of Gondor"))
	assert_eq(game.engine.pending.player, 0, "someone responded: whoever passed is asked again")
	assert_eq(game.engine.pending.options.size(), 3)
	game.answer("Use Horn of Gondor")
	assert_eq(game.engine.pending.player, 0, "the other player has nothing left and is not asked")
	assert_eq(game.engine.pending.options.size(), 2, "each card responds once")
	game.answer("Pass")
	assert_ne(game.pending_kind(), &"response")
	assert_eq([mine.resources, theirs.resources], [before[0] + 1, before[1] + 1])

func test_players_take_one_response_at_a_time() -> void:
	_two_players()
	var theirs := game.card_named("Legolas", GameState.Zone.PLAY_AREA, 1)
	for host: CardState in [game.hero("Beravor"), game.hero("Beravor"), theirs, theirs]:
		_horn(host)
	_kill_an_ally()
	_pass_windows()
	var asked := []
	while game.pending_kind() == &"response" and asked.size() < 10:
		asked.append(game.engine.pending.player)
		game.answer(game.engine.pending.options[1])
	assert_eq(asked, [0, 1, 0, 1])

func test_the_window_starts_with_the_first_player() -> void:
	_two_players()
	game.state.first_player = 1
	_horn(game.hero("Beravor"))
	_horn(game.card_named("Legolas", GameState.Zone.PLAY_AREA, 1))
	_kill_an_ally()
	_pass_windows()
	assert_eq(game.engine.pending.player, 1)
	game.answer("Pass")
	assert_eq(game.engine.pending.player, 0)

func test_a_card_responds_again_to_the_next_trigger() -> void:
	var beravor := game.hero("Beravor")
	var before := beravor.resources
	_horn(beravor)
	_kill_an_ally()
	_kill_an_ally()
	_pass_windows()
	game.answer("Use Horn of Gondor")
	assert_true(_is_offered("Horn of Gondor"), "the second death is another trigger")
	game.answer("Use Horn of Gondor")
	assert_ne(game.pending_kind(), &"response")
	assert_eq(beravor.resources, before + 2)

func test_cancelling_closes_the_window_for_everyone() -> void:
	_two_players()
	var eowyn := game.hero("Éowyn")
	game.engine.add_resources(eowyn, 5)
	game.engine.add_resources(game.create("Eleanor", GameState.Zone.PLAY_AREA, 1), 5)
	game.create("A Test of Will")
	game.create("A Test of Will")
	game.advance_to_decision(&"commit")
	game.stack_encounter("Driven by Shadow")
	assert_true(game.advance_to_decision(&"response"))
	assert_eq(game.engine.pending.player, 0)
	game.answer("Pass")
	assert_eq(game.engine.pending.player, 1)
	game.answer("Use Eleanor")
	assert_ne(game.pending_kind(), &"response", "nothing left to cancel, though the first player still could")

func test_the_question_does_not_name_a_face_down_shadow_card() -> void:
	game.engine.attach(game.create("Dark Knowledge"), game.hero("Beravor"), 0)
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	game.put_encounter("King Spider", GameState.Zone.ENGAGED, 0)
	assert_true(game.advance_to_decision(&"response"))
	assert_eq(game.engine.pending.prompt, "A shadow card was dealt to King Spider. Use Dark Knowledge?")

# ---------------------------------------------------------------- Taken by the table

func _horn_question() -> Decision:
	_horn(game.hero("Beravor"))
	_kill_an_ally()
	_pass_windows()
	return game.engine.pending

func test_the_table_takes_what_only_helps_except_under_full_control() -> void:
	var question := _horn_question()
	assert_eq(question.automatic, "Use Horn of Gondor")
	assert_true(LocalController.takes_by_itself(question))
	LocalController.full_control = true
	assert_false(LocalController.takes_by_itself(question))
	LocalController.full_control = false

func test_only_the_cards_that_just_help_are_automatic() -> void:
	var automatic := []
	for definition in CardDatabase.cards:
		var script := CardScripts.for_card(definition)
		if script != null and script.only_helps(null, null, {}):
			automatic.append(definition.name)
	automatic.sort()
	assert_eq(automatic, ["Blade of Gondolin", "Brok Ironfist", "Erebor Hammersmith", "Glóin",
		"Gondorian Spearman", "Horn of Gondor", "Legolas", "Longbeard Orc Slayer", "Lórien Guide", "Northern Tracker", "Théodred"])

# With another response the player may not want, the free one goes first and the question
# left is only about the other
class Doubtful extends CardScript:
	func responds_to(_engine: GameEngine, _card: CardState, trigger: StringName, _context: Dictionary) -> bool:
		return trigger == &"destroyed"

func test_the_free_response_goes_before_the_question() -> void:
	CardScripts._cache["Doubtful Test Card"] = Doubtful.new()
	var definition := CardData.new()
	definition.name = "Doubtful Test Card"
	definition.type = "Ally"
	definition.hit_points = 1
	game.engine.create_card(definition, 0, GameState.Zone.PLAY_AREA)
	var question := _horn_question()
	assert_eq(question.options.size(), 3)
	assert_eq(question.automatic, "Use Horn of Gondor")
	game.engine.submit(0, question.automatic, true)
	assert_eq(game.engine.pending.options, ["Pass", "Use Doubtful Test Card"])
	assert_eq(game.engine.pending.automatic, null)

func test_a_response_with_a_choice_is_the_players() -> void:
	var theodred := game.hero("Théodred")
	_commit([theodred, game.hero("Beravor")])
	assert_true(_asks_choice(theodred))
	assert_eq(game.engine.pending.automatic, null)

func test_a_single_target_that_only_helps_is_taken_and_undo_skips_it() -> void:
	var theodred := game.hero("Théodred")
	var before := theodred.resources
	_commit([theodred])
	var question := game.engine.pending
	assert_true(LocalController.takes_by_itself(question))
	assert_eq(game.engine.submit(0, question.automatic, true), "")
	assert_true(game.engine.history[-1].get("only_helps", false))
	assert_eq(theodred.resources, before + 1)

# Declining a card in the hand leaves it there, unpaid
func test_strength_of_will_may_stay_in_the_hand() -> void:
	var strength := game.create("Strength of Will")
	game.advance_to_decision(&"commit")
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"travel")
	game.answer([road.id])
	assert_true(game.advance_until(func(): return _asks_choice(strength)))
	assert_true(game.engine.pending.declines_response())
	game.answer([])
	assert_eq(strength.zone, GameState.Zone.HAND)
	assert_eq(road.progress, 0)
	assert_false(_asks_choice(strength), "asked once")

func test_a_choice_that_can_be_declined_says_so_on_the_button() -> void:
	game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	_enter("Snowbourn Scout")
	assert_eq(LocalController._main_button_text(game.engine.pending), "DON'T USE")

# The cards that can respond are clicked where they are, every copy in the hand included
func test_each_card_that_can_respond_has_its_answer() -> void:
	var first := game.create("A Test of Will")
	var second := game.create("A Test of Will")
	var other := game.create("Unexpected Courage")
	game.engine.add_resources(game.hero("Éowyn"), 3)
	game.stack_encounter("The Necromancer's Reach")
	assert_true(game.advance_to_decision(&"response"))
	var question := game.engine.pending
	var uses := LocalController.responses(question, game.state)
	assert_eq(uses.get(first.id), "Play A Test of Will")
	assert_eq(uses.get(second.id), "Play A Test of Will")
	assert_false(uses.has(other.id))
	assert_eq(question.prompt, "The Necromancer's Reach was revealed. Play A Test of Will?")
	assert_eq(LocalController.offered_card(question), -1, "what is held up is the treachery")

func test_a_response_that_asks_for_a_target_is_held_up() -> void:
	game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	var scout := _enter("Snowbourn Scout")
	assert_true(LocalController.responses(game.engine.pending, game.state).is_empty())
	assert_eq(LocalController.offered_card(game.engine.pending), scout.id)

func test_undo_skips_a_response_the_table_took() -> void:
	_horn(game.hero("Beravor"))
	_kill_an_ally()
	var before := game.engine.history.size()
	assert_eq(game.answer(PASS), "")
	assert_eq(game.engine.submit(0, game.engine.pending.automatic, true), "")
	assert_true(game.engine.history[-1]["auto"])
	assert_true(game.engine.history[-1]["only_helps"])
	assert_eq(game.engine.undo_point(0), before, "back to what the player chose")

func test_other_automatic_answers_are_not_marked_as_helping() -> void:
	_horn_question()
	assert_eq(game.engine.submit(0, "Pass", true), "")
	assert_false(game.engine.history[-1].has("only_helps"), "the audit catches it")

# ---------------------------------------------------------------- Bot

func _bot_answer() -> Variant:
	return BotPlayer.new(game.engine, 0).answer(game.engine.pending)

func test_the_bot_takes_an_enemy_with_son_of_arnor_only_when_it_can_face_it() -> void:
	game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	_enter("Son of Arnor")
	assert_eq(_bot_answer().size(), 1)
	game.put_encounter("King Spider", GameState.Zone.ENGAGED, 0)
	assert_eq(_bot_answer(), [], "already busy with an enemy")
	before_each()
	game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	_enter("Son of Arnor")
	for card in game.state.characters(0):
		game.engine.exhaust(card)
	assert_eq(_bot_answer(), [], "no one ready to defend")

func test_the_bot_keeps_its_own_conditions() -> void:
	game.engine.attach(game.create("The Favor of the Lady"), game.hero("Éowyn"), 0)
	_enter("Miner of the Iron Hills")
	assert_eq(_bot_answer(), [])
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	_empty_table()
	game.engine.attach(game.create("The Favor of the Lady"), game.hero("Éowyn"), 0)
	var web := game.put_encounter("Caught in a Web", GameState.Zone.SET_ASIDE)
	game.engine.attach(web, game.hero("Beravor"))
	_enter("Miner of the Iron Hills")
	assert_eq(_bot_answer(), [web.id])
