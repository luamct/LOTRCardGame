extends CardScript

# When Revealed: Attach Iron Shackles to the top of the first player's deck. Counts as a
# Condition attachment with the text: "The next time a player would draw 1 or more cards
# from attached deck, discard Iron Shackles instead."
# Shadow: Resolve the 'When Revealed' effect of Iron Shackles.
# (It lies on top of the deck as an encounter card; GameEngine.draw discards it instead
# of drawing, and shuffles keep it on top.)

func when_revealed(engine: GameEngine, card: CardState) -> void:
	_shackle(engine, card)

func shadow(engine: GameEngine, card: CardState, _attack: Dictionary) -> void:
	_shackle(engine, card)

static func _shackle(engine: GameEngine, card: CardState) -> void:
	var player := engine.state.first_player
	engine.move_card(card, GameState.Zone.DECK, true, player)
	engine.log("Iron Shackles is attached to the top of player %d's deck" % (player + 1))
