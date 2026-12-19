extends CardScript

# Forced: After Misty Mountain Goblins attacks, remove 1 progress token from the current
# quest.
# Shadow: Remove 1 progress token from the current quest. (3 progress tokens instead if
# this attack is undefended.)

func after_attacks(engine: GameEngine, _card: CardState, _attack: Dictionary) -> void:
	_remove(engine, 1)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	_remove(engine, 3 if attack["undefended"] else 1)

static func _remove(engine: GameEngine, amount: int) -> void:
	var quest := engine.state.current_quest()
	if quest != null:
		engine.remove_progress(quest, amount)
