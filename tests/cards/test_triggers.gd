extends TestCase

# GameEngine.trigger(): forced reactions of cards in play, and responses from the
# hand or from cards in play, at the moments the engine announces

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func test_gloin_turns_damage_into_resources() -> void:
	var gloin := game.create("Glóin", GameState.Zone.PLAY_AREA)
	game.engine.deal_damage(gloin, 2)
	game.answer({"type": "pass"})
	assert_eq(game.pending_kind(), &"response")
	assert_true("Use Glóin" in game.engine.pending.options)
	game.answer("Use Glóin")
	assert_eq(gloin.resources, 2)

func test_gloin_may_decline() -> void:
	var gloin := game.create("Glóin", GameState.Zone.PLAY_AREA)
	game.engine.deal_damage(gloin, 1)
	game.answer({"type": "pass"})
	game.answer("Pass")
	assert_eq(gloin.resources, 0)

func test_damage_with_no_responder_asks_nothing() -> void:
	game.engine.deal_damage(game.hero("Beravor"), 1)
	game.answer({"type": "pass"})
	assert_ne(game.pending_kind(), &"response")

func test_committed_thalin_damages_each_revealed_enemy() -> void:
	var thalin := game.create("Thalin", GameState.Zone.PLAY_AREA)
	var spider := game.stack_encounter("Forest Spider")
	game.answer({"type": "pass"})
	game.advance_to_decision(&"commit")
	game.answer([thalin.id])
	game.advance_until(func(): return spider.zone == GameState.Zone.STAGING_AREA)
	assert_eq(spider.damage, 1)

func test_thalin_does_nothing_when_not_committed() -> void:
	game.create("Thalin", GameState.Zone.PLAY_AREA)
	var spider := game.stack_encounter("Forest Spider")
	game.answer({"type": "pass"})
	game.advance_to_decision(&"commit")
	game.answer([])
	game.advance_until(func(): return spider.zone == GameState.Zone.STAGING_AREA)
	assert_eq(spider.damage, 0)

func test_strength_of_will_places_progress_after_travel() -> void:
	var strength := game.create("Strength of Will")
	game.engine.add_resources(game.hero("Éowyn"), 2)
	game.advance_to_decision(&"commit")
	var gate := game.put_encounter("Forest Gate", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"travel")
	game.answer([gate.id])
	game.answer("Draw 2 cards")
	assert_eq(game.pending_kind(), &"exhaust")
	assert_eq(strength.zone, GameState.Zone.HAND, "not played until a character is chosen")
	game.answer([game.hero("Éowyn").id])
	assert_true(game.hero("Éowyn").exhausted)
	assert_eq(gate.progress, 2)
	assert_eq(strength.zone, GameState.Zone.DISCARD)

# The window to cancel "when revealed" opens only for cards whose script has that effect
func test_when_revealed_window_follows_the_script() -> void:
	for definition in CardDatabase.cards:
		if definition.encounter_set == "" or definition.type == "Quest" or CardScripts.for_card(definition) == null:
			continue
		assert_eq(CardScripts.overrides(definition, &"when_revealed"), definition.text.contains("When Revealed"), definition.name)
