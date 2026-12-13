extends CardScript

# Action: Choose a player. Heal all damage on each hero controlled by that player.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return engine.state.all_heroes().any(func(c: CardState): return c.damage > 0)

func play(engine: GameEngine, card: CardState) -> void:
	var hurt := engine.state.active_players().filter(func(p: int):
		return engine.state.heroes(p).any(func(c: CardState): return c.damage > 0))
	engine.choose_player(card.controller, "Choose a player whose heroes are fully healed", func(player: int):
		for hero in engine.state.heroes(player):
			if hero.damage > 0:
				engine.heal(hero, hero.damage), hurt)
