extends CardScript

# Travel: Each player must exhaust 1 hero he controls to travel here.

func can_travel(engine: GameEngine, _card: CardState) -> bool:
	for player in engine.state.turn_order():
		if _ready_heroes(engine, player).is_empty():
			return false
	return true

func pay_travel_cost(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		engine.select_cards(player, &"exhaust", "Great Forest Web: exhaust a hero to travel", _ready_heroes(engine, player), 1, 1, func(chosen: Array):
			engine.exhaust(chosen[0]))

func _ready_heroes(engine: GameEngine, player: int) -> Array:
	return engine.state.heroes(player).filter(func(c: CardState): return not c.exhausted)
