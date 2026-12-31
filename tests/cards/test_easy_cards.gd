extends TestCase

# The player cards marked easy in cards/catalog.json

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

func _play(card: CardState) -> String:
	return game.answer({"type": "play", "card": card.id})

func _activate(card: CardState, action: String) -> String:
	return game.answer({"type": "activate", "card": card.id, "action": action})

func _playable(card: CardState) -> bool:
	return game.engine.legal_actions(game.engine.pending.player).any(func(o: Dictionary): return o["type"] == "play" and o["card"] == card.id)

func _actions(card: CardState) -> PackedStringArray:
	return game.engine.script_of(card).get_actions(game.engine, card)

func _pay(hero_name: String, amount: int) -> void:
	game.engine.add_resources(game.hero(hero_name), amount)
	game.reopen_action_window()

# A Tactics hero to pay for Tactics cards: the fixture's deck has none
func _tactics(amount: int) -> CardState:
	var gimli := game.create("Gimli", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(gimli, amount)
	game.reopen_action_window()
	return gimli

func _to_quest_action_window() -> void:
	game.answer({"type": "pass"})
	game.advance_to_decision(&"commit")
	game.answer([])
	assert_eq(game.pending_kind(), &"action_window")
	assert_eq(game.state.phase, GameState.Phase.QUEST)

func test_aragorn_spends_a_resource_to_ready_after_committing() -> void:
	var aragorn := game.create("Aragorn", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(aragorn, 1)
	game.answer({"type": "pass"})
	game.advance_to_decision(&"commit")
	game.answer([aragorn.id])
	assert_eq(game.pending_kind(), &"response")
	assert_eq(game.engine.pending.prompt, "Aragorn committed to the quest. Spend 1 resource to ready him?")
	game.answer("Use Aragorn")
	assert_false(aragorn.exhausted)
	assert_true(aragorn.committed)
	assert_eq(aragorn.resources, 0)

func test_aragorn_without_resources_stays_exhausted() -> void:
	var aragorn := game.create("Aragorn", GameState.Zone.PLAY_AREA)
	game.answer({"type": "pass"})
	game.advance_to_decision(&"commit")
	game.answer([aragorn.id])
	assert_ne(game.pending_kind(), &"response")
	assert_true(aragorn.exhausted)

func test_denethor_moves_the_top_encounter_card_to_the_bottom() -> void:
	var denethor := game.create("Denethor", GameState.Zone.PLAY_AREA)
	game.reopen_action_window()
	var deck := game.state.zone(GameState.Zone.ENCOUNTER_DECK)
	var top: int = deck[0]
	assert_eq(_activate(denethor, "look"), "")
	assert_eq(game.pending_kind(), &"denethor")
	game.answer("Move it to the bottom")
	assert_eq(game.state.zone(GameState.Zone.ENCOUNTER_DECK).back(), top)
	assert_true(denethor.exhausted)

func test_glorfindel_heals_once_per_round() -> void:
	var glorfindel := game.create("Glorfindel", GameState.Zone.PLAY_AREA)
	game.engine.add_resources(glorfindel, 2)
	var beravor := game.hero("Beravor")
	game.engine.deal_damage(beravor, 2)
	game.reopen_action_window()
	assert_eq(_activate(glorfindel, "heal"), "")
	game.answer([beravor.id])
	assert_eq(beravor.damage, 1)
	assert_eq(glorfindel.resources, 1)
	assert_false(_actions(glorfindel).has("heal"), "limit once per round")

func test_son_of_arnor_engages_an_enemy_from_the_staging_area() -> void:
	var spider := game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	var son := game.create("Son of Arnor")
	_pay("Théodred", 3)
	assert_eq(_play(son), "")
	game.answer([spider.id])
	assert_eq(spider.zone, GameState.Zone.ENGAGED)
	assert_eq(spider.controller, 0)

func test_common_cause_trades_one_hero_for_another() -> void:
	var cause := game.create("Common Cause")
	game.reopen_action_window()
	assert_false(_playable(cause), "no exhausted hero to ready")
	var eowyn := game.hero("Éowyn")
	var beravor := game.hero("Beravor")
	game.engine.exhaust(eowyn)
	game.reopen_action_window()
	assert_eq(_play(cause), "")
	game.answer([beravor.id])
	game.answer([eowyn.id])
	assert_true(beravor.exhausted)
	assert_false(eowyn.exhausted)

func test_for_gondor_gives_attack_to_all_and_defense_to_gondor() -> void:
	var faramir := game.create("Faramir", GameState.Zone.PLAY_AREA)
	var beravor := game.hero("Beravor")
	var gondor := game.create("For Gondor!")
	_pay("Théodred", 2)
	assert_eq(_play(gondor), "")
	assert_eq(game.engine.stat(beravor, &"attack"), 2 + 1)
	assert_eq(game.engine.stat(beravor, &"defense"), 2)
	assert_eq(game.engine.stat(faramir, &"attack"), 1 + 1)
	assert_eq(game.engine.stat(faramir, &"defense"), 2 + 1)

func test_for_gondor_gives_defense_to_a_hero_with_steward_of_gondor() -> void:
	var beravor := game.hero("Beravor")
	var eowyn := game.hero("Éowyn")
	var steward := game.create("Steward of Gondor")
	assert_false(game.engine.has_trait(beravor, "Gondor"))
	game.engine.attach(steward, beravor, 0)
	assert_true(game.engine.has_trait(beravor, "Gondor"))
	assert_false(game.engine.has_trait(eowyn, "Gondor"), "only the attached hero gains it")
	assert_false(game.engine.has_trait(beravor, "Dwarf"), "only the Gondor trait is given")
	var gondor := game.create("For Gondor!")
	_pay("Théodred", 2)
	assert_eq(_play(gondor), "")
	assert_eq(game.engine.stat(beravor, &"defense"), 2 + 1)
	assert_eq(game.engine.stat(eowyn, &"defense"), 1)

func test_hero_loses_the_gondor_trait_when_steward_leaves_play() -> void:
	var beravor := game.hero("Beravor")
	var steward := game.create("Steward of Gondor")
	game.engine.attach(steward, beravor, 0)
	assert_true(game.engine.has_trait(beravor, "Gondor"))
	game.engine.discard(steward)
	assert_false(game.engine.has_trait(beravor, "Gondor"))
	var gondor := game.create("For Gondor!")
	_pay("Théodred", 2)
	assert_eq(_play(gondor), "")
	assert_eq(game.engine.stat(beravor, &"attack"), 2 + 1)
	assert_eq(game.engine.stat(beravor, &"defense"), 2)

func test_rain_of_arrows_needs_a_ranged_character_and_hits_engaged_enemies() -> void:
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var orcs := game.put_encounter("Dol Guldur Orcs", GameState.Zone.ENGAGED, 0)
	var rain := game.create("Rain of Arrows")
	_tactics(1)
	assert_false(_playable(rain), "no ranged character")
	var archer := game.create("Horseback Archer", GameState.Zone.PLAY_AREA)
	game.reopen_action_window()
	assert_eq(_play(rain), "")
	game.answer([archer.id])
	assert_true(archer.exhausted)
	assert_eq(spider.damage, 1)
	assert_eq(orcs.damage, 1)

func test_feint_stops_an_enemy_attack_this_combat() -> void:
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var feint := game.create("Feint")
	_tactics(1)
	assert_false(_playable(feint), "only in combat")
	game.answer({"type": "pass"})
	game.advance_to_phase(GameState.Phase.COMBAT)
	game.advance_to_decision(&"action_window")
	assert_eq(_play(feint), "")
	game.answer([spider.id])
	assert_true(game.engine.prevents(&"attack", spider))
	game.advance_to_phase(GameState.Phase.REFRESH)
	assert_eq(game.events_of(&"attack_prevented").size(), 1)
	assert_true(game.events_of(&"enemy_attacks").all(func(e: Dictionary): return e["enemy"] != spider.id))
	for hero in game.state.heroes(0):
		assert_eq(hero.damage, 0)
	assert_false(game.engine.prevents(&"attack", spider), "only this phase")

func test_horn_of_gondor_pays_when_a_character_is_destroyed() -> void:
	var beravor := game.hero("Beravor")
	game.engine.attach(game.create("Horn of Gondor"), beravor, 0)
	var ally := game.create("Gléowine", GameState.Zone.PLAY_AREA)
	var before := beravor.resources
	game.engine.deal_damage(ally, 2)
	assert_eq(ally.zone, GameState.Zone.DISCARD)
	game.answer({"type": "pass"})
	game.answer("Use Horn of Gondor")
	assert_eq(beravor.resources, before + 1)

func test_a_light_in_the_dark_returns_an_enemy_to_the_staging_area() -> void:
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var light := game.create("A Light in the Dark")
	_pay("Éowyn", 2)
	assert_eq(_play(light), "")
	game.answer([spider.id])
	assert_eq(spider.zone, GameState.Zone.STAGING_AREA)

func test_fortune_or_fate_brings_a_dead_hero_back() -> void:
	var beravor := game.hero("Beravor")
	game.engine.deal_damage(beravor, 4)
	assert_eq(beravor.zone, GameState.Zone.DISCARD)
	var fate := game.create("Fortune or Fate")
	_pay("Éowyn", 5)
	assert_eq(_play(fate), "")
	game.answer([beravor.id])
	assert_eq(beravor.zone, GameState.Zone.PLAY_AREA)
	assert_eq(beravor.controller, 0)
	assert_eq(beravor.damage, 0)

func test_miner_of_the_iron_hills_discards_a_condition() -> void:
	var web := game.put_encounter("Caught in a Web", GameState.Zone.STAGING_AREA)
	game.engine.attach(web, game.hero("Éowyn"))
	var miner := game.create("Miner of the Iron Hills")
	_pay("Beravor", 2)
	assert_eq(_play(miner), "")
	game.answer([web.id])
	assert_eq(web.zone, GameState.Zone.ENCOUNTER_DISCARD)

func test_radagasts_cunning_removes_an_enemy_threat_for_the_quest() -> void:
	var spider := game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	var cunning := game.create("Radagast's Cunning")
	_pay("Beravor", 1)
	assert_false(_playable(cunning), "only in the quest phase")
	_to_quest_action_window()
	var threat := game.engine.staging_threat()
	assert_eq(_play(cunning), "")
	game.answer([spider.id])
	assert_eq(game.engine.staging_threat(), threat - game.engine.stat(spider, &"threat"))
	game.advance_to_phase(GameState.Phase.TRAVEL)
	assert_false(game.engine.prevents(&"contribute_threat", spider), "only this phase")

func test_secret_paths_removes_a_location_threat_for_the_quest() -> void:
	var road := game.put_encounter("Old Forest Road", GameState.Zone.STAGING_AREA)
	var paths := game.create("Secret Paths")
	_pay("Beravor", 1)
	_to_quest_action_window()
	var threat := game.engine.staging_threat()
	assert_eq(_play(paths), "")
	game.answer([road.id])
	assert_eq(game.engine.staging_threat(), threat - game.engine.stat(road, &"threat"))
	game.advance_to_phase(GameState.Phase.TRAVEL)
	assert_false(game.engine.prevents(&"contribute_threat", road), "only this phase")
