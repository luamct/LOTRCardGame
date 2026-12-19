extends CardScript

# Attach to a hero. Attached hero gets -1 willpower.
# Response: Exhaust Dark Knowledge to look at 1 shadow card that was just dealt to an
# enemy attacking you.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.state.all_heroes()

func modify_stat(_engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat == &"willpower" and card.zone == GameState.Zone.ATTACHED and target.id == card.attached_to:
		return -1
	return 0

func responds_to(_engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"shadow_dealt" and card.zone == GameState.Zone.ATTACHED and not card.exhausted \
		and context["enemy"].zone == GameState.Zone.ENGAGED and context["enemy"].controller == card.controller

func respond(engine: GameEngine, card: CardState, context: Dictionary) -> void:
	engine.exhaust(card)
	engine.emit(&"shadow_peeked", {"card": context["card"].id, "player": card.controller})
