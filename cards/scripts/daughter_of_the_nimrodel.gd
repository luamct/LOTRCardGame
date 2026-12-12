extends CardScript

# Action: Exhaust Daughter of the Nimrodel to heal up to 2 damage on any 1 hero.

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted or _damaged_heroes(engine).is_empty():
		return PackedStringArray()
	return PackedStringArray(["heal"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	engine.select_cards(card.controller, &"heal", "Heal up to 2 damage on a hero", _damaged_heroes(engine), 1, 1, func(chosen: Array):
		engine.heal(chosen[0], 2)
	)

func _damaged_heroes(engine: GameEngine) -> Array:
	return engine.state.all_heroes().filter(func(c: CardState): return c.damage > 0)
