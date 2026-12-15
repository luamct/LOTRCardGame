extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func test_each_hero_gains_one_resource() -> void:
	for hero in game.state.heroes(0):
		assert_eq(hero.resources, 1, str(hero))
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	for hero in game.state.heroes(0):
		assert_eq(hero.resources, 2, str(hero))

func test_resource_phase_draws_one_card() -> void:
	game.advance_to_phase(GameState.Phase.REFRESH, 1)
	var before := game.state.zone(GameState.Zone.DECK, 0).size()
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_eq(game.state.zone(GameState.Zone.DECK, 0).size(), before - 1)

func _play_option(card: CardState) -> Dictionary:
	return {"type": "play", "card": card.id}

func _options_include(card: CardState) -> bool:
	return game.engine.pending.options.any(func(o): return o.get("card", -1) == card.id and o["type"] == "play")

func test_ally_needs_resources_of_its_sphere() -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	var ally := _ally_in_hand_costing_more_than(1)
	assert_not_null(ally, "deck should have an ally costing 2+")
	assert_false(_options_include(ally), "%s should not be playable with 1 resource" % ally)
	assert_ne(game.answer(_play_option(ally)), "", "engine accepted an unaffordable card")

func test_play_ally_with_auto_payment() -> void:
	var hero := game.state.heroes(0)[0]
	var ally := _put_ally_of_sphere_in_hand(hero.definition.sphere)
	game.engine.add_resources(hero, 5)
	game.advance_to_phase(GameState.Phase.PLANNING)
	var cost := game.engine.stat(ally, &"cost")
	var before := game.engine.available_resources(0, ally)
	assert_eq(game.answer(_play_option(ally)), "")
	assert_eq(ally.zone, GameState.Zone.PLAY_AREA)
	assert_eq(game.engine.available_resources(0, ally), before - cost)

func test_payment_spread_over_heroes_of_the_same_sphere() -> void:
	var hero := game.state.heroes(0)[0]
	var ally := _put_ally_of_sphere_in_hand(hero.definition.sphere)
	var cost := game.engine.stat(ally, &"cost")
	# Only enough when combined with the resource gained this round
	game.engine.add_resources(hero, cost - 1)
	game.advance_to_phase(GameState.Phase.PLANNING)
	assert_eq(game.answer(_play_option(ally)), "")
	assert_eq(hero.resources, 0)

func test_explicit_payment_must_match_cost() -> void:
	var hero := game.state.heroes(0)[0]
	var ally := _put_ally_of_sphere_in_hand(hero.definition.sphere)
	game.engine.add_resources(hero, 5)
	game.advance_to_phase(GameState.Phase.PLANNING)
	var answer := _play_option(ally)
	answer["payment"] = {hero.id: 1 + game.engine.stat(ally, &"cost")}
	assert_ne(game.answer(answer), "")
	assert_eq(ally.zone, GameState.Zone.HAND)

func test_unique_ally_cannot_be_played_twice() -> void:
	var hero := game.state.heroes(0)[0]
	var ally := _put_ally_of_sphere_in_hand(hero.definition.sphere, true)
	if ally == null:
		return
	var copy := game.card_named(ally.definition.name, GameState.Zone.DECK, 0)
	if copy == null:
		return
	game.engine.move_card(copy, GameState.Zone.HAND)
	game.engine.add_resources(hero, 20)
	game.advance_to_phase(GameState.Phase.PLANNING)
	assert_eq(game.answer(_play_option(ally)), "")
	assert_false(_options_include(copy))

func _ally_in_hand_costing_more_than(amount: int) -> CardState:
	for card in game.state.zone_cards(GameState.Zone.DECK, 0) + game.state.zone_cards(GameState.Zone.HAND, 0):
		if card.is_type("Ally") and card.definition.cost > amount and card.definition.sphere != "Neutral":
			if card.zone == GameState.Zone.DECK:
				game.engine.move_card(card, GameState.Zone.HAND)
			return card
	return null

func _put_ally_of_sphere_in_hand(sphere: String, unique: bool = false) -> CardState:
	for card in game.state.zone_cards(GameState.Zone.DECK, 0):
		if card.is_type("Ally") and card.definition.sphere == sphere and card.definition.is_unique == unique:
			game.engine.move_card(card, GameState.Zone.HAND)
			return card
	return null

func test_blocker_says_a_unique_card_is_already_in_play() -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	var first := game.create("Steward of Gondor", GameState.Zone.HAND)
	var target := game.state.heroes(0)[0]
	game.engine.attach(first, target)
	var second := game.create("Steward of Gondor", GameState.Zone.HAND)
	for hero in game.state.heroes(0):
		game.engine.add_resources(hero, 5)
	var why := game.engine.play_blocker(0, second)
	assert_true(why.contains("unique"), why)
	assert_false(game.engine.can_play(0, second))

func test_blocker_names_the_cost_and_the_resources() -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	var ally := _ally_in_hand_costing_more_than(1)
	assert_not_null(ally)
	var why := game.engine.play_blocker(0, ally)
	assert_true(why.contains("costs %d" % game.engine.stat(ally, &"cost")), why)
	assert_true(why.contains(ally.definition.sphere), why)

func test_blocker_is_empty_when_the_card_can_be_played() -> void:
	var hero := game.state.heroes(0)[0]
	var ally := _put_ally_of_sphere_in_hand(hero.definition.sphere)
	game.engine.add_resources(hero, 5)
	game.advance_to_phase(GameState.Phase.PLANNING)
	assert_eq(game.engine.play_blocker(0, ally), "")

func test_blocker_says_allies_wait_for_planning() -> void:
	var hero := game.state.heroes(0)[0]
	var ally := _put_ally_of_sphere_in_hand(hero.definition.sphere)
	game.engine.add_resources(hero, 5)
	game.advance_to_phase(GameState.Phase.QUEST)
	assert_true(game.engine.play_blocker(0, ally).contains("planning phase"))

func _heroes_with(resources: Array) -> Array[CardState]:
	var heroes := game.state.heroes(0)
	for i in heroes.size():
		game.engine.add_resources(heroes[i], resources[i] - heroes[i].resources)
	return heroes

func test_payment_options_list_every_split_of_a_neutral_cost() -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	var heroes := _heroes_with([2, 2, 2])
	var gandalf := game.create("Gandalf", GameState.Zone.HAND)
	var options := game.engine.payment_options(0, gandalf)
	# 5 out of three heroes with 2 each: one hero pays 1, the others 2
	assert_eq(options.size(), 3)
	for payment in options:
		var total := 0
		for hero_id in payment:
			total += payment[hero_id]
		assert_eq(total, 5)
	assert_eq(game.engine._validate_payment(0, gandalf, options[0]), "")

func test_best_payment_keeps_the_hand_playable() -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	var heroes := _heroes_with([3, 3, 3])
	for card_id in game.state.zone(GameState.Zone.HAND, 0).duplicate():
		game.engine.move_card(game.state.card(card_id), GameState.Zone.DISCARD)
	var gandalf := game.create("Gandalf", GameState.Zone.HAND)
	var keep := heroes[1]
	var test_of_will := game.create("A Test of Will", GameState.Zone.HAND)
	assert_eq(keep.definition.sphere, test_of_will.definition.sphere, "the second hero should be Spirit")
	game.engine.add_resources(keep, 1 - keep.resources)
	# Gandalf can't leave the Spirit hero its only resource with 3 + 3 + 1: the best
	# payment takes the other 6 minus one, and keeps A Test of Will playable
	var best: Dictionary = game.engine.payment_options(0, gandalf)[0]
	assert_eq(int(best.get(keep.id, 0)), 0, str(best))

func test_picked_resources_are_spent_first() -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	var heroes := _heroes_with([3, 3, 3])
	var gandalf := game.create("Gandalf", GameState.Zone.HAND)
	var picked := {heroes[2].id: 3}
	for payment in game.engine.payment_options(0, gandalf, picked):
		assert_eq(int(payment.get(heroes[2].id, 0)), 3, str(payment))

func test_more_picked_than_needed_pays_only_from_the_picked() -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	var heroes := _heroes_with([3, 3, 3])
	var gandalf := game.create("Gandalf", GameState.Zone.HAND)
	var picked := {heroes[1].id: 3, heroes[2].id: 3}
	var options := game.engine.payment_options(0, gandalf, picked)
	assert_false(options.is_empty())
	for payment in options:
		assert_false(payment.has(heroes[0].id), str(payment))
