extends CardScript

# Action: Choose a hero in any player's discard pile. Put that card into play, under
# its owner's control.

func can_play(engine: GameEngine, _card: CardState) -> bool:
	return not _fallen_heroes(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	engine.select_cards(card.controller, &"fortune_or_fate", "Fortune or Fate: put a hero back into play", _fallen_heroes(engine), 1, 1, func(chosen: Array):
		engine.put_into_play(chosen[0], chosen[0].owner))

func _fallen_heroes(engine: GameEngine) -> Array:
	var heroes := []
	for player in engine.state.active_players():
		heroes.append_array(engine.state.zone_cards(GameState.Zone.DISCARD, player).filter(func(c: CardState): return c.is_type("Hero")))
	return heroes
