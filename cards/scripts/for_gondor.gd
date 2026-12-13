extends CardScript

# Action: Until the end of the phase, all characters get +1 attack. All Gondor
# characters also get +1 defense until the end of the phase.
# (Only the printed Gondor trait counts: traits given by other cards, such as Steward
# of Gondor's, are not tracked yet.)

func play(engine: GameEngine, card: CardState) -> void:
	for character in engine.state.all_characters():
		engine.add_modifier(character, &"attack", 1, Modifier.Duration.END_OF_PHASE, card)
		if character.has_trait("Gondor"):
			engine.add_modifier(character, &"defense", 1, Modifier.Duration.END_OF_PHASE, card)
