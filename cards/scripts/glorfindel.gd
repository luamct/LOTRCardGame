extends CardScript

# Action: Pay 1 resource from Glorfindel's pool to heal 1 damage on any character.
# (Limit once per round.)

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.resources < 1 or card.used_this_round.has("heal") or _damaged(engine).is_empty():
		return PackedStringArray()
	return PackedStringArray(["heal"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.add_resources(card, -1)
	card.used_this_round["heal"] = true
	engine.select_cards(card.controller, &"heal", "Glorfindel: heal 1 damage on a character", _damaged(engine), 1, 1, func(chosen: Array):
		engine.heal(chosen[0], 1))

func _damaged(engine: GameEngine) -> Array:
	return engine.state.all_characters().filter(func(c: CardState): return c.damage > 0)
