extends CardScript

# Forced: While Gladden Fields is the active location, each player must raise his threat
# by an additional point during the refresh phase.

func before_refresh(engine: GameEngine, card: CardState) -> void:
	if card.zone != GameState.Zone.ACTIVE_LOCATION:
		return
	for player in engine.state.turn_order():
		engine.raise_threat(player, 1)
