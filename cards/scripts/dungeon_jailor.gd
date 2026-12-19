extends CardScript

# Forced: If Dungeon Jailor is in the staging area after the players have just quested
# unsuccessfully, shuffle 1 unclaimed objective card from the staging area back into the
# encounter deck.

func on_trigger(engine: GameEngine, card: CardState, trigger: StringName, _context: Dictionary) -> void:
	if trigger != &"quest_failed" or card.zone != GameState.Zone.STAGING_AREA:
		return
	var objectives := engine.state.zone_cards(GameState.Zone.STAGING_AREA).filter(func(c: CardState): return c.is_type("Objective"))
	if objectives.is_empty():
		return
	engine.select_cards(engine.state.first_player, &"jailor", "Dungeon Jailor: choose an objective to shuffle into the encounter deck", objectives, 1, 1, func(chosen: Array):
		engine.move_card(chosen[0], GameState.Zone.ENCOUNTER_DECK)
		engine.shuffle(GameState.Zone.ENCOUNTER_DECK))
