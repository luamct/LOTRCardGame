extends CardScript

# Response: After Théodred commits to a quest, choose a hero committed to that
# quest. Add 1 resource to that hero's resource pool.

func after_committed(engine: GameEngine, card: CardState) -> void:
	var heroes := engine.quest.committed_characters().filter(func(c: CardState): return c.is_type("Hero"))
	engine.select_cards(card.controller, &"theodred", "Théodred: choose a committed hero to get 1 resource", heroes, 1, 1, func(chosen: Array):
		engine.add_resources(chosen[0], 1)
	)
