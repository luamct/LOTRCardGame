extends CardScript

# When Revealed: Each player must search the encounter deck and discard pile for 1
# Spider card of his choice, and add it to the staging area.
# The players must find and defeat Ungoliant's Spawn to win this game.

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		engine.later(_search.bind(engine, player))
	engine.later(func(): engine.shuffle(GameState.Zone.ENCOUNTER_DECK))

func after_card_left_play(engine: GameEngine, card: CardState, gone: CardState) -> void:
	if card == engine.state.current_quest() and gone.definition.name == "Ungoliant's Spawn":
		engine.end_game(GameState.Result.VICTORY, "The players defeated Ungoliant's Spawn")

func _search(engine: GameEngine, player: int) -> void:
	var spiders: Array = []
	for zone in [GameState.Zone.ENCOUNTER_DECK, GameState.Zone.ENCOUNTER_DISCARD]:
		for card in engine.state.zone_cards(zone):
			if engine.has_trait(card, "Spider"):
				spiders.append(card)
	engine.select_cards(player, &"search_encounter", "Don't Leave the Path!: choose a Spider to add to the staging area", spiders, 1, 1, func(chosen: Array):
		engine.move_card(chosen[0], GameState.Zone.STAGING_AREA)
	)
