extends CardScript

# Combat Action: Choose an enemy engaged with a player. That enemy cannot attack that
# player this phase.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return engine.state.phase == GameState.Phase.COMBAT and not _engaged(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"feint", "Feint: choose an enemy that will not attack this phase", _engaged(engine), 1, 1, func(chosen: Array):
		engine.add_prevention(chosen[0], &"attack", Modifier.Duration.END_OF_PHASE, card))

func _engaged(engine: GameEngine) -> Array:
	return engine.state.enemies_in_play().filter(func(c: CardState): return c.zone == GameState.Zone.ENGAGED)
