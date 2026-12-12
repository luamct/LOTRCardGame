extends CardScript

# Attach to a hero. Action: Discard a card from your hand to give attached hero
# +1 defense or +1 willpower until the end of the phase. Limit 3 times per phase.

func attach_targets(engine: GameEngine, _card: CardState) -> Array[CardState]:
	return engine.state.all_heroes()

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.used_this_phase.get("uses", 0) >= 3 or engine.state.zone(GameState.Zone.HAND, card.controller).is_empty():
		return PackedStringArray()
	return PackedStringArray(["willpower", "defense"])

func activate(engine: GameEngine, card: CardState, action: String) -> void:
	card.used_this_phase["uses"] = card.used_this_phase.get("uses", 0) + 1
	var host := engine.state.card(card.attached_to)
	var hand := engine.state.zone_cards(GameState.Zone.HAND, card.controller)
	engine.select_cards(card.controller, &"discard", "Protector of Lórien: discard a card for +1 %s" % action, hand, 1, 1, func(chosen: Array):
		engine.discard(chosen[0])
		engine.add_modifier(host, StringName(action), 1, Modifier.Duration.END_OF_PHASE, card)
	)
