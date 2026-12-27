extends CardScript

# Sentinel.
# Response: After Gondorian Spearman is declared as a defender, deal 1 damage to the
# attacking enemy.

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"defender_declared" and context["defender"] == card

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, _card: CardState, context: Dictionary) -> void:
	engine.deal_damage(context["enemy"], 1)
