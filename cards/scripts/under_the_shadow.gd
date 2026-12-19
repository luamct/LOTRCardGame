extends CardScript

# When Revealed: Until the end of the phase, raise the total threat in the staging area
# by X, where X is the number of players in the game.
# Shadow: Defending player raises his threat by the number of enemies with which he is
# engaged.

func when_revealed(engine: GameEngine, card: CardState) -> void:
	var quest := engine.state.current_quest()
	if quest != null:
		engine.add_modifier(quest, &"staging_threat", engine.state.active_players().size(), Modifier.Duration.END_OF_PHASE, card)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	var player: int = attack["player"]
	engine.raise_threat(player, engine.state.engaged(player).size())
