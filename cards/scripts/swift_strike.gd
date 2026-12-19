extends CardScript

# Response: After a character is declared as a defender, deal 2 damage to the attacking
# enemy.

func can_play(_engine: GameEngine, _card: CardState) -> bool:
	return false

func responds_to(_engine: GameEngine, _card: CardState, trigger: StringName, _context: Dictionary) -> bool:
	return trigger == &"defender_declared"

func respond(engine: GameEngine, _card: CardState, context: Dictionary) -> void:
	engine.deal_damage(context["enemy"], 2)
