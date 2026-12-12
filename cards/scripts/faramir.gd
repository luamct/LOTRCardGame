extends CardScript

# Action: Exhaust Faramir to choose a player. Each character controlled by that
# player gets +1 willpower until the end of the phase.

func get_actions(_engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted:
		return PackedStringArray()
	return PackedStringArray(["inspire"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	engine.choose_player(card.owner, "Choose a player whose characters get +1 willpower", func(player: int):
		for character in engine.state.characters(player):
			engine.add_modifier(character, &"willpower", 1, Modifier.Duration.END_OF_PHASE, card))
