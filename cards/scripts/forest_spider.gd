extends CardScript

# Forced: After Forest Spider engages a player, it gets +1 attack until the end of the round.
# Shadow: Defending player must choose and discard 1 attachment he controls.

func after_engaged(engine: GameEngine, card: CardState, _player: int) -> void:
	engine.add_modifier(card, &"attack", 1, Modifier.Duration.END_OF_ROUND, card)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	var player: int = attack["player"]
	var attachments := engine.state.zone_cards(GameState.Zone.ATTACHED).filter(func(c: CardState): return c.controller == player)
	engine.select_cards(player, &"discard_attachment", "Forest Spider: discard an attachment you control", attachments, 1, 1, func(chosen: Array):
		engine.discard(chosen[0])
	)
