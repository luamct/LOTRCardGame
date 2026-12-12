extends CardScript

# Attach to a hero. Action: Exhaust Unexpected Courage to ready attached hero.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.state.all_heroes()

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted or not engine.state.card(card.attached_to).exhausted:
		return PackedStringArray()
	return PackedStringArray(["ready"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	engine.ready_card(engine.state.card(card.attached_to))
