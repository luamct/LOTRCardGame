extends CardScript

# Response: After Lórien Guide commits to a quest, place 1 progress token on the
# active location.

func after_committed(engine: GameEngine, _card: CardState) -> void:
	var location := engine.state.active_location()
	if location != null:
		engine.add_progress(location, 1)
