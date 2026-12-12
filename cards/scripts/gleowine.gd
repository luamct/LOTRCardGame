extends CardScript

# Action: Exhaust Gléowine to choose a player. That player draws 1 card.

func get_actions(_engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted:
		return PackedStringArray()
	return PackedStringArray(["draw"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	engine.choose_player(card.controller, "Choose a player to draw 1 card", func(player: int):
		engine.draw(player, 1))
