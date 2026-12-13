extends CardScript

# Quest Action: Choose a location in the staging area. Until the end of the phase, that
# location does not contribute its threat.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return engine.state.phase == GameState.Phase.QUEST and not _locations(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"secret_paths", "Secret Paths: a location in the staging area adds no threat", _locations(engine), 1, 1, func(chosen: Array):
		engine.add_prevention(chosen[0], &"contribute_threat", Modifier.Duration.END_OF_PHASE, card))

func _locations(engine: GameEngine) -> Array:
	return engine.state.zone_cards(GameState.Zone.STAGING_AREA).filter(func(c: CardState): return c.is_type("Location"))
