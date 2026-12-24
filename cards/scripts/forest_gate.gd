extends CardScript

# Response: After you travel to Forest Gate the first player may draw 2 cards.
# Drawing never hurts in this scenario, so the table takes it by itself.

const DRAW := "Draw 2 cards"

func after_travel(engine: GameEngine, _card: CardState) -> void:
	var player := engine.state.first_player
	engine.choose_option(player, &"response", "You traveled to Forest Gate. Draw 2 cards?", ["Pass", DRAW], func(choice: String):
		if choice == DRAW:
			engine.draw(player, 2)
	, {}, DRAW)
