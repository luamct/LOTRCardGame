extends CardScript

# Sentinel.
# Response: After Aragorn commits to a quest, spend 1 resource from his resource pool
# to ready him.
# (Sentinel only matters with more than one player and is not implemented yet.)

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"committed" and context["card"] == card and card.resources >= 1 and card.exhausted

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Spend 1 resource to ready him"

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	engine.add_resources(card, -1)
	engine.ready_card(card)
