extends CardScript

# Response: After you play Erebor Hammersmith, return the topmost attachment in any
# player's discard pile to his hand. (Not when an effect puts him into play.)

func after_played(engine: GameEngine, card: CardState) -> void:
	var candidates: Array = []
	for player in engine.state.turn_order():
		if _topmost_attachment(engine, player) != null:
			candidates.append(player)
	if candidates.is_empty():
		return
	engine.choose_player(card.controller, "Erebor Hammersmith: return the top attachment of whose discard pile?", func(player: int):
		var attachment := _topmost_attachment(engine, player)
		if attachment != null:
			engine.move_card(attachment, GameState.Zone.HAND)
	, candidates)

func _topmost_attachment(engine: GameEngine, player: int) -> CardState:
	for discarded in engine.state.zone_cards(GameState.Zone.DISCARD, player):
		if discarded.is_type("Attachment"):
			return discarded
	return null
