extends CardScript

# Action: Exhaust a character you control to immediately declare it as an attacker (and
# resolve its attack) against any eligible enemy target.

func can_play(engine: GameEngine, card: CardState) -> bool:
	return not _strikers(engine, card.controller).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	var player := card.controller
	engine.select_cards(player, &"quick_strike", "Quick Strike: choose the character that attacks", _strikers(engine, player), 1, 1, func(chosen: Array):
		var striker: CardState = chosen[0]
		var targets := _targets(engine, player, striker)
		engine.select_cards(player, &"attack_target", "Quick Strike: choose the enemy %s attacks" % striker.definition.name, targets, 1, 1, func(target: Array):
			engine.combat.player_attack(target[0], [striker])))

func _strikers(engine: GameEngine, player: int) -> Array[CardState]:
	var result: Array[CardState] = []
	for character in engine.combat.possible_attackers(player):
		if not _targets(engine, player, character).is_empty():
			result.append(character)
	return result

func _targets(engine: GameEngine, player: int, striker: CardState) -> Array[CardState]:
	var result: Array[CardState] = []
	for enemy in engine.state.enemies_in_play():
		if striker in engine.combat.possible_attackers(player, enemy):
			result.append(enemy)
	return result
