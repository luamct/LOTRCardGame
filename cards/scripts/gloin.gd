extends CardScript

# Response: After Glóin suffers damage, add 1 resource to his resource pool for each
# point of damage he just suffered.

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"damaged" and context["card"] == card

func respond(engine: GameEngine, card: CardState, context: Dictionary) -> void:
	engine.add_resources(card, context["amount"])
