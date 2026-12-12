extends CardScript

# Action: Reduce one player's threat by 6, or reduce each player's threat by 2.

const ONE := "Reduce one player's threat by 6"
const EACH := "Reduce each player's threat by 2"

func play(engine: GameEngine, card: CardState) -> void:
	engine.choose_option(card.controller, &"galadhrims_greeting", "The Galadhrim's Greeting", [ONE, EACH], func(choice: String):
		if choice == ONE:
			engine.choose_player(card.controller, "Reduce whose threat by 6?", func(player: int):
				engine.reduce_threat(player, 6))
		else:
			for player in engine.state.turn_order():
				engine.reduce_threat(player, 2)
	)
