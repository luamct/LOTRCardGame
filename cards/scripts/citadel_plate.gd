extends CardScript

# Attach to a hero. Restricted. Attached hero gets +4 hit points.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return Attachments.heroes_with_restricted_room(engine)

func modify_stat(_engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat == &"hit_points" and card.zone == GameState.Zone.ATTACHED and target.id == card.attached_to:
		return 4
	return 0
