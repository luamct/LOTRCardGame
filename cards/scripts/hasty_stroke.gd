extends CardScript

# Response: Cancel a shadow effect just triggered during combat.

func can_play(_engine: GameEngine, _card: CardState) -> bool:
	return false

func responds_to(_engine: GameEngine, _card: CardState, trigger: StringName, _context: Dictionary) -> bool:
	return trigger == &"shadow"

func respond(_engine: GameEngine, _card: CardState, context: Dictionary) -> void:
	context["cancelled"] = true
