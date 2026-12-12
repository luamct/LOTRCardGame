extends CardScript

func setup(engine: GameEngine, _card: CardState) -> void:
	for card_name in ["Forest Spider", "Old Forest Road"]:
		var found := engine.find_in_zone(card_name, GameState.Zone.ENCOUNTER_DECK)
		if found != null:
			engine.move_card(found, GameState.Zone.STAGING_AREA)
	engine.shuffle(GameState.Zone.ENCOUNTER_DECK)
