extends TestCase

func test_mulligan_draws_a_new_hand_of_six() -> void:
	var game := GameFixture.multi(1, 1, false)
	assert_eq(game.pending_kind(), &"mulligan")
	var before := game.state.zone(GameState.Zone.HAND, 0).duplicate()
	game.answer("Mulligan")
	# 6 new cards plus the one drawn in the first resource phase
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), 7)
	assert_ne(game.state.zone(GameState.Zone.HAND, 0), before)
	assert_eq(game.events_of(&"mulligan").size(), 1)

func test_keeping_the_hand_starts_the_first_round() -> void:
	var game := GameFixture.multi(1, 1, false)
	game.answer("Keep")
	assert_eq(game.state.round_number, 1)
	assert_eq(game.events_of(&"quest_flipped").size(), 1)

func test_every_card_of_the_deck_and_scenario_is_implemented() -> void:
	var game := GameFixture.solo()
	assert_eq(game.engine.excluded_cards, [] as Array[String])

func test_cards_without_a_script_are_left_out_of_decks() -> void:
	var vanilla := CardData.new()
	vanilla.name = "Plain"
	vanilla.text = "Surge."
	assert_true(CardScripts.is_implemented(vanilla))
	var with_text := CardData.new()
	with_text.name = "Not Scripted Yet"
	with_text.text = "Action: Do something."
	assert_false(CardScripts.is_implemented(with_text))
