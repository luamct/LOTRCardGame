extends CardScript

# Sentinel.
# Response: After Aragorn commits to a quest, spend 1 resource from his resource pool
# to ready him.
# (Sentinel only matters with more than one player and is not implemented yet.)

const READY := "Spend 1 resource to ready Aragorn"
const SKIP := "Stay exhausted"

func after_committed(engine: GameEngine, card: CardState) -> void:
	if card.resources < 1 or not card.exhausted:
		return
	engine.choose_option(card.controller, &"aragorn", "Aragorn committed to the quest", [READY, SKIP], func(choice: String):
		if choice == READY:
			engine.add_resources(card, -1)
			engine.ready_card(card))
