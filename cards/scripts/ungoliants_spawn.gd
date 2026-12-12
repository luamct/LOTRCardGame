extends CardScript

# When Revealed: Each character currently committed to a quest gets -1 willpower
# until the end of the phase.
# Shadow: Raise defending player's threat by 4. (By 8 instead if this attack is undefended.)

func when_revealed(engine: GameEngine, card: CardState) -> void:
	for character in engine.quest.committed_characters():
		engine.add_modifier(character, &"willpower", -1, Modifier.Duration.END_OF_PHASE, card)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	engine.raise_threat(attack["player"], 8 if attack["undefended"] else 4)
