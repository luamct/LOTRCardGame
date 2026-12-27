extends CardScript

# Response: After Snowbourn Scout enters play, choose a location. Place 1 progress
# token on that location.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"entered_play" and context["card"] == card and not engine.quest.locations_in_play().is_empty()

func response_choice(engine: GameEngine, card: CardState, _context: Dictionary) -> Decision:
	return engine.card_choice(card.controller, &"progress_location", "Snowbourn Scout: place 1 progress on a location",
		engine.quest.locations_in_play(), func(chosen: Array):
			engine.add_progress(chosen[0], 1))
