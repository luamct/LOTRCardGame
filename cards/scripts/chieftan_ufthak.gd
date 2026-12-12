extends CardScript

# Chieftain Ufthak gets +2 attack for each resource token on him.
# Forced: After Chieftain Ufthak attacks, place 1 resource token on him.

func modify_stat(_engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if target == card and stat == &"attack":
		return 2 * card.resources
	return 0

func after_attacks(engine: GameEngine, card: CardState, _attack: Dictionary) -> void:
	engine.add_resources(card, 1)
