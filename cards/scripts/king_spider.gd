extends CardScript

# When Revealed: Each player must choose and exhaust 1 character he controls.
# Shadow: Defending player must choose and exhaust 1 character he controls.
# (2 characters instead if this attack is undefended.)

func when_revealed(engine: GameEngine, _card: CardState) -> void:
	for player in engine.state.turn_order():
		Encounter.exhaust_characters(engine, player, 1, "King Spider")

func shadow(engine: GameEngine, _card: CardState, attack: Dictionary) -> void:
	Encounter.exhaust_characters(engine, attack["player"], 2 if attack["undefended"] else 1, "King Spider (shadow)")
