extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func _staging(names: Array) -> Array[CardState]:
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	var cards: Array[CardState] = []
	for card_name: String in names:
		cards.append(game.put_encounter(card_name, GameState.Zone.STAGING_AREA))
	return cards

func test_engagement_checks_take_the_highest_cost_at_or_below_threat() -> void:
	var cards := _staging(["King Spider", "Forest Spider", "Hummerhorns"])
	game.advance_to_phase(GameState.Phase.COMBAT)
	var engaged := game.events_of(&"enemy_engaged").map(func(e): return game.state.card(e["card"]).definition.name)
	assert_eq(engaged, ["Forest Spider", "King Spider"])
	assert_eq(cards[2].zone, GameState.Zone.STAGING_AREA)

func test_forest_spider_gets_attack_until_end_of_round_after_engaging() -> void:
	var spider := _staging(["Forest Spider"])[0]
	game.advance_to_phase(GameState.Phase.COMBAT)
	assert_eq(game.engine.stat(spider, &"attack"), 3)
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_eq(game.engine.stat(spider, &"attack"), 2)

func test_a_player_may_engage_an_enemy_above_their_threat() -> void:
	var ufthak := _staging(["Chieftan Ufthak"])[0]
	game.advance_to_decision(&"optional_engage")
	game.answer([ufthak.id])
	assert_eq(ufthak.zone, GameState.Zone.ENGAGED)
	assert_eq(ufthak.controller, 0)

func test_hummerhorns_deals_5_damage_after_engaging() -> void:
	var hummerhorns := _staging(["Hummerhorns"])[0]
	game.advance_to_decision(&"optional_engage")
	game.answer([hummerhorns.id])
	assert_eq(game.pending_kind(), &"damage_hero")
	var beravor := game.hero("Beravor")
	game.answer([beravor.id])
	assert_eq(beravor.zone, GameState.Zone.DISCARD)

func test_each_player_makes_their_own_engagement_check() -> void:
	game = GameFixture.multi(2)
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	game.put_encounter("King Spider", GameState.Zone.STAGING_AREA)
	game.advance_to_phase(GameState.Phase.COMBAT)
	assert_eq(game.state.engaged(0).map(func(c): return c.definition.name), ["Forest Spider"])
	assert_eq(game.state.engaged(1).map(func(c): return c.definition.name), ["King Spider"])

func test_the_player_chooses_between_enemies_tied_for_engagement() -> void:
	var spiders := _staging(["Forest Spider", "Forest Spider"])
	game.advance_to_decision(&"engage_tie")
	game.answer([spiders[1].id])
	var engaged := game.events_of(&"enemy_engaged").map(func(e): return e["card"])
	assert_eq(engaged, [spiders[1].id, spiders[0].id])
