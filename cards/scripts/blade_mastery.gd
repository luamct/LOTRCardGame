extends CardScript

# Action: Choose a character. Until the end of the phase, that character gains +1
# attack and +1 defense.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return not engine.state.all_characters().is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"blade_mastery", "Blade Mastery: +1 attack and +1 defense to a character",
		engine.state.all_characters(), 1, 1, func(chosen: Array):
			engine.add_modifier(chosen[0], &"attack", 1, Modifier.Duration.END_OF_PHASE, card)
			engine.add_modifier(chosen[0], &"defense", 1, Modifier.Duration.END_OF_PHASE, card))
