extends CardScript

# Action: Discard 1 card from your hand to give Éowyn +1 willpower until the end of
# the phase. This effect may be triggered by each player once each round.
# Any player may trigger it, discarding from their own hand.

func get_actions_for(engine: GameEngine, card: CardState, player: int) -> PackedStringArray:
	if card.used_this_round.has("player %d" % player) or engine.state.zone(GameState.Zone.HAND, player).is_empty():
		return PackedStringArray()
	return PackedStringArray(["discard"])

func activate_by(engine: GameEngine, card: CardState, _action: String, player: int) -> void:
	card.used_this_round["player %d" % player] = true
	var hand := engine.state.zone_cards(GameState.Zone.HAND, player)
	engine.select_cards(player, &"discard", "Éowyn: discard a card to give her +1 willpower", hand, 1, 1, func(chosen: Array):
		engine.discard(chosen[0])
		engine.add_modifier(card, &"willpower", 1, Modifier.Duration.END_OF_PHASE, card)
	)
