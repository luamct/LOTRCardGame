extends CardScript

# Response: After Son of Arnor enters play, choose an enemy card in the staging area
# or currently engaged with another player. Engage that enemy.

func after_enter_play(engine: GameEngine, card: CardState) -> void:
	var player := card.controller
	var enemies := engine.state.enemies_in_play().filter(func(c: CardState):
		return c.zone == GameState.Zone.STAGING_AREA or (c.zone == GameState.Zone.ENGAGED and c.controller != player))
	engine.select_cards(player, &"engage", "Son of Arnor: choose an enemy to engage", enemies, 1, 1, func(chosen: Array):
		engine.encounter.engage(chosen[0], player))
