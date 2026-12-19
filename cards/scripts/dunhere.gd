extends CardScript

# Dúnhere can target enemies in the staging area when he attacks alone. When doing so,
# he gets +1 attack.

func attacks_into_staging(_engine: GameEngine, _card: CardState) -> bool:
	return true

func modify_stat(engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat != &"attack" or target != card or engine.state.attack_target < 0:
		return 0
	return 1 if engine.state.card(engine.state.attack_target).zone == GameState.Zone.STAGING_AREA else 0
