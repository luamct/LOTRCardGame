extends TestCase

# Responses to moments of the game: a treachery revealed, a defender declared, an
# enemy destroyed by an attack, a card leaving play

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func test_eleanor_cancels_a_treachery_and_reveals_the_next_card() -> void:
	var eleanor := game.create("Eleanor", GameState.Zone.PLAY_AREA)
	var gate := game.stack_encounter("Forest Gate")
	var driven := game.stack_encounter("Driven by Shadow")
	game.advance_to_decision(&"commit")
	game.answer([])
	game.advance_to_decision(&"response")
	assert_true("Use Eleanor" in game.engine.pending.options)
	game.answer("Use Eleanor")
	assert_true(eleanor.exhausted)
	assert_eq(driven.zone, GameState.Zone.ENCOUNTER_DISCARD)
	assert_eq(gate.zone, GameState.Zone.STAGING_AREA)
	assert_eq(game.events_of(&"modifier_added").size(), 0)

func test_exhausted_eleanor_does_not_respond() -> void:
	var eleanor := game.create("Eleanor", GameState.Zone.PLAY_AREA)
	game.engine.exhaust(eleanor)
	game.stack_encounter("Driven by Shadow")
	game.advance_to_decision(&"commit")
	game.answer([])
	game.advance_until(func(): return game.state.phase != GameState.Phase.QUEST or game.pending_kind() == &"response")
	if game.pending_kind() == &"response":
		assert_false("Use Eleanor" in game.engine.pending.options)

func test_legolas_places_progress_when_his_attack_destroys_an_enemy() -> void:
	var legolas := game.create("Legolas", GameState.Zone.PLAY_AREA)
	var enemy := game.setup_attack("East Bight Patrol")
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"attack_target")
	game.answer([enemy.id])
	var quest := game.state.current_quest()
	var progress := quest.progress
	game.answer([legolas.id])
	assert_eq(enemy.zone, GameState.Zone.ENCOUNTER_DISCARD)
	assert_eq(game.pending_kind(), &"response")
	game.answer("Use Legolas")
	assert_eq(quest.progress, progress + 2)

func test_legolas_does_nothing_when_others_destroy_the_enemy() -> void:
	game.create("Legolas", GameState.Zone.PLAY_AREA)
	var enemy := game.setup_attack("East Bight Patrol")
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"attack_target")
	game.answer([enemy.id])
	game.answer([game.hero("Théodred").id, game.hero("Éowyn").id])
	assert_eq(enemy.zone, GameState.Zone.ENCOUNTER_DISCARD)
	assert_ne(game.pending_kind(), &"response")

func test_swift_strike_damages_the_attacker_after_a_defender_is_declared() -> void:
	var legolas := game.create("Legolas", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(legolas, 2)
	var strike := game.create("Swift Strike")
	var spider := game.setup_attack("Forest Spider")
	game.answer([game.hero("Beravor").id])
	assert_eq(game.pending_kind(), &"response")
	game.answer("Play Swift Strike")
	assert_eq(spider.damage, 2)
	assert_eq(legolas.resources, 0)
	assert_eq(strike.zone, GameState.Zone.DISCARD)

func test_valiant_sacrifice_draws_two_when_an_ally_leaves_play() -> void:
	var ally := game.create("Snowbourn Scout", GameState.Zone.PLAY_AREA)
	game.create("Valiant Sacrifice")
	game.engine.add_resources(game.hero("Théodred"), 1)
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	game.engine.deal_damage(ally, 9)
	game.answer({"type": "pass"})
	assert_eq(game.pending_kind(), &"response")
	game.answer("Play Valiant Sacrifice")
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand - 1 + 2)

func test_brok_enters_play_for_free_when_a_dwarf_hero_leaves() -> void:
	var gloin := game.create("Glóin", GameState.Zone.PLAY_AREA)
	var brok := game.create("Brok Ironfist")
	var resources := game.hero("Théodred").resources
	game.engine.deal_damage(gloin, 9)
	game.answer({"type": "pass"})
	assert_eq(game.pending_kind(), &"response")
	assert_true("Put Brok Ironfist into play" in game.engine.pending.options)
	game.answer("Put Brok Ironfist into play")
	assert_eq(brok.zone, GameState.Zone.PLAY_AREA)
	assert_eq(game.hero("Théodred").resources, resources)

func test_brok_ignores_heroes_that_are_not_dwarves() -> void:
	game.create("Brok Ironfist")
	game.engine.deal_damage(game.hero("Beravor"), 9)
	game.answer({"type": "pass"})
	if game.pending_kind() == &"response":
		assert_false("Put Brok Ironfist into play" in game.engine.pending.options)

# Cancelling takes away the "when revealed" text only: Doomed and Surge still happen, and
# the cost stays paid
func test_cancelling_leaves_the_keywords_alone() -> void:
	var bats := game.stack_encounter("Black Forest Bats")
	bats.definition = bats.definition.duplicate()
	bats.definition.keywords = {"doomed": 2, "surge": true}
	var next := game.state.card(game.state.zone(GameState.Zone.ENCOUNTER_DECK)[1])
	game.create("A Test of Will")
	var eowyn := game.hero("Éowyn")
	game.engine.add_resources(eowyn, 1)
	var resources := eowyn.resources
	var threat := game.state.players[0].threat
	game.advance_to_decision(&"commit")
	game.answer([eowyn.id])
	assert_true(game.advance_to_decision(&"response"))
	game.answer("Play A Test of Will")
	assert_true(eowyn.committed, "the effect was cancelled")
	assert_eq(game.state.players[0].threat, threat + 2)
	assert_eq(next.zone, GameState.Zone.STAGING_AREA)
	assert_not_null(game.card_named("A Test of Will", GameState.Zone.DISCARD, 0))
	assert_eq(eowyn.resources, resources - 1)
