extends CardScript

# Attach to a hero. Attached hero gains the Gondor trait.
# Action: Exhaust Steward of Gondor to add 2 resources to attached hero's resource pool.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.state.all_heroes()

func grants_trait(_engine: GameEngine, card: CardState, target: CardState, trait_name: String) -> bool:
	return trait_name == "Gondor" and card.zone == GameState.Zone.ATTACHED and target.id == card.attached_to

func get_actions(_engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted:
		return PackedStringArray()
	return PackedStringArray(["resources"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	engine.add_resources(engine.state.card(card.attached_to), 2)
