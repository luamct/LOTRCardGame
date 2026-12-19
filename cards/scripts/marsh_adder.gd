extends CardScript

# Forced: Each time Marsh Adder attacks you, raise your threat by 1.

func when_attacks(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	engine.raise_threat(attack["player"], 1)
