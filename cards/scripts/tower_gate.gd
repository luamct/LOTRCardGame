extends CardScript

# Forced: After travelling to Tower Gate each player places the top card of his deck,
# face down in front of him, as if it just engaged him from the staging area. These cards
# are called 'Orc Guard', and act as enemies with: 1 hit point, 1 attack and 1 defense.
# (CardState.is_orc_guard; GameEngine.ORC_GUARD has the stats.)

func after_travel(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		var deck := engine.state.zone(GameState.Zone.DECK, player)
		if deck.is_empty():
			continue
		var guard := engine.state.card(deck[0])
		guard.face_down = true
		engine.move_card(guard, GameState.Zone.ENGAGED, false, player)
		engine.emit(&"enemy_engaged", {"card": guard.id, "player": player})
