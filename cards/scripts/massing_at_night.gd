extends CardScript

# When Revealed: Reveal X additional cards from the encounter deck. X is the number of
# players in the game.
# Shadow: Deal X shadow cards to this attacker. X is the number of players in the game.

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for i in engine.state.active_players().size():
		engine.later(engine.quest.reveal_encounter_card)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	for i in engine.state.active_players().size():
		engine.combat.deal_extra_shadow(attack)
