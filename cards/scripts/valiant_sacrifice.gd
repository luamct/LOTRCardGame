extends CardScript

# Response: After an ally card leaves play, that card's controller draws 2 cards.

func can_play(_engine: GameEngine, _card: CardState) -> bool:
	return false

func responds_to(_engine: GameEngine, _card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"left_play" and context["card"].is_type("Ally") and context["card"].controller >= 0

func respond(engine: GameEngine, _card: CardState, context: Dictionary) -> void:
	engine.draw(context["card"].controller, 2)
