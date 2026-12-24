extends CardScript

# Travel: Reveal the top card of the encounter deck and add it to the staging area to travel here.
# Response: After Mountains of Mirkwood leaves play as an explored location, each
# player may search the top 5 cards of his deck for 1 card and add it to his hand.
# Shuffle the rest of the searched cards back into their owners' decks.

func can_travel(engine: GameEngine, _card: CardState) -> bool:
	return not engine.state.zone(GameState.Zone.ENCOUNTER_DECK).is_empty()

func pay_travel_cost(engine: GameEngine, _card: CardState) -> void:
	engine.quest.reveal_encounter_card()

func after_explored(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		var top := engine.state.zone_cards(GameState.Zone.DECK, player).slice(0, 5)
		engine.select_cards(player, &"search_deck", "Mountains of Mirkwood: you may take 1 of the top 5 cards of your deck", top, 0, 1, func(chosen: Array):
			if not chosen.is_empty():
				engine.move_card(chosen[0], GameState.Zone.HAND)
			engine.shuffle(GameState.Zone.DECK, player))
