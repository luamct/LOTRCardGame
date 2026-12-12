extends CardScript

# Action: Choose a player. Shuffle that player's discard pile back into his deck.
# Remove Will of the West from the game.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return not _candidates(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.choose_player(card.controller, "Will of the West: shuffle whose discard pile into their deck?", func(player: int):
		for discarded in engine.state.zone_cards(GameState.Zone.DISCARD, player):
			engine.move_card(discarded, GameState.Zone.DECK)
		engine.shuffle(GameState.Zone.DECK, player)
	, _candidates(engine))
	engine.later(func(): engine.move_card(card, GameState.Zone.REMOVED))

func _candidates(engine: GameEngine) -> Array:
	return Array(engine.state.turn_order()).filter(func(p: int):
		return not engine.state.zone(GameState.Zone.DISCARD, p).is_empty())
