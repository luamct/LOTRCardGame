extends CardScript

# Shadow: Attacking enemy gets +1 attack. (If this attack is undefended, also raise
# your threat by 3.)

func shadow(engine: GameEngine, card: CardState, attack: Dictionary) -> void:
	engine.add_modifier(attack["enemy"], &"attack", 1, Modifier.Duration.END_OF_PHASE, card)
	if attack["undefended"]:
		engine.raise_threat(attack["player"], 3)
