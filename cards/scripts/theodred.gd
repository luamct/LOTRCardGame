extends CardScript

# Response: After Théodred commits to a quest, choose a hero committed to that
# quest. Add 1 resource to that hero's resource pool.

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"committed" and context["card"] == card and not _heroes(engine).is_empty()

func response_text(_engine: GameEngine, _card: CardState, _context: Dictionary) -> String:
	return "Add 1 resource to a committed hero"

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	engine.select_cards(card.controller, &"theodred", "Théodred: choose a committed hero to get 1 resource", _heroes(engine), 1, 1, func(chosen: Array):
		engine.add_resources(chosen[0], 1))

static func _heroes(engine: GameEngine) -> Array[CardState]:
	return engine.quest.committed_characters().filter(func(c: CardState): return c.is_type("Hero"))
