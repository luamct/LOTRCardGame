extends CardScript

# Excess combat damage dealt by Hill Troll (damage that is dealt beyond the remaining hit
# points of the character damaged by its attack) must be assigned as an increase to your
# threat.

func after_attacks(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	engine.raise_threat(attack["player"], attack.get("excess", 0))
