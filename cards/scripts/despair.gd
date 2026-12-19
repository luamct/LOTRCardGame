extends CardScript

# When Revealed: Remove 4 progress tokens from the current quest card. (If there are
# fewer than 4 progress tokens on the quest, remove all progress tokens from that quest.)
# Shadow: Defending character does not count its defense.

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	var quest := engine.state.current_quest()
	if quest != null:
		engine.remove_progress(quest, 4)

func shadow(_engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	attack["ignore_defense"] = true
