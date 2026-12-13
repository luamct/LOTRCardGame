extends CardScript

# While Thalin is committed to a quest, deal 1 damage to each enemy as it is revealed
# by the encounter deck.

func on_trigger(engine: GameEngine, card: CardState, trigger: StringName, context: Dictionary) -> void:
	var revealed: CardState = context.get("card")
	if trigger == &"revealed" and card.committed and revealed.is_type("Enemy") and revealed.zone == GameState.Zone.STAGING_AREA:
		engine.deal_damage(revealed, 1)
