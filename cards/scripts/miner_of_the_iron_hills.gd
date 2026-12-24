extends CardScript

# Response: After Miner of the Iron Hills enters play, choose and discard 1 Condition
# attachment from play.
# (Encounter cards like Caught in a Web say they count as a Condition in their text.)

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"entered_play" and context["card"] == card and not _conditions(engine).is_empty()

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Discard a Condition attachment"

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	engine.select_cards(card.controller, &"discard_condition", "Miner of the Iron Hills: discard a Condition", _conditions(engine), 1, 1, func(chosen: Array):
		engine.discard(chosen[0]))

static func _conditions(engine: GameEngine) -> Array[CardState]:
	return engine.state.zone_cards(GameState.Zone.ATTACHED).filter(func(c: CardState):
		return engine.has_trait(c, "Condition") or c.definition.text.contains("Condition attachment"))
