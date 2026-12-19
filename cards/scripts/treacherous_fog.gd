extends CardScript

# When Revealed: Each location in the staging area gets +1 threat until the end of the
# phase. Then, each player with a threat of 35 or higher chooses and discards 1 card
# from his hand.

func when_revealed(engine: GameEngine, card: CardState) -> void:
	for location in engine.state.zone_cards(GameState.Zone.STAGING_AREA):
		if location.is_type("Location"):
			engine.add_modifier(location, &"threat", 1, Modifier.Duration.END_OF_PHASE, card)
	for player in engine.state.turn_order():
		var hand := engine.state.zone_cards(GameState.Zone.HAND, player)
		if engine.state.players[player].threat >= 35 and not hand.is_empty():
			engine.select_cards(player, &"discard", "Treacherous Fog: discard a card from your hand", hand, 1, 1, func(chosen: Array):
				engine.discard(chosen[0]))
