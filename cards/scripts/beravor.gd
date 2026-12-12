extends CardScript

# Action: Exhaust Beravor to choose a player. That player draws 2 cards. Limit once per round.

func get_actions(_engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted or card.used_this_round.has("draw"):
		return PackedStringArray()
	return PackedStringArray(["draw"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	card.used_this_round["draw"] = true
	engine.choose_player(card.owner, "Choose a player to draw 2 cards", func(player: int):
		engine.draw(player, 2))
