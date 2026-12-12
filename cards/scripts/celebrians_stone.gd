extends CardScript

# Attach to a hero. Restricted. Attached hero gains +2 willpower.
# (The Aragorn spirit icon does not matter for the decks in use.)

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return Attachments.heroes_with_restricted_room(engine)

func modify_stat(_engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat == &"willpower" and card.zone == GameState.Zone.ATTACHED and target.id == card.attached_to:
		return 2
	return 0
