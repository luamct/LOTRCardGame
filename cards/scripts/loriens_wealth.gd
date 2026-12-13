extends CardScript

# Action: Choose a player. That player draws 3 cards.

func play(engine: GameEngine, card: CardState) -> void:
	engine.choose_player(card.controller, "Choose a player to draw 3 cards", func(player: int):
		engine.draw(player, 3))
