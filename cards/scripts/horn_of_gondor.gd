extends CardScript

# Attach to a hero. Restricted.
# Response: After a character is destroyed, add 1 resource to attached hero's pool.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return Attachments.heroes_with_restricted_room(engine)

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"destroyed" and card.zone == GameState.Zone.ATTACHED and context["card"].is_character()

func response_text(engine: GameEngine, card: CardState, _context: Dictionary) -> String:
	return "Add 1 resource to %s" % engine.state.card(card.attached_to).definition.name

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, card: CardState, _context: Dictionary) -> void:
	engine.add_resources(engine.state.card(card.attached_to), 1)
