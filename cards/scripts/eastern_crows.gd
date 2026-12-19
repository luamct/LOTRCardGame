extends CardScript

# Surge.
# Shadow: attacking enemy gets +1 attack (+2 attack instead if defending player's threat
# is 35 or higher.)

func shadow(engine: GameEngine, card: CardState, attack: Dictionary) -> void:
	var bonus := 2 if engine.state.players[attack["player"]].threat >= 35 else 1
	engine.add_modifier(attack["enemy"], &"attack", bonus, Modifier.Duration.END_OF_PHASE, card)
