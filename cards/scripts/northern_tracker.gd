extends CardScript

# Response: After Northern Tracker commits to a quest, place 1 progress token on
# each location in the staging area.

func after_committed(engine: GameEngine, _card: CardState) -> void:
	for location in engine.state.zone_cards(GameState.Zone.STAGING_AREA):
		if location.is_type("Location"):
			engine.add_progress(location, 1)
