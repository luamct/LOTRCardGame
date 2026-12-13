extends CardScript

# Action: Choose and ready 1 ally card.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return not _exhausted_allies(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"ready_ally", "Ever Vigilant: ready an ally", _exhausted_allies(engine), 1, 1, func(chosen: Array):
		engine.ready_card(chosen[0]))

func _exhausted_allies(engine: GameEngine) -> Array:
	return engine.state.all_characters().filter(func(c: CardState): return c.is_type("Ally") and c.exhausted)
