extends CardScript

# Response: After Snowbourn Scout enters play, choose a location. Place 1 progress
# token on that location.

func after_enter_play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"progress_location", "Snowbourn Scout: place 1 progress on a location",
		engine.quest.locations_in_play(), 1, 1, func(chosen: Array):
			engine.add_progress(chosen[0], 1))
