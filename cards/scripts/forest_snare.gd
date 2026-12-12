extends CardScript

# Attach to an enemy engaged with a player. Attached enemy cannot attack.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	var enemies: Array[CardState] = []
	for player in engine.state.players:
		enemies.append_array(engine.state.engaged(player.index))
	return enemies

func prevents(_engine: GameEngine, card: CardState, what: StringName, target: Variant) -> bool:
	return what == &"attack" and card.zone == GameState.Zone.ATTACHED and target is CardState and target.id == card.attached_to
