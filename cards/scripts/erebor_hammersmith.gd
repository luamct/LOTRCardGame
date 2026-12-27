extends CardScript

# Response: After you play Erebor Hammersmith, return the topmost attachment in any
# player's discard pile to his hand. (Not when an effect puts him into play.)

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"played" and context["card"] == card and not _attachments(engine).is_empty()

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func response_choice(engine: GameEngine, card: CardState, _context: Dictionary) -> Decision:
	return engine.card_choice(card.controller, &"return_attachment", "Erebor Hammersmith: return an attachment to its owner's hand", _attachments(engine), func(chosen: Array):
		engine.move_card(chosen[0], GameState.Zone.HAND))

# The topmost attachment of each player's discard pile
static func _attachments(engine: GameEngine) -> Array[CardState]:
	var found: Array[CardState] = []
	for player in engine.state.turn_order():
		for discarded in engine.state.zone_cards(GameState.Zone.DISCARD, player):
			if discarded.is_type("Attachment"):
				found.append(discarded)
				break
	return found
