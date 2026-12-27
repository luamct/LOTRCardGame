extends CardScript

# Response: After Longbeard Orc Slayer enters play, deal 1 damage to each Orc enemy
# in play.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"entered_play" and context["card"] == card and not _orcs(engine).is_empty()

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Deal 1 damage to each Orc enemy in play"

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, _card: CardState, _context: Dictionary) -> void:
	for enemy in _orcs(engine):
		engine.deal_damage(enemy, 1)

static func _orcs(engine: GameEngine) -> Array[CardState]:
	return engine.state.enemies_in_play().filter(func(c: CardState): return engine.has_trait(c, "Orc"))
