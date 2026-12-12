extends CardScript

# When Revealed: Each enemy and each location currently in the staging area gets +1
# threat until the end of the phase. If there are no cards in the staging area,
# Driven by Shadow gains surge.
# Shadow: Choose and discard 1 attachment from the defending character. (If this
# attack is undefended, discard all attachments you control.)

func when_revealed(engine: GameEngine, card: CardState) -> void:
	var staging := engine.state.zone_cards(GameState.Zone.STAGING_AREA)
	if staging.is_empty():
		engine.log("Driven by Shadow gains surge")
		engine.quest.reveal_encounter_card()
		return
	for target in staging:
		engine.add_modifier(target, &"threat", 1, Modifier.Duration.END_OF_PHASE, card)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	var player: int = attack["player"]
	if attack["undefended"]:
		for attachment in engine.state.zone_cards(GameState.Zone.ATTACHED):
			if attachment.controller == player:
				engine.discard(attachment)
		return
	var defender: CardState = attack["defender"]
	engine.select_cards(player, &"discard_attachment", "Driven by Shadow: discard an attachment from the defender",
		engine.state.attachments(defender.id), 1, 1, func(chosen: Array):
			engine.discard(chosen[0]))
