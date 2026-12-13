extends CardScript

# Attach to a hero. Attached hero gains +1 willpower.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.state.all_heroes()

func modify_stat(_engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat == &"willpower" and card.zone == GameState.Zone.ATTACHED and target.id == card.attached_to:
		return 1
	return 0
