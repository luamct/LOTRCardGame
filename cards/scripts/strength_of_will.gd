extends CardScript

# Response: After you travel to a location, exhaust a Spirit character to place 2
# progress tokens on that location.

func can_play(_engine: GameEngine, _card: CardState) -> bool:
	return false

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"traveled" and context["player"] == card.controller and not _spirits(engine, card.controller).is_empty()

func response_choice(engine: GameEngine, card: CardState, context: Dictionary) -> Decision:
	var location: CardState = context["card"]
	return engine.card_choice(card.controller, &"exhaust", "Strength of Will: exhaust a Spirit character to place 2 progress on %s" % location.definition.name, _spirits(engine, card.controller), func(chosen: Array):
		engine.exhaust(chosen[0])
		engine.add_progress(location, 2))

static func _spirits(engine: GameEngine, player: int) -> Array[CardState]:
	return engine.ready_characters(player).filter(func(c: CardState): return c.definition.sphere == "Spirit")
