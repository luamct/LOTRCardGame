extends TestCase

# The last player cards of the core set: Sentinel and Ranged, defending together,
# attacking into the staging area, paying from three heroes, looking at decks and shadows

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func _play(card: CardState) -> String:
	game.reopen_action_window()
	return game.answer({"type": "play", "card": card.id})

# Goes to the combat phase with `enemy_name` engaged and `shadow_name` as its shadow card
func _to_combat(enemy_name: String, shadow_name: String = "Forest Gate") -> CardState:
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	var enemy := game.put_encounter(enemy_name, GameState.Zone.ENGAGED, 0)
	game.stack_encounter(shadow_name)
	game.advance_to_phase(GameState.Phase.COMBAT)
	return enemy

func test_gondorian_spearman_damages_the_enemy_it_defends_against() -> void:
	var spearman := game.create("Gondorian Spearman", GameState.Zone.PLAY_AREA)
	var spider := game.setup_attack("Forest Spider")
	game.answer([spearman.id])
	assert_eq(game.pending_kind(), &"response")
	game.answer("Use Gondorian Spearman")
	assert_eq(spider.damage, 1)

func test_sentinel_defends_for_another_player() -> void:
	game = GameFixture.multi(2)
	game.advance_to_phase(GameState.Phase.PLANNING)
	var spearman := game.create("Gondorian Spearman", GameState.Zone.PLAY_AREA, 1)
	var guard := game.create("Guard of the Citadel", GameState.Zone.PLAY_AREA, 1)
	var defenders := game.engine.combat.possible_defenders(0)
	assert_true(spearman in defenders)
	assert_false(guard in defenders)

func test_ranged_attacks_an_enemy_engaged_with_another_player() -> void:
	game = GameFixture.multi(2)
	game.advance_to_phase(GameState.Phase.PLANNING)
	var archer := game.create("Horseback Archer", GameState.Zone.PLAY_AREA, 1)
	var guard := game.create("Guard of the Citadel", GameState.Zone.PLAY_AREA, 1)
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var attackers := game.engine.combat.possible_attackers(1, spider)
	assert_true(archer in attackers)
	assert_false(guard in attackers)
	assert_true(spider in game.engine.combat.attack_targets(1))

func test_thicket_of_spears_needs_three_heroes_to_pay() -> void:
	var legolas := game.create("Legolas", GameState.Zone.PLAY_AREA)
	var gimli := game.create("Gimli", GameState.Zone.PLAY_AREA)
	var thicket := game.create("Thicket of Spears")
	game.engine.add_resources(legolas, 3)
	assert_ne(game.engine.play_blocker(0, thicket), "")
	game.engine.add_resources(legolas, -2)
	game.engine.add_resources(gimli, 1)
	var thalin := game.create("Thalin", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(thalin, 1)
	assert_eq(game.engine.play_blocker(0, thicket), "")
	for payment in game.engine.payment_options(0, thicket):
		assert_eq(payment.size(), 3)

func test_thicket_of_spears_stops_the_engaged_enemies_attacks() -> void:
	for hero_name in ["Legolas", "Gimli", "Thalin"]:
		game.engine.add_resources(game.create(hero_name, GameState.Zone.PLAY_AREA), 1)
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	assert_eq(_play(game.create("Thicket of Spears")), "")
	assert_true(game.engine.prevents(&"attack", spider))

func test_blade_of_gondolin_adds_attack_against_orcs() -> void:
	var theodred := game.hero("Théodred")
	game.engine.attach(game.create("Blade of Gondolin"), theodred, 0)
	var orcs := game.put_encounter("Dol Guldur Orcs", GameState.Zone.ENGAGED, 0)
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var printed := theodred.definition.attack
	game.state.attack_target = orcs.id
	assert_eq(game.engine.stat(theodred, &"attack"), printed + 1)
	game.state.attack_target = spider.id
	assert_eq(game.engine.stat(theodred, &"attack"), printed)
	game.state.attack_target = -1

func test_blade_of_gondolin_places_progress_after_a_kill() -> void:
	game.engine.attach(game.create("Blade of Gondolin"), game.hero("Théodred"), 0)
	var enemy := game.setup_attack("East Bight Patrol")
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"attack_target")
	game.answer([enemy.id])
	var quest := game.state.current_quest()
	var progress := quest.progress
	game.answer([game.hero("Théodred").id, game.hero("Éowyn").id])
	assert_eq(game.pending_kind(), &"response")
	game.answer("Use Blade of Gondolin")
	assert_eq(quest.progress, progress + 1)

func test_gandalfs_search_takes_one_card_and_orders_the_rest() -> void:
	var beravor := game.hero("Beravor")
	game.engine.add_resources(beravor, 3 - beravor.resources)
	var deck := game.state.zone(GameState.Zone.DECK, 0)
	var top: Array = deck.slice(0, 3)
	assert_eq(_play(game.create("Gandalf's Search")), "")
	assert_eq(game.engine.pending.options, ["1", "2", "3"])
	game.answer("3")
	assert_eq(beravor.resources, 0)
	assert_eq(game.answer([top[1]]), "")
	assert_eq(game.state.card(top[1]).zone, GameState.Zone.HAND)
	game.answer([top[2]])
	assert_eq(game.state.zone(GameState.Zone.DECK, 0).slice(0, 2), [top[2], top[0]])

func test_dark_knowledge_looks_at_a_shadow_card() -> void:
	var knowledge := game.create("Dark Knowledge")
	game.engine.attach(knowledge, game.hero("Beravor"), 0)
	assert_eq(game.engine.stat(game.hero("Beravor"), &"willpower"), game.hero("Beravor").definition.willpower - 1)
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	game.advance_to_decision(&"response")
	game.answer("Use Dark Knowledge")
	assert_true(knowledge.exhausted)
	assert_eq(game.events_of(&"shadow_peeked").size(), 1)

func test_dunhere_attacks_alone_into_the_staging_area() -> void:
	var dunhere := game.create("Dúnhere", GameState.Zone.PLAY_AREA)
	game.advance_to_phase(GameState.Phase.COMBAT)
	game.clear_encounter_area()
	var hummerhorns := game.put_encounter("Hummerhorns", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"attack_target")
	assert_true(hummerhorns.id in game.engine.pending.options)
	assert_eq(game.engine.combat.possible_attackers(0, hummerhorns), [dunhere])
	game.answer([hummerhorns.id])
	game.answer([dunhere.id])
	assert_true(dunhere.exhausted)
	var damage := dunhere.definition.attack + 1 - hummerhorns.definition.defense
	if damage >= hummerhorns.definition.hit_points:
		assert_ne(hummerhorns.zone, GameState.Zone.STAGING_AREA)
	else:
		assert_eq(hummerhorns.damage, damage)

func test_quick_strike_attacks_at_once() -> void:
	var legolas := game.create("Legolas", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(legolas, 1)
	var patrol := game.put_encounter("East Bight Patrol", GameState.Zone.ENGAGED, 0)
	assert_eq(_play(game.create("Quick Strike")), "")
	game.answer([legolas.id])
	game.answer([patrol.id])
	assert_true(legolas.exhausted)
	assert_true(patrol.zone != GameState.Zone.ENGAGED or patrol.damage > 0)

func test_stand_together_lets_a_player_declare_many_defenders() -> void:
	var king := _to_combat("King Spider")
	game.engine.add_resources(game.create("Legolas", GameState.Zone.PLAY_AREA), 1)
	assert_eq(_play(game.create("Stand Together")), "")
	assert_true(game.state.players[0].used_this_phase.has(CombatRules.STAND_TOGETHER))
	game.advance_to_decision(&"defend")
	assert_true(game.engine.pending.max_count > 1)
	var beravor := game.hero("Beravor")
	var eowyn := game.hero("Éowyn")
	game.answer([beravor.id, eowyn.id])
	var damage := game.engine.stat(king, &"attack") - beravor.definition.defense - eowyn.definition.defense
	if damage > 0:
		assert_eq(game.pending_kind(), &"defender_damage")
		game.answer([eowyn.id])
		assert_eq(eowyn.damage, damage)
	assert_eq(beravor.damage, 0)
