extends CardScript

# Action: Exhaust Henamarth Riversong to look at the top card of the encounter deck.

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted or engine.state.zone(GameState.Zone.ENCOUNTER_DECK).is_empty():
		return PackedStringArray()
	return PackedStringArray(["look"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	var top := engine.state.card(engine.state.zone(GameState.Zone.ENCOUNTER_DECK)[0])
	engine.emit(&"encounter_peeked", {"card": top.id, "player": card.controller})
