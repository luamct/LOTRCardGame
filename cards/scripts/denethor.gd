extends CardScript

# Action: Exhaust Denethor to look at the top card of the encounter deck. You may
# move that card to the bottom of the deck.

const BOTTOM := "Move it to the bottom"
const KEEP := "Leave it on top"

func get_actions(engine: GameEngine, card: CardState) -> PackedStringArray:
	if card.exhausted or engine.state.zone(GameState.Zone.ENCOUNTER_DECK).is_empty():
		return PackedStringArray()
	return PackedStringArray(["look"])

func activate(engine: GameEngine, card: CardState, _action: String) -> void:
	engine.exhaust(card)
	var top := engine.state.card(engine.state.zone(GameState.Zone.ENCOUNTER_DECK)[0])
	engine.emit(&"encounter_peeked", {"card": top.id, "player": card.controller})
	var prompt := "Denethor: %s is on top of the encounter deck" % top.definition.name
	engine.choose_option(card.controller, &"denethor", prompt, [BOTTOM, KEEP], func(choice: String):
		if choice == BOTTOM:
			engine.move_card(top, GameState.Zone.ENCOUNTER_DECK))
