extends CardScript

# When Revealed: The player with the highest threat level attaches this card to one
# of his heroes. (Counts as a Condition attachment with the text: "Attached hero
# does not ready during the refresh phase unless you pay 2 resources from that
# hero's pool.") Ties go to the first of them in turn order.

const PAY := "Pay 2 resources"
const STAY := "Stay exhausted"

func when_revealed(engine: GameEngine, card: CardState) -> void:
	var target := -1
	for player in engine.state.turn_order():
		if target < 0 or engine.state.players[player].threat > engine.state.players[target].threat:
			target = player
	engine.select_cards(target, &"attach_target", "Caught in a Web: choose one of your heroes", engine.state.heroes(target), 1, 1, func(chosen: Array):
		engine.attach(card, chosen[0])
	)

func before_refresh(engine: GameEngine, card: CardState) -> void:
	var host := engine.state.card(card.attached_to)
	if not host.exhausted:
		return
	engine.keep_exhausted[host.id] = true
	if host.resources < 2:
		return
	var prompt := "Caught in a Web: pay 2 resources from %s to ready it?" % host.definition.name
	engine.choose_option(host.controller, &"caught_in_a_web", prompt, [PAY, STAY], func(choice: String):
		if choice == PAY:
			engine.add_resources(host, -2)
			engine.keep_exhausted.erase(host.id)
	)
