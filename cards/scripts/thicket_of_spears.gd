extends CardScript

# You must use resources from 3 different heroes' pools to pay for this card.
# Action: Choose a player. That player's engaged enemies cannot attack that player this
# phase.

func valid_payment(_engine: GameEngine, _card: CardState, payment: Dictionary) -> bool:
	return payment.size() >= 3

func play(engine: GameEngine, card: CardState) -> void:
	engine.choose_player(card.controller, "Thicket of Spears: whose engaged enemies cannot attack this phase?", func(player: int):
		for enemy in engine.state.engaged(player):
			engine.add_prevention(enemy, &"attack", Modifier.Duration.END_OF_PHASE, card))
