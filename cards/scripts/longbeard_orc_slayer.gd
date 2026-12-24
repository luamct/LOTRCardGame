extends CardScript

# Response: After Longbeard Orc Slayer enters play, deal 1 damage to each Orc enemy
# in play.

func after_enter_play(engine: GameEngine, _card: CardState) -> void:
	for enemy in engine.state.enemies_in_play():
		if engine.has_trait(enemy, "Orc"):
			engine.deal_damage(enemy, 1)
