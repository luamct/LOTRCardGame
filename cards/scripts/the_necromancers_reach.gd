extends CardScript

# When Revealed: Deal 1 damage to each exhausted character.

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for character in engine.state.all_characters():
		if character.exhausted:
			engine.deal_damage(character, 1)
