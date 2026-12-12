extends CardScript

# Action: Beorn gains +5 attack until the end of the phase. At the end of the phase
# in which you trigger this effect, shuffle Beorn back into your deck. (Limit once per round.)

func get_actions(_engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.used_this_round.has("rage"):
		return PackedStringArray()
	return PackedStringArray(["rage"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	card.used_this_round["rage"] = true
	engine.add_modifier(card, &"attack", 5, Modifier.Duration.END_OF_PHASE, card)
	engine.at_end_of_phase(func():
		if card.zone == GameState.Zone.PLAY_AREA:
			engine.move_card(card, GameState.Zone.DECK)
			engine.shuffle(GameState.Zone.DECK, card.owner))
