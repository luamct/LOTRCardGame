extends CardScript

# Action: Reduce your threat by 3 to give control of Wandering Took to another
# player. Raise that player's threat by 3. (Limit once per round.)

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.used_this_round.has("give") or _others(engine, card).is_empty():
		return PackedStringArray()
	return PackedStringArray(["give"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	card.used_this_round["give"] = true
	var giver := card.controller
	engine.choose_player(giver, "Give Wandering Took to which player?", func(player: int):
		engine.reduce_threat(giver, 3)
		engine.move_card(card, GameState.Zone.PLAY_AREA, false, player)
		engine.raise_threat(player, 3)
	, _others(engine, card))

func _others(engine: GameEngine, card: CardState) -> Array:
	return Array(engine.state.turn_order()).filter(func(p: int): return p != card.controller)
