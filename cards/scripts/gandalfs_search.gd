extends CardScript

# Action: Look at the top X cards of any player's deck, add 1 of those cards to its
# owner's hand, and return the rest to the top of the deck in any order.
# X is paid with Lore resources, chosen when the card resolves.

func can_play(engine: GameEngine, card: CardState) -> bool:
	return engine.available_resources(card.controller, card) >= 1 and not _decks(engine).is_empty()

func play(engine: GameEngine, card: CardState) -> void:
	var player := card.controller
	var look := func(owner: int, x: int):
		engine.pay(player, card, x)
		var top: Array[CardState] = []
		for card_id in engine.state.zone(GameState.Zone.DECK, owner).slice(0, x):
			top.append(engine.state.card(card_id))
		engine.select_cards(player, &"gandalfs_search", "Gandalf's Search: choose a card to add to the hand", top, 1, 1, func(chosen: Array):
			engine.move_card(chosen[0], GameState.Zone.HAND)
			top.erase(chosen[0])
			_order(engine, player, owner, top, []))
	var choose_x := func(owner: int):
		var budget := mini(engine.available_resources(player, card), engine.state.zone(GameState.Zone.DECK, owner).size())
		var options := []
		for x in range(1, budget + 1):
			options.append(str(x))
		engine.choose_option(player, &"gandalfs_search", "Gandalf's Search: choose X", options, func(choice: String): look.call(owner, int(choice)))
	engine.choose_player(player, "Gandalf's Search: whose deck do you look at?", choose_x, _decks(engine))

func _decks(engine: GameEngine) -> Array:
	return engine.state.active_players().filter(func(p: int): return not engine.state.zone(GameState.Zone.DECK, p).is_empty())

# Asks for the card to go on top, then the next, until one is left; the cards then go
# back on the deck in that order, the first chosen on top
func _order(engine: GameEngine, player: int, owner: int, left: Array[CardState], placed: Array[CardState]) -> void:
	if left.size() <= 1:
		placed.append_array(left)
		var deck := engine.state.zone(GameState.Zone.DECK, owner)
		for i in range(placed.size() - 1, -1, -1):
			deck.erase(placed[i].id)
			deck.push_front(placed[i].id)
		return
	engine.select_cards(player, &"gandalfs_search", "Gandalf's Search: choose the card to put on top next", left, 1, 1, func(chosen: Array):
		left.erase(chosen[0])
		placed.append(chosen[0])
		_order(engine, player, owner, left, placed))
