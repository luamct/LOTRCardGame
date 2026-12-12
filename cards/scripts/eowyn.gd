extends CardScript

# Action: Discard 1 card from your hand to give Éowyn +1 willpower until the end of
# the phase. This effect may be triggered by each player once each round.
# Only Éowyn's controller can trigger it for now.

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	var key := "player %d" % card.controller
	if card.used_this_round.has(key) or engine.state.zone(GameState.Zone.HAND, card.controller).is_empty():
		return PackedStringArray()
	return PackedStringArray(["discard"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	card.used_this_round["player %d" % card.controller] = true
	var hand := engine.state.zone_cards(GameState.Zone.HAND, card.controller)
	engine.select_cards(card.controller, &"discard", "Éowyn: discard a card to get +1 willpower", hand, 1, 1, func(chosen: Array):
		engine.discard(chosen[0])
		engine.add_modifier(card, &"willpower", 1, Modifier.Duration.END_OF_PHASE, card)
	)
