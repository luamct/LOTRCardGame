extends CardScript

# Forced: If Wargs is dealt a shadow card with no effect, return Wargs to the staging
# area after it attacks.
# Shadow: attacking enemy gets +1 attack (+2 attack instead if this attack is undefended.)

func after_attacks(engine: GameEngine, card: CardState, _attack: Dictionary) -> void:
	if engine.state.shadow_cards(card.id).any(func(c: CardState): return c.definition.shadow == ""):
		engine.move_card(card, GameState.Zone.STAGING_AREA)

func shadow(engine: GameEngine, card: CardState, attack: Dictionary) -> void:
	engine.add_modifier(attack["enemy"], &"attack", 2 if attack["undefended"] else 1, Modifier.Duration.END_OF_PHASE, card)
