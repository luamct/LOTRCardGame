extends CardScript

# Response: After Miner of the Iron Hills enters play, choose and discard 1 Condition
# attachment from play.
# (Encounter cards like Caught in a Web say they count as a Condition in their text.)
# When every Condition is one the players want to keep (Unexpected Courage, The Favor of
# the Lady...), the table declines by itself, except under full control.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"entered_play" and context["card"] == card and not _conditions(engine).is_empty()

func response_choice(engine: GameEngine, card: CardState, _context: Dictionary) -> Decision:
	var conditions := _conditions(engine)
	var choice := engine.card_choice(card.controller, &"discard_condition", "Miner of the Iron Hills: discard a Condition", conditions, func(chosen: Array):
		engine.discard(chosen[0]))
	if not conditions.any(_is_unwelcome):
		choice.automatic = []
	return choice

# An encounter card, or Dark Knowledge, which costs its hero willpower
static func _is_unwelcome(condition: CardState) -> bool:
	return condition.owner < 0 or condition.definition.name == "Dark Knowledge"

static func _conditions(engine: GameEngine) -> Array[CardState]:
	return engine.state.zone_cards(GameState.Zone.ATTACHED).filter(func(c: CardState):
		return engine.has_trait(c, "Condition") or c.definition.text.contains("Condition attachment"))
