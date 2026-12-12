extends CardScript

# When Revealed: The first player chooses 1 character currently committed to a quest.
# Deal 2 damage to that character.
# Shadow: Attacking enemy gets +1 attack. (+3 attack instead if this attack is undefended.)

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	engine.select_cards(engine.state.first_player, &"damage_character", "Dol Guldur Orcs: choose a committed character to take 2 damage",
		engine.quest.committed_characters(), 1, 1, func(chosen: Array):
			engine.deal_damage(chosen[0], 2))

func shadow(engine: GameEngine, card: CardState, attack: Dictionary) -> void:
	engine.add_modifier(attack["enemy"], &"attack", 3 if attack["undefended"] else 1, Modifier.Duration.END_OF_PHASE, card)
