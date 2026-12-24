extends CardScript

# Response: After Lórien Guide commits to a quest, place 1 progress token on the
# active location.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"committed" and context["card"] == card and engine.state.active_location() != null

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Place 1 progress on the active location"

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, _card: CardState, _context: Dictionary) -> void:
	var location := engine.state.active_location()
	if location != null:
		engine.add_progress(location, 1)
