extends CardScript

# Response: After you travel to a location, exhaust a Spirit character to place 2
# progress tokens on that location.

func can_play(_engine: GameEngine, _card: CardState) -> bool:
	return false

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"traveled" and context["player"] == card.controller and not _spirits(engine, card.controller).is_empty()

func respond(engine: GameEngine, card: CardState, context: Dictionary) -> void:
	var location: CardState = context["card"]
	engine.select_cards(card.controller, &"exhaust", "Exhaust a Spirit character", _spirits(engine, card.controller), 1, 1, func(chosen: Array):
		engine.exhaust(chosen[0])
		engine.add_progress(location, 2))

static func _spirits(engine: GameEngine, player: int) -> Array[CardState]:
	return engine.ready_characters(player).filter(func(c: CardState): return c.definition.sphere == "Spirit")
