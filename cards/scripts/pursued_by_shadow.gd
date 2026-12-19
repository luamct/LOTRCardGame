extends CardScript

# When Revealed: Each player raises his threat by 1 for each character he controls that
# is not currently committed to a quest.
# Shadow: Defending player chooses and returns 1 exhausted ally he controls to its
# owner's hand. If he controls no exhausted allies, raise his threat by 3.

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		var idle := engine.state.characters(player).filter(func(c: CardState): return not c.committed)
		engine.raise_threat(player, idle.size())

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	var player: int = attack["player"]
	var exhausted := engine.state.characters(player).filter(func(c: CardState): return c.is_type("Ally") and c.exhausted)
	if exhausted.is_empty():
		engine.raise_threat(player, 3)
		return
	engine.select_cards(player, &"return_ally", "Pursued by Shadow: return an exhausted ally to its owner's hand", exhausted, 1, 1, func(chosen: Array):
		engine.move_card(chosen[0], GameState.Zone.HAND, false, chosen[0].owner))
