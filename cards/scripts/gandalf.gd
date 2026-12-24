extends CardScript

# At the end of the round, discard Gandalf from play.
# Response: After Gandalf enters play, (choose 1): draw 3 cards, deal 4 damage to 1
# enemy in play, or reduce your threat by 5.

const DRAW := "Draw 3 cards"
const DAMAGE := "Deal 4 damage to 1 enemy in play"
const THREAT := "Reduce your threat by 5"

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"entered_play" and context["card"] == card

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Draw 3 cards, deal 4 damage to an enemy or reduce your threat by 5"

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	var options := [DRAW, THREAT]
	if not engine.state.enemies_in_play().is_empty():
		options.insert(1, DAMAGE)
	var player := card.controller
	engine.choose_option(player, &"gandalf", "Gandalf: choose 1", options, func(choice: String):
		match choice:
			DRAW:
				engine.draw(player, 3)
			THREAT:
				engine.reduce_threat(player, 5)
			DAMAGE:
				engine.select_cards(player, &"damage_enemy", "Deal 4 damage to an enemy", engine.state.enemies_in_play(), 1, 1, func(chosen: Array):
					engine.deal_damage(chosen[0], 4))
	)

func end_of_round(engine: GameEngine, card: CardState) -> void:
	engine.discard(card)
