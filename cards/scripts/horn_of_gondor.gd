extends CardScript

# Attach to a hero. Restricted.
# Response: After a character is destroyed, add 1 resource to attached hero's pool.
# (after_card_left_play only runs for destroyed cards and explored locations.)

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return Attachments.heroes_with_restricted_room(engine)

func after_card_left_play(engine: GameEngine, card: CardState, gone: CardState) -> void:
	if card.zone == GameState.Zone.ATTACHED and gone.is_character() and gone.id != card.attached_to:
		engine.add_resources(engine.state.card(card.attached_to), 1)
