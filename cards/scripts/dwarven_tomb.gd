extends CardScript

# Action: Return 1 spirit card from your discard pile to your hand.
# (Dead heroes are ignored: a hero card can't move to a hand or a deck.)

func can_play(engine: GameEngine, card: CardState) -> bool:
	return not _spirit_cards(engine, card).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"return_to_hand", "Dwarven Tomb: return a spirit card to your hand", _spirit_cards(engine, card), 1, 1, func(chosen: Array):
		engine.move_card(chosen[0], GameState.Zone.HAND)
	)

func _spirit_cards(engine: GameEngine, card: CardState) -> Array:
	return engine.state.zone_cards(GameState.Zone.DISCARD, card.controller).filter(func(c: CardState):
		return c.definition.sphere == "Spirit" and not c.is_type("Hero"))
