extends CardScript

# When Revealed: Each player must choose 1 character currently committed to a quest,
# and remove that character from the quest. (The chosen character does not ready.)

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		var committed := engine.quest.committed_characters().filter(func(c: CardState): return c.controller == player)
		engine.select_cards(player, &"remove_from_quest", "Black Forest Bats: remove one of your characters from the quest", committed, 1, 1, func(chosen: Array):
			engine.quest.remove_from_quest(chosen[0]))
