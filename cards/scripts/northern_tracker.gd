extends CardScript

# Response: After Northern Tracker commits to a quest, place 1 progress token on
# each location in the staging area.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"committed" and context["card"] == card and not _locations(engine).is_empty()

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Place 1 progress on each location in the staging area"

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, _card: CardState, _context: Dictionary) -> void:
	for location in _locations(engine):
		engine.add_progress(location, 1)

static func _locations(engine: GameEngine) -> Array[CardState]:
	return engine.state.zone_cards(GameState.Zone.STAGING_AREA).filter(func(c: CardState): return c.is_type("Location"))
