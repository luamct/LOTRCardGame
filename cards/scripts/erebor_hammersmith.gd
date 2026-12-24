extends CardScript

# Response: After you play Erebor Hammersmith, return the topmost attachment in any
# player's discard pile to his hand. (Not when an effect puts him into play.)

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"played" and context["card"] == card and not _candidates(engine).is_empty()

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Return the top attachment of a discard pile to its owner's hand"

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	var candidates := _candidates(engine)
	if candidates.is_empty():
		return
	engine.choose_player(card.controller, "Erebor Hammersmith: return the top attachment of whose discard pile?", func(player: int):
		var attachment := _topmost_attachment(engine, player)
		if attachment != null:
			engine.move_card(attachment, GameState.Zone.HAND)
	, candidates)

# The players with an attachment in their discard pile
func _candidates(engine: GameEngine) -> Array:
	return Array(engine.state.turn_order()).filter(func(player: int): return _topmost_attachment(engine, player) != null)

func _topmost_attachment(engine: GameEngine, player: int) -> CardState:
	for discarded in engine.state.zone_cards(GameState.Zone.DISCARD, player):
		if discarded.is_type("Attachment"):
			return discarded
	return null
