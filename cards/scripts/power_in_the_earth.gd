extends CardScript

# Attach to a location. Attached location gets -1 threat.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.quest.locations_in_play()

func modify_stat(_engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat == &"threat" and card.zone == GameState.Zone.ATTACHED and target.id == card.attached_to:
		return -1
	return 0
