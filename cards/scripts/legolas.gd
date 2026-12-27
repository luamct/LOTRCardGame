extends CardScript

# Ranged.
# Response: After Legolas participates in an attack that destroys an enemy, place 2
# progress tokens on the current quest.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"attack_destroyed" and card in context["attackers"] and engine.state.current_quest() != null

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, _card: CardState, _context: Dictionary) -> void:
	engine.add_progress(engine.state.current_quest(), 2)
