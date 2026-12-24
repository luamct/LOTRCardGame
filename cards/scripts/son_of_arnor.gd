extends CardScript

# Response: After Son of Arnor enters play, choose an enemy card in the staging area
# or currently engaged with another player. Engage that enemy.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"entered_play" and context["card"] == card and not targets(engine, card).is_empty()

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Engage an enemy"

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	var player := card.controller
	engine.select_cards(player, &"engage", "Son of Arnor: choose an enemy to engage", targets(engine, card), 1, 1, func(chosen: Array):
		engine.encounter.engage(chosen[0], player))

static func targets(engine: GameEngine, card: CardState) -> Array[CardState]:
	return engine.state.enemies_in_play().filter(func(c: CardState):
		return c.zone == GameState.Zone.STAGING_AREA or (c.zone == GameState.Zone.ENGAGED and c.controller != card.controller))
