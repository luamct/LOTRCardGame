extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func test_heroes_and_starting_threat() -> void:
	var heroes := game.state.heroes(0)
	assert_eq(heroes.size(), 3)
	var expected := 0
	for hero in heroes:
		expected += hero.definition.threat_cost
	assert_eq(game.state.players[0].threat, expected)

func test_starting_hand_and_deck() -> void:
	var hand := game.state.zone(GameState.Zone.HAND, 0)
	var deck := game.state.zone(GameState.Zone.DECK, 0)
	# One card was drawn in the first resource phase, before the planning decision
	assert_eq(hand.size(), GameEngine.STARTING_HAND_SIZE + 1)
	assert_eq(hand.size() + deck.size(), 50)

func test_quest_setup_moves_cards_out_of_the_encounter_deck() -> void:
	var staging := game.state.zone_cards(GameState.Zone.STAGING_AREA)
	assert_eq(staging.map(func(c): return c.definition.name), ["Forest Spider", "Old Forest Road"])
	var encounter := game.state.zone(GameState.Zone.ENCOUNTER_DECK)
	assert_eq(encounter.size(), 36 - 2)
	for card_id in encounter:
		assert_false(card_id in game.state.zone(GameState.Zone.STAGING_AREA))

func test_quest_deck() -> void:
	assert_eq(game.state.current_quest().definition.name, "Flies and Spiders")
	assert_eq(game.state.zone(GameState.Zone.QUEST_DECK).size(), 3)

func test_first_decision_is_planning() -> void:
	assert_eq(game.state.round_number, 1)
	assert_eq(game.state.phase, GameState.Phase.RESOURCE)
	assert_eq(game.engine.pending.type, Decision.Type.ACTION_WINDOW)
	assert_true(game.advance_to_phase(GameState.Phase.PLANNING))

func test_same_seed_same_game() -> void:
	var other := GameFixture.solo()
	assert_eq(other.state.zone(GameState.Zone.HAND, 0), game.state.zone(GameState.Zone.HAND, 0))
	assert_eq(other.state.zone(GameState.Zone.ENCOUNTER_DECK), game.state.zone(GameState.Zone.ENCOUNTER_DECK))

func test_different_seed_different_game() -> void:
	var other := GameFixture.solo(2)
	assert_ne(other.state.zone(GameState.Zone.DECK, 0), game.state.zone(GameState.Zone.DECK, 0))
