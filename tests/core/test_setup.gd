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

# A unique hero can't be in play twice, even at different players (rules, Unique
# Cards): the later seat's copy stays out, and its threat doesn't count
func test_a_unique_hero_another_player_has_stays_out_of_play() -> void:
	var first: DeckList = load("res://assets/resources/decks/decklist_1.tres")
	var second: DeckList = load("res://assets/resources/decks/solo_progression.tres")
	var lists: Array[DeckList] = [first, second]
	var engine := GameEngine.new()
	engine.start(GameSetup.new(1, load(GameFixture.SCENARIO), lists))
	var names := func(player: int) -> Array:
		return engine.state.heroes(player).map(func(c: CardState): return c.definition.name)
	assert_eq(names.call(0), ["Beravor", "Éowyn", "Théodred"])
	assert_eq(names.call(1), ["Glóin"], "Éowyn and Beravor are already the first player's")
	var gloin := engine.state.heroes(1)[0]
	assert_eq(engine.state.players[1].threat, gloin.definition.threat_cost)

func test_shared_heroes_and_seat_decks() -> void:
	var first: DeckList = load("res://assets/resources/decks/decklist_1.tres")
	var second: DeckList = load("res://assets/resources/decks/solo_progression.tres")
	assert_eq(GameSetup.shared_heroes([first, second]), ["Éowyn", "Beravor"] as Array[String])
	assert_eq(GameSetup.shared_heroes([first, load("res://assets/resources/decks/mirkwood_tatico.tres")]), [] as Array[String])
	var seats := GameSetup.seat_decks("res://assets/resources/decks/solo_revised_core.tres", 3)
	assert_eq(seats.size(), 3)
	assert_eq(GameSetup.shared_heroes(seats), [] as Array[String], "no two seats share a hero")
	seats = GameSetup.seat_decks("res://assets/resources/decks/decklist_1.tres", NetHost.MAX_SEATS)
	assert_eq(seats.size(), NetHost.MAX_SEATS, "a full table can play with the decks of the game")
	assert_eq(GameSetup.shared_heroes(seats), [] as Array[String])
	for deck: DeckList in [seats[0], seats[3]]:
		assert_eq(deck.problems(), [] as Array[String])
