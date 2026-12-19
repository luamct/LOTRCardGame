extends CardScript

# Forced: After the players travel to The Brown Lands, place 1 progress token on it.

func after_travel(engine: GameEngine, card: CardState) -> void:
	engine.add_progress(card, 1)
