extends CardScript

# Response: After you travel to Old Forest Road the first player may choose and ready
# 1 character he controls.

func after_travel(engine: GameEngine, _card: CardState) -> void:
	var player := engine.state.first_player
	var exhausted := engine.state.characters(player).filter(func(c: CardState): return c.exhausted)
	engine.select_cards(player, &"ready_character", "Old Forest Road: you may ready 1 character", exhausted, 0, 1, func(chosen: Array):
		if not chosen.is_empty():
			engine.ready_card(chosen[0])
	)
