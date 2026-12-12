extends CardScript

# Forced: When you defeat this stage, proceed to one of the 2 "Stage 3" quests at random.

func on_defeated(engine: GameEngine, _card: CardState) -> bool:
	var options := engine.state.zone_cards(GameState.Zone.QUEST_DECK).filter(func(c: CardState):
		return (c.definition as QuestCardData).stage == 3)
	if options.is_empty():
		return false
	var chosen: CardState = options[engine.state.rng.randi_range(0, options.size() - 1)]
	for other: CardState in options:
		if other != chosen:
			engine.move_card(other, GameState.Zone.REMOVED)
	engine.log("The fork in the road leads to %s" % chosen.definition.name)
	engine.quest.advance_to(chosen)
	return true
