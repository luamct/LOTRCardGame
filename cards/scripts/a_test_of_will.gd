extends CardScript

# Response: Cancel the "when revealed" effects of a card that was just revealed
# from the encounter deck.

func can_play(_engine: GameEngine, _card: CardState) -> bool:
	return false

func responds_to(_engine: GameEngine, _card: CardState, trigger: StringName, _context: Dictionary) -> bool:
	return trigger == &"when_revealed"

func respond(_engine: GameEngine, _card: CardState, context: Dictionary) -> void:
	context["cancelled"] = true
