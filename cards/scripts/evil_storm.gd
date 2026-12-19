extends CardScript

# When Revealed: Deal 1 damage to each character controlled by each player with a
# threat of 35 or higher.

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		if engine.state.players[player].threat >= 35:
			for character in engine.state.characters(player):
				engine.deal_damage(character, 1)
