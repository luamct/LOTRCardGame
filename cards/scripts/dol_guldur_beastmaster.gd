extends CardScript

# Forced: When Dol Guldur Beastmaster attacks, deal it 1 additional shadow card.

func when_attacks(engine: GameEngine, card: CardState, _attack: Dictionary) -> void:
	engine.combat.deal_shadow(card)
