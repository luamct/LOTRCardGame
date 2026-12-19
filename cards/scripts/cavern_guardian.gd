extends CardScript

# Doomed 1.
# Shadow: Choose and discard 1 attachment you control. Discarded objective cards are
# returned to the staging area. (If this attack is undefended, discard all attachments
# you control.)
# (Objectives go back to the staging area through their own discard_destination.)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	var player: int = attack["player"]
	var mine := engine.state.zone_cards(GameState.Zone.ATTACHED).filter(func(c: CardState): return c.controller == player)
	if mine.is_empty():
		return
	if attack["undefended"]:
		for attachment in mine:
			engine.discard(attachment)
		return
	engine.select_cards(player, &"discard_attachment", "Cavern Guardian: discard an attachment you control", mine, 1, 1, func(chosen: Array):
		engine.discard(chosen[0]))
