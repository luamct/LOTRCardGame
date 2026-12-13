extends CardScript

# Attach to a character. Action: Exhaust Self Preservation to heal 2 points of damage
# from attached character.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.state.all_characters()

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted or engine.state.card(card.attached_to).damage == 0:
		return PackedStringArray()
	return PackedStringArray(["heal"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	engine.heal(engine.state.card(card.attached_to), 2)
