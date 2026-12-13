extends CardScript

# Action: Exhaust 1 hero you control to choose and ready a different hero.

func can_play(engine: GameEngine, card: CardState) -> bool:
	for hero in _ready_heroes(engine, card.controller):
		if not _exhausted_heroes(engine, hero).is_empty():
			return true
	return false

func play(engine: GameEngine, card: CardState) -> void:
	var payers := _ready_heroes(engine, card.controller).filter(func(h: CardState): return not _exhausted_heroes(engine, h).is_empty())
	engine.select_cards(card.controller, &"exhaust_hero", "Common Cause: exhaust one of your heroes", payers, 1, 1, func(chosen: Array):
		var cost: CardState = chosen[0]
		engine.exhaust(cost)
		engine.select_cards(card.controller, &"ready_hero", "Common Cause: ready a different hero", _exhausted_heroes(engine, cost), 1, 1, func(targets: Array):
			engine.ready_card(targets[0])))

func _ready_heroes(engine: GameEngine, player: int) -> Array:
	return engine.state.heroes(player).filter(func(h: CardState): return not h.exhausted)

func _exhausted_heroes(engine: GameEngine, other_than: CardState) -> Array:
	return engine.state.all_heroes().filter(func(h: CardState): return h.exhausted and h.id != other_than.id)
