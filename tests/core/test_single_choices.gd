extends TestCase

# A choice with a single card to pick is still the player's click, except for what just
# happens to them (GameEngine.select_or_take)

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func _asks_only(kind: StringName, card: CardState) -> void:
	assert_eq(game.pending_kind(), kind)
	assert_eq(game.engine.pending.options, [card.id])

func _play(card: CardState) -> void:
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.reopen_action_window()
	assert_eq(game.answer({"type": "play", "card": card.id}), "")

# Leaves only this hero in play
func _last_hero(card_name: String) -> CardState:
	for hero in game.state.heroes(0):
		if hero.definition.name != card_name:
			game.engine.move_card(hero, GameState.Zone.REMOVED)
	return game.hero(card_name)

func test_the_only_ready_character_attacks_when_clicked() -> void:
	var enemy := game.setup_attack("Dol Guldur Orcs")
	game.engine.exhaust(game.hero("Éowyn"))
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"attack_target")
	game.answer([enemy.id])
	var theodred := game.hero("Théodred")
	_asks_only(&"attackers", theodred)
	assert_false(theodred.exhausted)
	assert_eq(game.answer([theodred.id]), "")
	assert_true(theodred.exhausted)
	assert_eq(enemy.damage, 2)

func test_gandalf_asks_for_the_only_enemy() -> void:
	game.clear_encounter_area()
	var enemy := game.put_encounter("Ungoliant's Spawn", GameState.Zone.STAGING_AREA)
	var gandalf := game.create("Gandalf")
	for hero in game.state.heroes(0):
		game.engine.add_resources(hero, 2)
	_play(gandalf)
	assert_eq(game.answer("Deal 4 damage to 1 enemy in play"), "")
	_asks_only(&"damage_enemy", enemy)
	game.answer([enemy.id])
	assert_eq(enemy.damage, 4)

func test_the_last_hero_takes_an_undefended_attack_when_clicked() -> void:
	game.setup_attack("Dol Guldur Orcs")
	var hero := _last_hero("Beravor")
	game.answer([])
	_asks_only(&"undefended_damage", hero)

func test_an_attachment_asks_for_its_only_host() -> void:
	var enemy := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var snare := game.create("Forest Snare")
	game.engine.add_resources(game.hero("Beravor"), 3)
	_play(snare)
	_asks_only(&"attach_target", enemy)
	assert_eq(snare.zone, GameState.Zone.HAND)
	game.answer([enemy.id])
	assert_eq(snare.attached_to, enemy.id)

func test_the_last_card_of_the_hand_is_not_discarded_by_itself() -> void:
	var hand := game.state.zone_cards(GameState.Zone.HAND, 0)
	for card: CardState in hand.slice(1):
		game.engine.move_card(card, GameState.Zone.DECK)
	game.reopen_action_window()
	game.answer({"type": "activate", "card": game.hero("Éowyn").id, "action": "discard"})
	_asks_only(&"discard", hand[0])

func test_a_response_picked_among_several_asks_for_its_only_target() -> void:
	game.clear_encounter_area()
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	var scout := game.create("Snowbourn Scout", GameState.Zone.PLAY_AREA)
	var asked := game.engine.script_of(scout).response_choice(game.engine, scout, {"card": scout})
	game.engine.pending.on_answer = func(_answer: Variant): game.engine._ask_choice(asked, false)
	game.answer({"type": "pass"})
	_asks_only(&"progress_location", road)

func test_a_loss_with_one_way_out_is_not_asked() -> void:
	game.quiet_encounter_deck()
	var beravor := _last_hero("Beravor")
	game.stack_encounter("King Spider")
	game.advance_to_phase(GameState.Phase.TRAVEL)
	assert_true(beravor.exhausted)
	assert_false(game.engine.history.any(func(entry: Dictionary): return entry["kind"] == "exhaust"))

# ---------------------------------------------------------------- Order of the enemy attacks

func _two_enemies() -> Array[CardState]:
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	game.quiet_encounter_deck()
	var enemies: Array[CardState] = [game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0),
		game.put_encounter("Dol Guldur Orcs", GameState.Zone.ENGAGED, 0)]
	return enemies

func _attacked() -> Array:
	return game.events_of(&"enemy_attacks").map(func(event: Dictionary): return event["enemy"])

func test_the_player_chooses_which_enemy_attacks_next() -> void:
	for first in 2:
		game = GameFixture.solo()
		var enemies := _two_enemies()
		assert_true(game.advance_to_decision(&"enemy_order"))
		assert_eq(game.engine.pending.options.size(), 2)
		game.answer([enemies[first].id])
		assert_eq(game.pending_kind(), &"defend")
		# The last one left attacks without a question
		game.advance_until(func(): return game.state.combat_step != &"enemy_attacks")
		assert_eq(_attacked(), [enemies[first].id, enemies[1 - first].id])

func test_an_enemy_that_cannot_attack_is_not_in_the_order() -> void:
	var enemies := _two_enemies()
	var snare := game.create("Forest Snare")
	game.engine.attach(snare, enemies[0], 0)
	assert_true(game.advance_to_decision(&"defend"))
	assert_eq(_attacked(), [enemies[1].id])
	assert_false(game.engine.history.any(func(entry: Dictionary): return entry["kind"] == "enemy_order"))
	game.advance_until(func(): return game.state.combat_step != &"enemy_attacks")
	assert_eq(_attacked(), [enemies[1].id])
	assert_eq(game.events_of(&"attack_prevented").size(), 1)
