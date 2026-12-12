extends CardScript

# Action: Choose an ally with a printed cost of X in any player's discard pile. Put
# that ally into play under your control. (Any sphere.) X is paid with spirit resources.

func can_play(engine: GameEngine, card: CardState) -> bool:
	return not _eligible(engine, card).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	var player := card.controller
	engine.select_cards(player, &"stand_and_fight", "Stand and Fight: choose an ally to put into play", _eligible(engine, card), 1, 1, func(chosen: Array):
		var ally: CardState = chosen[0]
		engine.pay(player, card, ally.definition.cost)
		engine.put_into_play(ally, player)
	)

func _eligible(engine: GameEngine, card: CardState) -> Array:
	var budget := engine.available_resources(card.controller, card)
	var result: Array = []
	for player in engine.state.players:
		for discarded in engine.state.zone_cards(GameState.Zone.DISCARD, player.index):
			if not discarded.is_type("Ally") or discarded.definition.cost > budget:
				continue
			if discarded.definition.is_unique and engine.find_in_play(discarded.definition.name) != null:
				continue
			result.append(discarded)
	return result
