extends TestCase

# Black Forest Bats, Dwarven Tomb, Erebor Hammersmith, Henamarth Riversong, Mountains
# of Mirkwood, Necromancer's Pass and Wandering Took

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func _play(card: CardState) -> String:
	game.reopen_action_window()
	return game.answer({"type": "play", "card": card.id})

func _can_play(card: CardState) -> bool:
	return game.engine.can_play(0, card)

func _action(card: CardState, player: int, action: String) -> Dictionary:
	return {"type": "activate", "card": card.id, "action": action}

func _names(cards: Array) -> Array:
	return cards.map(func(c: CardState): return c.definition.name)

func _hand_size(player: int = 0) -> int:
	return game.state.zone(GameState.Zone.HAND, player).size()

# Two players in the planning phase, with nothing that attacks or reveals effects
func _two_players() -> void:
	game = GameFixture.multi(2)
	game.advance_until(func(): return game.state.phase == GameState.Phase.PLANNING and game.engine.pending_for(1) != null)
	game.quiet_encounter_deck()

# ---------------------------------------------------------------- Dwarven Tomb

func test_dwarven_tomb_returns_a_spirit_card_from_your_discard_pile() -> void:
	var tomb := game.create("Dwarven Tomb")
	var will := game.create("A Test of Will", GameState.Zone.DISCARD)
	var stroke := game.create("Hasty Stroke", GameState.Zone.DISCARD)
	var sneak := game.create("Sneak Attack", GameState.Zone.DISCARD)
	var spirit := game.hero("Éowyn")
	game.engine.add_resources(spirit, 1)
	var before := spirit.resources
	assert_eq(_play(tomb), "")
	assert_eq(game.pending_kind(), &"return_to_hand")
	assert_true(will.id in game.engine.pending.options and stroke.id in game.engine.pending.options)
	assert_false(sneak.id in game.engine.pending.options, "not a spirit card")
	game.answer([stroke.id])
	assert_eq(stroke.zone, GameState.Zone.HAND)
	assert_eq(will.zone, GameState.Zone.DISCARD)
	assert_eq(tomb.zone, GameState.Zone.DISCARD)
	assert_eq(spirit.resources, before - 1)

func test_dwarven_tomb_needs_a_spirit_card_in_the_discard_pile() -> void:
	var tomb := game.create("Dwarven Tomb")
	game.engine.add_resources(game.hero("Éowyn"), 1)
	game.create("Sneak Attack", GameState.Zone.DISCARD)
	assert_false(_can_play(tomb))
	game.create("Hasty Stroke", GameState.Zone.DISCARD)
	assert_true(_can_play(tomb))

# "When resolving effects that move cards from a player's discard pile to his hand or
# deck, hero cards in the discard pile are ignored" (rules, page 20)
func test_dead_heroes_go_back_to_neither_hand_nor_deck() -> void:
	var eleanor := game.create("Eleanor", GameState.Zone.DISCARD)
	game.engine.add_resources(game.hero("Éowyn"), 5)
	var tomb := game.create("Dwarven Tomb")
	var west := game.create("Will of the West")
	assert_false(_can_play(tomb), "the only spirit card there is a hero")
	assert_false(_can_play(west))
	var stroke := game.create("Hasty Stroke", GameState.Zone.DISCARD)
	assert_eq(_play(west), "")
	assert_eq(stroke.zone, GameState.Zone.DECK)
	assert_eq(eleanor.zone, GameState.Zone.DISCARD)
	assert_eq(west.zone, GameState.Zone.REMOVED)

# ---------------------------------------------------------------- Erebor Hammersmith

func test_erebor_hammersmith_returns_the_topmost_attachment() -> void:
	var hammersmith := game.create("Erebor Hammersmith")
	var below := game.create("Unexpected Courage")
	var above := game.create("Citadel Plate")
	var event := game.create("Hasty Stroke")
	for card: CardState in [below, above, event]:
		game.engine.discard(card)
	game.engine.add_resources(game.hero("Beravor"), 2)
	assert_eq(_play(hammersmith), "")
	assert_eq(game.engine.pending.options, [above.id], "the event above it is skipped")
	game.answer([above.id])
	assert_eq(hammersmith.zone, GameState.Zone.PLAY_AREA)
	assert_eq(above.zone, GameState.Zone.HAND)
	assert_eq(below.zone, GameState.Zone.DISCARD)

func test_erebor_hammersmith_does_nothing_when_put_into_play() -> void:
	var hammersmith := game.create("Erebor Hammersmith")
	var plate := game.create("Citadel Plate", GameState.Zone.DISCARD)
	var sneak := game.create("Sneak Attack")
	game.engine.add_resources(game.hero("Théodred"), 1)
	assert_eq(_play(sneak), "")
	if game.pending_kind() == &"sneak_attack":
		game.answer([hammersmith.id])
	assert_eq(hammersmith.zone, GameState.Zone.PLAY_AREA)
	assert_ne(game.pending_kind(), &"response", "put into play is not played")
	assert_eq(plate.zone, GameState.Zone.DISCARD)

func test_erebor_hammersmith_may_help_another_player() -> void:
	_two_players()
	var hammersmith := game.create("Erebor Hammersmith")
	game.create("Citadel Plate", GameState.Zone.DISCARD, 0)
	var theirs := game.create("Dwarven Axe", GameState.Zone.DISCARD, 1)
	game.engine.add_resources(game.hero("Beravor"), 2)
	assert_eq(_play(hammersmith), "")
	assert_eq(game.pending_kind(), &"return_attachment")
	assert_eq(game.engine.pending.options.size(), 2, "the top one of each player")
	game.answer([theirs.id])
	assert_eq(theirs.zone, GameState.Zone.HAND)
	assert_eq(theirs.controller, 1, "to its owner's hand")

# ---------------------------------------------------------------- Henamarth Riversong

func test_henamarth_looks_at_the_top_encounter_card() -> void:
	var henamarth := game.create("Henamarth Riversong", GameState.Zone.PLAY_AREA)
	var top := game.stack_encounter("Old Forest Road")
	var deck := game.state.zone(GameState.Zone.ENCOUNTER_DECK).duplicate()
	game.reopen_action_window()
	assert_eq(game.answer(_action(henamarth, 0, "look")), "")
	assert_true(henamarth.exhausted)
	var peeks := game.events_of(&"encounter_peeked")
	assert_eq(peeks.size(), 1)
	assert_eq(peeks[0]["card"], top.id)
	assert_eq(peeks[0]["player"], 0)
	assert_eq(game.state.zone(GameState.Zone.ENCOUNTER_DECK), deck, "the deck stays as it was")
	assert_false(_action(henamarth, 0, "look") in game.engine.pending.options, "he is exhausted")

func test_henamarth_needs_a_card_to_look_at() -> void:
	var henamarth := game.create("Henamarth Riversong", GameState.Zone.PLAY_AREA)
	assert_true(_action(henamarth, 0, "look") in game.engine.legal_actions(0))
	for card in game.state.zone_cards(GameState.Zone.ENCOUNTER_DECK):
		game.engine.discard(card)
	assert_false(_action(henamarth, 0, "look") in game.engine.legal_actions(0))

# ---------------------------------------------------------------- Wandering Took

func test_wandering_took_changes_hands_and_moves_threat() -> void:
	_two_players()
	var took := game.create("Wandering Took", GameState.Zone.PLAY_AREA)
	var preservation := game.create("Self Preservation")
	game.engine.attach(preservation, took, 0)
	took.damage = 1
	var threat := game.state.players.map(func(p: PlayerState): return p.threat)
	game.reopen_action_window()
	assert_eq(game.answer(_action(took, 0, "give")), "")
	assert_eq(took.controller, 1)
	assert_true(took in game.state.characters(1))
	assert_eq(took.damage, 1, "he changes hands as he is")
	assert_eq(game.state.players[0].threat, threat[0] - 3)
	assert_eq(game.state.players[1].threat, threat[1] + 3)
	assert_eq(preservation.zone, GameState.Zone.ATTACHED)
	assert_eq(preservation.controller, 1, "attachments change control with the character")
	assert_true(_action(preservation, 1, "heal") in game.engine.legal_actions(1))
	assert_false(_action(preservation, 0, "heal") in game.engine.legal_actions(0))

func test_wandering_took_is_limited_to_once_per_round_whoever_has_him() -> void:
	_two_players()
	var took := game.create("Wandering Took", GameState.Zone.PLAY_AREA)
	game.reopen_action_window()
	game.answer(_action(took, 0, "give"))
	assert_false(_action(took, 1, "give") in game.engine.legal_actions(1))
	assert_true(game.advance_to_phase(GameState.Phase.PLANNING, game.state.round_number + 1))
	assert_true(_action(took, 1, "give") in game.engine.legal_actions(1), "the limit resets with the round")
	assert_false(_action(took, 0, "give") in game.engine.legal_actions(0))

func test_wandering_took_goes_to_his_owners_discard_pile() -> void:
	_two_players()
	var took := game.create("Wandering Took", GameState.Zone.PLAY_AREA)
	game.engine.give_control(took, 1)
	game.engine.destroy(took)
	assert_true(took.id in game.state.zone(GameState.Zone.DISCARD, 0))

func test_wandering_took_stays_put_alone() -> void:
	var took := game.create("Wandering Took", GameState.Zone.PLAY_AREA)
	assert_false(_action(took, 0, "give") in game.engine.legal_actions(0))

# "Players always assume control of attachments that have been played on their
# characters" (rules, page 25)
func test_an_attachment_played_on_another_players_hero_is_theirs() -> void:
	_two_players()
	var steward := game.create("Steward of Gondor")
	var theirs: CardState = game.state.heroes(1)[0]
	game.engine.add_resources(game.hero("Théodred"), 2)
	assert_eq(_play(steward), "")
	assert_eq(game.answer([theirs.id]), "")
	assert_eq(steward.attached_to, theirs.id)
	assert_eq(steward.controller, 1)
	assert_true(_action(steward, 1, "resources") in game.engine.legal_actions(1))
	assert_false(_action(steward, 0, "resources") in game.engine.legal_actions(0))
	game.engine.discard(steward)
	assert_true(steward.id in game.state.zone(GameState.Zone.DISCARD, 0), "and goes back to its owner")

# ---------------------------------------------------------------- Black Forest Bats

func test_black_forest_bats_remove_a_character_from_the_quest() -> void:
	game.stack_encounter("Black Forest Bats")
	game.advance_to_decision(&"commit")
	var eowyn := game.hero("Éowyn")
	var beravor := game.hero("Beravor")
	game.answer([eowyn.id, beravor.id])
	assert_true(game.advance_to_decision(&"remove_from_quest"))
	assert_eq(game.engine.pending.options.size(), 2)
	game.answer([eowyn.id])
	assert_false(eowyn.committed)
	assert_true(eowyn.exhausted, "the chosen character does not ready")
	assert_true(beravor.committed)
	assert_eq(game.engine.committed_willpower(), game.engine.stat(beravor, &"willpower"))

func test_black_forest_bats_ask_each_player_with_someone_on_the_quest() -> void:
	_two_players()
	game.stack_encounter("Black Forest Bats")
	assert_true(game.advance_to_decision(&"commit"))
	var mine := game.state.heroes(0).filter(func(c: CardState): return c.definition.name != "Théodred")
	assert_eq(game.engine.submit(0, mine.map(func(c: CardState): return c.id)), "")
	assert_eq(game.engine.submit(1, []), "")
	assert_true(game.advance_to_decision(&"remove_from_quest"))
	assert_eq(game.engine.pending.player, 0)
	game.answer([mine[0].id])
	assert_ne(game.pending_kind(), &"remove_from_quest", "the other player has no one to remove")
	assert_true(mine[1].committed)

# ---------------------------------------------------------------- Mountains of Mirkwood

func test_mountains_of_mirkwood_reveal_a_card_to_travel_there() -> void:
	var mountains := _location_in_staging("Mountains of Mirkwood")
	var next := game.stack_encounter("Old Forest Road")
	assert_true(game.advance_to_decision(&"travel"))
	game.answer([mountains.id])
	assert_eq(next.zone, GameState.Zone.STAGING_AREA)
	assert_eq(mountains.zone, GameState.Zone.ACTIVE_LOCATION)

# The encounter deck resets only during the quest phase, so the cost can't be paid
func test_mountains_of_mirkwood_cant_be_reached_with_no_card_to_reveal() -> void:
	var mountains := _location_in_staging("Mountains of Mirkwood")
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	assert_true(game.advance_to_decision(&"travel"))
	for card in game.state.zone_cards(GameState.Zone.ENCOUNTER_DECK):
		game.engine.discard(card)
	var script := game.engine.script_of(mountains)
	assert_false(script.can_travel(game.engine, mountains))
	game.engine.quest.reveal_encounter_card()
	assert_eq(game.state.zone(GameState.Zone.ENCOUNTER_DECK).size(), 0)
	assert_eq(road.zone, GameState.Zone.STAGING_AREA)

func test_exploring_mountains_of_mirkwood_searches_the_top_five_cards() -> void:
	var mountains := game.put_encounter("Mountains of Mirkwood", GameState.Zone.STAGING_AREA)
	var top := game.state.zone(GameState.Zone.DECK, 0).slice(0, 5)
	var size := game.state.zone(GameState.Zone.DECK, 0).size()
	var hand := _hand_size()
	_explore(mountains)
	assert_eq(game.pending_kind(), &"search_deck")
	assert_eq(game.engine.pending.options, Array(top))
	assert_eq(game.engine.pending.min_count, 0, "each player may search")
	game.answer([top[2]])
	assert_eq(game.state.card(top[2]).zone, GameState.Zone.HAND)
	assert_eq(_hand_size(), hand + 1)
	assert_eq(game.state.zone(GameState.Zone.DECK, 0).size(), size - 1)

func test_mountains_of_mirkwood_that_leave_play_unexplored_search_nothing() -> void:
	var mountains := game.put_encounter("Mountains of Mirkwood", GameState.Zone.STAGING_AREA)
	game.engine.discard(mountains)
	game.engine.run()
	assert_ne(game.pending_kind(), &"search_deck")

func _explore(location: CardState) -> void:
	var track = game.engine._track_of(game.engine.pending)
	track.pending = null
	game.engine.later(func(): game.engine.add_progress(location, 9))
	game.engine.run()

# ---------------------------------------------------------------- Necromancer's Pass

func test_necromancers_pass_discards_two_cards_at_random() -> void:
	var pass_ := _location_in_staging("Necromancer's Pass")
	assert_true(game.advance_to_decision(&"travel"))
	var hand := _hand_size()
	var discard := game.state.zone(GameState.Zone.DISCARD, 0).size()
	game.answer([pass_.id])
	assert_eq(pass_.zone, GameState.Zone.ACTIVE_LOCATION)
	assert_eq(_hand_size(), hand - 2)
	assert_eq(game.state.zone(GameState.Zone.DISCARD, 0).size(), discard + 2)

func test_necromancers_pass_needs_two_cards_in_the_first_players_hand() -> void:
	var pass_ := _location_in_staging("Necromancer's Pass")
	var script := game.engine.script_of(pass_)
	while _hand_size() > 2:
		game.engine.discard(game.state.zone_cards(GameState.Zone.HAND, 0)[0])
	assert_true(script.can_travel(game.engine, pass_))
	game.engine.discard(game.state.zone_cards(GameState.Zone.HAND, 0)[0])
	assert_false(script.can_travel(game.engine, pass_))

# Puts the location in the staging area once the quest is resolved, so nothing explores it first
func _location_in_staging(card_name: String) -> CardState:
	game.advance_to_decision(&"commit")
	return game.put_encounter(card_name, GameState.Zone.STAGING_AREA)

# ---------------------------------------------------------------- Limits

func test_protector_of_lorien_is_limited_to_three_times_per_phase() -> void:
	var protector := game.create("Protector of Lórien")
	game.engine.attach(protector, game.hero("Beravor"), 0)
	for i in 5:
		game.create("Hasty Stroke")
	game.reopen_action_window()
	for i in 3:
		assert_eq(game.answer(_action(protector, 0, "defense")), "")
		game.answer([game.engine.pending.options[0]])
	assert_false(_action(protector, 0, "defense") in game.engine.legal_actions(0))
	assert_false(_action(protector, 0, "willpower") in game.engine.legal_actions(0), "both share the limit")
	game.advance_to_phase(GameState.Phase.QUEST)
	assert_true(_action(protector, 0, "defense") in game.engine.legal_actions(0), "the limit resets with the phase")

func test_beorn_rages_once_per_round() -> void:
	var beorn := game.create("Beorn", GameState.Zone.PLAY_AREA)
	game.reopen_action_window()
	assert_eq(game.answer(_action(beorn, 0, "rage")), "")
	assert_false(_action(beorn, 0, "rage") in game.engine.legal_actions(0))
