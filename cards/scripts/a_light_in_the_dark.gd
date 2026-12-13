extends CardScript

# Action: Choose an enemy engaged with a player. Return that enemy to the staging area.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return not _engaged(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"light_in_the_dark", "A Light in the Dark: return an engaged enemy to the staging area", _engaged(engine), 1, 1, func(chosen: Array):
		engine.move_card(chosen[0], GameState.Zone.STAGING_AREA))

func _engaged(engine: GameEngine) -> Array:
	return engine.state.enemies_in_play().filter(func(c: CardState): return c.zone == GameState.Zone.ENGAGED)
