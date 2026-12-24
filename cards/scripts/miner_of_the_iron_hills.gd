extends CardScript

# Response: After Miner of the Iron Hills enters play, choose and discard 1 Condition
# attachment from play.
# (Encounter cards like Caught in a Web say they count as a Condition in their text.)

func after_enter_play(engine: GameEngine, card: CardState) -> void:
	var conditions := engine.state.zone_cards(GameState.Zone.ATTACHED).filter(func(c: CardState):
		return engine.has_trait(c, "Condition") or c.definition.text.contains("Condition attachment"))
	engine.select_cards(card.controller, &"discard_condition", "Miner of the Iron Hills: discard a Condition", conditions, 1, 1, func(chosen: Array):
		engine.discard(chosen[0]))
