extends CardScript

# Action: Choose a player. That player may declare any number of his eligible characters
# as defenders against each enemy attacking him this phase.

func play(engine: GameEngine, card: CardState) -> void:
	engine.choose_player(card.controller, "Stand Together: who may declare any number of defenders this phase?", func(player: int):
		engine.state.players[player].used_this_phase[CombatRules.STAND_TOGETHER] = true
		engine.log("Stand Together: player %d may declare any number of defenders this phase" % (player + 1)))
