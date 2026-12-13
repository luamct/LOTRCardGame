extends CardScript

# Gimli gets +1 attack for each damage token on him.

func modify_stat(_engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat == &"attack" and target.id == card.id and card.zone == GameState.Zone.PLAY_AREA:
		return card.damage
	return 0
