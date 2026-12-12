extends CardScript

# Response: After you travel to Forest Gate the first player may draw 2 cards.
# Always taken: drawing never hurts in this scenario.

func after_travel(engine: GameEngine, _card: CardState) -> void:
	engine.draw(engine.state.first_player, 2)
