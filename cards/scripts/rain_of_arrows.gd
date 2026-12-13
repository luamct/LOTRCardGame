extends CardScript

# Action: Exhaust a character you control with the ranged keyword to choose a player.
# Deal 1 damage to each enemy engaged with that player.

func can_play(engine: GameEngine, card: CardState) -> bool:
	return not _archers(engine, card.controller).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"exhaust_ranged", "Rain of Arrows: exhaust a ranged character", _archers(engine, card.controller), 1, 1, func(chosen: Array):
		engine.exhaust(chosen[0])
		engine.choose_player(card.controller, "Rain of Arrows: damage the enemies engaged with which player?", func(player: int):
			for enemy in engine.state.engaged(player):
				engine.deal_damage(enemy, 1)))

func _archers(engine: GameEngine, player: int) -> Array:
	return engine.state.characters(player).filter(func(c: CardState): return not c.exhausted and c.definition.has_keyword("ranged"))
