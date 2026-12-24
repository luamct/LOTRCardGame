extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func _activate_option(card: CardState) -> Variant:
	for option in game.engine.pending.options:
		if option["type"] == "activate" and option["card"] == card.id:
			return option
	return null

func _bring_into_play(card_name: String) -> CardState:
	var card := game.card_named(card_name, GameState.Zone.DECK, 0)
	if card == null:
		card = game.engine.create_card(CardDatabase.card_by_name(card_name), 0, GameState.Zone.PLAY_AREA)
	else:
		game.engine.move_card(card, GameState.Zone.PLAY_AREA)
	return card

func test_beravor_draws_two_once_per_round() -> void:
	var beravor := _bring_into_play("Beravor")
	game.advance_to_phase(GameState.Phase.PLANNING)
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	var option: Variant = _activate_option(beravor)
	assert_not_null(option)
	assert_eq(game.answer(option), "")
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand + 2)
	assert_true(beravor.exhausted)
	game.engine.ready_card(beravor)
	assert_null(_activate_option(beravor), "limit once per round")

func test_faramir_boosts_willpower_until_end_of_phase() -> void:
	var faramir := _bring_into_play("Faramir")
	game.advance_to_decision(&"commit")
	var heroes := game.state.heroes(0)
	assert_eq(game.answer(heroes.map(func(c): return c.id)), "")
	game.answer("Use Théodred")
	assert_eq(game.pending_kind(), &"theodred")
	assert_eq(game.answer([heroes[0].id]), "")
	var base := game.engine.committed_willpower()
	assert_eq(game.answer(_activate_option(faramir)), "")
	assert_eq(game.engine.committed_willpower(), base + heroes.size())
	game.advance_to_phase(GameState.Phase.TRAVEL)
	for hero in heroes:
		assert_eq(game.engine.stat(hero, &"willpower"), hero.definition.willpower)
