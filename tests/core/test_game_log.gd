extends TestCase

# The log names a card drawn by the player reading it, and hides it from the others

func test_draw_is_named_only_for_its_player() -> void:
	var game := GameFixture.multi(2)
	assert_true(game.advance_to_phase(GameState.Phase.RESOURCE, 1))
	var draws := game.engine.events.filter(func(e: Dictionary):
		return e["type"] == &"card_moved" and e["from"] == GameState.Zone.DECK and e["to"] == GameState.Zone.HAND)
	var drawn: Dictionary = draws[-1]
	var card_name := game.state.card(drawn["card"]).definition.name
	var owner: int = drawn["owner"]
	assert_eq(GameLog.describe(game.state, drawn, owner), "Player %d draws %s" % [owner + 1, card_name])
	assert_eq(GameLog.describe(game.state, drawn, 1 - owner), "Player %d draws a card" % [owner + 1])
	assert_eq(GameLog.describe(game.state, drawn), "Player %d draws %s" % [owner + 1, card_name], "a transcript reads everything")
