extends CardScript

# Forced: After Hummerhorns engages you, deal 5 damage to a single hero you control.
# Shadow: Deal 1 damage to each character the defending player controls.
# (2 damage instead if this attack is undefended.)

func after_engaged(engine: GameEngine, _card: CardState, player: int) -> void:
	engine.select_cards(player, &"damage_hero", "Hummerhorns: choose a hero to take 5 damage", engine.state.heroes(player), 1, 1, func(chosen: Array):
		engine.deal_damage(chosen[0], 5)
	)

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	var amount := 2 if attack["undefended"] else 1
	for character in engine.state.characters(attack["player"]):
		engine.deal_damage(character, amount)
