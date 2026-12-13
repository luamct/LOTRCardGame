extends CardScript

# Action: Choose a character. Heal all damage from that character.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return not _damaged(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"heal", "Lore of Imladris: heal all damage from a character", _damaged(engine), 1, 1, func(chosen: Array):
		engine.heal(chosen[0], chosen[0].damage))

func _damaged(engine: GameEngine) -> Array:
	return engine.state.all_characters().filter(func(c: CardState): return c.damage > 0)
