extends CardScript

# Attach to a hero. Attached hero gains the Gondor trait.
# Action: Exhaust Steward of Gondor to add 2 resources to attached hero's resource pool.
# (The Gondor trait does not matter for the decks in use.)

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.state.all_heroes()

func get_actions(_engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted:
		return PackedStringArray()
	return PackedStringArray(["resources"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	engine.add_resources(engine.state.card(card.attached_to), 2)
