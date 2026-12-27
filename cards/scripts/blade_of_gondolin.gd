extends CardScript

# Attach to a hero. Restricted.
# Attached hero gets +1 attack when attacking an Orc.
# Response: After attached hero attacks and destroys an enemy, place 1 progress token on
# the current quest.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return Attachments.heroes_with_restricted_room(engine)

func modify_stat(engine: GameEngine, card: CardState, target: CardState, stat: StringName) -> int:
	if stat != &"attack" or card.zone != GameState.Zone.ATTACHED or target.id != card.attached_to:
		return 0
	var attacked := engine.state.attack_target
	return 1 if attacked >= 0 and engine.has_trait(engine.state.card(attacked), "Orc") else 0

func responds_to(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> bool:
	return trigger == &"attack_destroyed" and card.zone == GameState.Zone.ATTACHED \
		and engine.state.card(card.attached_to) in context["attackers"] and engine.state.current_quest() != null

func only_helps(_engine: GameEngine, _card: CardState, _context: Dictionary) -> bool:
	return true

func respond(engine: GameEngine, _card: CardState, _context: Dictionary) -> void:
	engine.add_progress(engine.state.current_quest(), 1)
