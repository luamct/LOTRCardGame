extends CardScript

# Response: After a Dwarf hero you control leaves play, put Brok Ironfist into play from
# your hand.

func enters_play_as_response() -> bool:
	return true

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	var gone: CardState = context.get("card")
	return trigger == &"left_play" and card.zone == GameState.Zone.HAND and gone.is_type("Hero") \
		and gone.has_trait("Dwarf") and gone.controller == card.controller

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	engine.put_into_play(card, card.controller)
