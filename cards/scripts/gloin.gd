extends CardScript

# Response: After Glóin suffers damage, add 1 resource to his resource pool for each
# point of damage he just suffered.

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"damaged" and context["card"] == card

func response_text(_engine: GameEngine, _card: CardState, context: Dictionary) -> String:
	return "Add %d resource%s to his pool" % [context["amount"], "" if context["amount"] == 1 else "s"]

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, card: CardState, context: Dictionary) -> void:
	engine.add_resources(card, context["amount"])
