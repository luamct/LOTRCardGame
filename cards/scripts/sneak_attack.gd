extends CardScript

# Action: Put 1 ally card into play from your hand. At the end of the phase, if that
# ally is still in play, return it to your hand.

func can_play(engine: GameEngine, card: CardState) -> bool:
	return not _allies(engine, card).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	var player := card.controller
	engine.select_cards(player, &"sneak_attack", "Sneak Attack: put an ally into play", _allies(engine, card), 1, 1, func(chosen: Array):
		var ally: CardState = chosen[0]
		engine.put_into_play(ally, player)
		engine.at_end_of_phase(func():
			if ally.zone == GameState.Zone.PLAY_AREA:
				engine.move_card(ally, GameState.Zone.HAND))
	)

func _allies(engine: GameEngine, card: CardState) -> Array:
	return engine.state.zone_cards(GameState.Zone.HAND, card.controller).filter(func(c: CardState):
		return c.is_type("Ally") and not (c.definition.is_unique and engine.find_in_play(c.definition.name) != null))
