extends CardScript

# When Revealed: Each player discards all event cards in his hand.

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		for card in engine.state.zone_cards(GameState.Zone.HAND, player):
			if card.is_type("Event"):
				engine.discard(card)
