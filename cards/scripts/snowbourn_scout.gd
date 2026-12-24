extends CardScript

# Response: After Snowbourn Scout enters play, choose a location. Place 1 progress
# token on that location.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"entered_play" and context["card"] == card and not engine.quest.locations_in_play().is_empty()

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Place 1 progress on a location"

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	engine.select_cards(card.controller, &"progress_location", "Snowbourn Scout: place 1 progress on a location",
		engine.quest.locations_in_play(), 1, 1, func(chosen: Array):
			engine.add_progress(chosen[0], 1))
