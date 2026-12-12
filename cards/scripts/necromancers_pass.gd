extends CardScript

# Travel: The first player must discard 2 cards from his hand at random to travel here.

func can_travel(engine: GameEngine, _card: CardState) -> bool:
	return engine.state.zone(GameState.Zone.HAND, engine.state.first_player).size() >= 2

func pay_travel_cost(engine: GameEngine, _card: CardState) -> void:
	var player := engine.state.first_player
	for i in 2:
		var hand := engine.state.zone(GameState.Zone.HAND, player)
		var index := engine.state.rng.randi_range(0, hand.size() - 1)
		engine.discard(engine.state.card(hand[index]))
