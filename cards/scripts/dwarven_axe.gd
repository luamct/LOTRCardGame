extends CardScript

# Attach to a hero. Restricted. Attached hero gains +1 attack (+2 attack instead if
# attached hero is a Dwarf).

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return Attachments.heroes_with_restricted_room(engine)

func modify_stat(engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat == &"attack" and card.zone == GameState.Zone.ATTACHED and target.id == card.attached_to:
		return 2 if engine.has_trait(target, "Dwarf") else 1
	return 0
