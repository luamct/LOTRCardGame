extends CardScript

# Action: Ready all character cards in play.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return engine.state.all_characters().any(func(c: CardState): return c.exhausted)

func play(engine: GameEngine, _card: CardState) -> void:
	for character in engine.state.all_characters():
		if character.exhausted:
			engine.ready_card(character)
