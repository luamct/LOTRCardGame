extends TestCase

# Encounter cards of the core set's other scenarios (Journey Along the Anduin, Escape
# from Dol Guldur): the fixture creates them on the spot

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	game.quiet_encounter_deck()

# Reveals `card_name` during staging, with no one committed
func _reveal(card_name: String) -> CardState:
	var card := game.stack_encounter(card_name)
	game.advance_to_decision(&"commit")
	game.answer([])
	game.advance_until(func(): return card.zone != GameState.Zone.ENCOUNTER_DECK and card.zone != GameState.Zone.SET_ASIDE)
	return card

func _to_combat(enemy_name: String, shadow_name: String = "Forest Gate") -> CardState:
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	var enemy := game.put_encounter(enemy_name, GameState.Zone.ENGAGED, 0)
	game.stack_encounter(shadow_name)
	return enemy

func _quest_with_progress(amount: int) -> CardState:
	var quest := game.state.current_quest()
	game.engine.add_progress(quest, amount)
	return quest

func test_marsh_adder_raises_threat_when_it_attacks() -> void:
	_to_combat("Marsh Adder")
	var threat := game.state.players[0].threat
	game.advance_to_decision(&"defend")
	assert_eq(game.state.players[0].threat, threat + 1)

# Its single quest point means the token explores it at once
func test_the_brown_lands_gets_progress_on_arrival() -> void:
	var lands := game.put_encounter("The Brown Lands", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"travel")
	game.answer([lands.id])
	assert_eq(game.events_of(&"progress_changed").back()["card"], lands.id)
	assert_eq(lands.zone, GameState.Zone.ENCOUNTER_DISCARD)

func test_misty_mountain_goblins_remove_progress_after_attacking() -> void:
	_to_combat("Misty Mountain Goblins")
	var quest := _quest_with_progress(3)
	game.advance_to_decision(&"defend")
	game.answer([game.hero("Beravor").id])
	game.advance_to_phase(GameState.Phase.REFRESH)
	assert_eq(quest.progress, 2)

func test_misty_mountain_goblins_shadow_removes_three_when_undefended() -> void:
	_to_combat("Forest Spider", "Misty Mountain Goblins")
	var quest := _quest_with_progress(4)
	game.advance_to_decision(&"defend")
	game.answer([])
	game.advance_to_phase(GameState.Phase.REFRESH)
	assert_eq(quest.progress, 1)

func test_gladden_fields_adds_a_point_of_threat_in_refresh() -> void:
	game.put_encounter("Gladden Fields", GameState.Zone.ACTIVE_LOCATION)
	game.advance_to_phase(GameState.Phase.COMBAT)
	game.clear_encounter_area()
	game.put_encounter("Gladden Fields", GameState.Zone.ACTIVE_LOCATION)
	var threat := game.state.players[0].threat
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_eq(game.state.players[0].threat, threat + 2)

func test_eastern_crows_shadow_strengthens_the_attacker() -> void:
	var spider := _to_combat("Forest Spider", "Eastern Crows")
	game.advance_to_decision(&"defend")
	game.answer([game.hero("Beravor").id])
	assert_eq(game.engine.stat(spider, &"attack"), spider.definition.attack + 1)

func test_evil_storm_hurts_characters_of_players_at_35_threat() -> void:
	game.engine.raise_threat(0, 35 - game.state.players[0].threat)
	_reveal("Evil Storm")
	for hero in game.state.heroes(0):
		assert_eq(hero.damage, 1)

func test_evil_storm_spares_players_below_35() -> void:
	_reveal("Evil Storm")
	for hero in game.state.heroes(0):
		assert_eq(hero.damage, 0)

func test_pursued_by_shadow_counts_idle_characters() -> void:
	var threat := game.state.players[0].threat
	var idle := game.state.characters(0).size()
	_reveal("Pursued by Shadow")
	assert_eq(game.state.players[0].threat, threat + idle)

func test_pursued_by_shadow_shadow_with_no_exhausted_ally_raises_threat() -> void:
	_to_combat("Forest Spider", "Pursued by Shadow")
	game.advance_to_decision(&"defend")
	var threat := game.state.players[0].threat
	game.answer([game.hero("Beravor").id])
	assert_eq(game.state.players[0].threat, threat + 3)

func test_treacherous_fog_thickens_locations_and_costs_a_card() -> void:
	game.engine.raise_threat(0, 35 - game.state.players[0].threat)
	var gate := game.put_encounter("Forest Gate", GameState.Zone.STAGING_AREA)
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	_reveal("Treacherous Fog")
	assert_eq(game.engine.stat(gate, &"threat"), gate.definition.threat + 1)
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand - 1)

func test_despair_removes_up_to_four_progress() -> void:
	var quest := _quest_with_progress(3)
	_reveal("Despair")
	assert_eq(quest.progress, 0)

func test_despair_shadow_ignores_the_defense() -> void:
	var spider := _to_combat("Forest Spider", "Despair")
	game.advance_to_decision(&"defend")
	var beravor := game.hero("Beravor")
	game.answer([beravor.id])
	assert_eq(beravor.damage, game.engine.stat(spider, &"attack"))

func test_massing_at_night_reveals_one_more_card_per_player() -> void:
	var gate := game.stack_encounter("Forest Gate")
	_reveal("Massing at Night")
	assert_eq(gate.zone, GameState.Zone.STAGING_AREA)

func test_under_the_shadow_raises_the_staging_threat_for_the_phase() -> void:
	_reveal("Under the Shadow")
	var printed := 0
	for card in game.state.zone_cards(GameState.Zone.STAGING_AREA):
		printed += game.engine.stat(card, &"threat")
	assert_eq(game.engine.staging_threat(), printed + 1)
	game.advance_to_phase(GameState.Phase.TRAVEL)
	printed = 0
	for card in game.state.zone_cards(GameState.Zone.STAGING_AREA):
		printed += game.engine.stat(card, &"threat")
	assert_eq(game.engine.staging_threat(), printed)

func test_goblin_sniper_cannot_be_engaged_by_choice_while_others_wait() -> void:
	game.clear_encounter_area()
	var sniper := game.put_encounter("Goblin Sniper", GameState.Zone.STAGING_AREA)
	assert_true(sniper in game.engine.encounter.optional_targets())
	var spider := game.put_encounter("Forest Spider", GameState.Zone.STAGING_AREA)
	assert_eq(game.engine.encounter.optional_targets(), [spider])

func test_the_east_bight_must_be_traveled_to() -> void:
	var bight := game.put_encounter("The East Bight", GameState.Zone.STAGING_AREA)
	game.put_encounter("Forest Gate", GameState.Zone.STAGING_AREA)
	game.advance_to_phase(GameState.Phase.ENCOUNTER)
	assert_eq(bight.zone, GameState.Zone.ACTIVE_LOCATION)

func test_banks_of_the_anduin_return_to_the_top_of_the_deck() -> void:
	var banks := game.put_encounter("Banks of the Anduin", GameState.Zone.ACTIVE_LOCATION)
	game.engine.add_progress(banks, banks.definition.quest_points)
	assert_eq(banks.zone, GameState.Zone.ENCOUNTER_DECK)
	assert_eq(game.state.zone(GameState.Zone.ENCOUNTER_DECK)[0], banks.id)

func test_nazgul_refuses_attachments() -> void:
	var nazgul := game.put_encounter("Nazgûl of Dol Guldur", GameState.Zone.ENGAGED, 0)
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var targets := game.engine.attach_targets(game.create("Forest Snare"))
	assert_false(nazgul in targets)
	assert_true(spider in targets)

func test_wargs_return_to_staging_after_a_shadow_with_no_effect() -> void:
	var wargs := _to_combat("Wargs", "Forest Gate")
	game.advance_to_decision(&"defend")
	game.answer([game.hero("Beravor").id])
	game.advance_until(func(): return wargs.zone != GameState.Zone.ENGAGED or game.state.phase != GameState.Phase.COMBAT)
	assert_eq(wargs.zone, GameState.Zone.STAGING_AREA)

func test_wargs_stay_after_a_shadow_with_an_effect() -> void:
	var wargs := _to_combat("Wargs", "Despair")
	game.advance_to_decision(&"defend")
	game.answer([game.hero("Théodred").id])
	game.advance_to_decision(&"attack_target")
	assert_eq(wargs.zone, GameState.Zone.ENGAGED)

func test_hill_troll_turns_excess_damage_into_threat() -> void:
	var troll := _to_combat("Hill Troll")
	game.advance_to_decision(&"defend")
	game.answer([])
	var threat := game.state.players[0].threat
	var beravor := game.hero("Beravor")
	var excess := game.engine.stat(troll, &"attack") - beravor.definition.hit_points
	game.answer([beravor.id])
	game.advance_until(func(): return game.state.combat_step != &"enemy_attacks")
	assert_eq(game.state.players[0].threat, threat + maxi(excess, 0))

func test_cavern_guardian_shadow_strips_attachments_when_undefended() -> void:
	var stone := game.create("Celebrían's Stone")
	game.engine.attach(stone, game.hero("Beravor"), 0)
	_to_combat("Forest Spider", "Cavern Guardian")
	game.advance_to_decision(&"defend")
	game.answer([])
	assert_eq(stone.zone, GameState.Zone.DISCARD)

func test_wolf_rider_attacks_then_returns_to_the_deck() -> void:
	_to_combat("Forest Spider", "Wolf Rider")
	var wolf := game.card_named("Wolf Rider", GameState.Zone.ENCOUNTER_DECK)
	game.advance_to_decision(&"defend")
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"defend")
	assert_eq(wolf.zone, GameState.Zone.ENGAGED)
	assert_eq(game.engine.pending.context["enemy"], wolf.id)
	game.answer([])
	game.advance_to_phase(GameState.Phase.REFRESH)
	assert_eq(game.state.zone(GameState.Zone.ENCOUNTER_DECK)[0], wolf.id)

func test_iron_shackles_take_the_place_of_the_next_draw() -> void:
	var shackles := _reveal("Iron Shackles")
	assert_eq(game.state.zone(GameState.Zone.DECK, 0)[0], shackles.id)
	game.engine.shuffle(GameState.Zone.DECK, 0)
	assert_eq(game.state.zone(GameState.Zone.DECK, 0)[0], shackles.id)
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	game.engine.draw(0, 1)
	assert_eq(shackles.zone, GameState.Zone.ENCOUNTER_DISCARD)
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand)

func test_tower_gate_sends_orc_guards() -> void:
	var gate := game.put_encounter("Tower Gate", GameState.Zone.STAGING_AREA)
	var top := game.state.card(game.state.zone(GameState.Zone.DECK, 0)[0])
	game.advance_to_decision(&"travel")
	game.answer([gate.id])
	assert_eq(top.zone, GameState.Zone.ENGAGED)
	assert_true(top.is_orc_guard())
	assert_true(top.is_type("Enemy"))
	assert_eq(game.engine.stat(top, &"attack"), 1)
	game.engine.deal_damage(top, 1)
	assert_eq(top.zone, GameState.Zone.DISCARD)
	assert_false(top.face_down)

func test_a_guarded_objective_is_claimed_once_its_guard_is_gone() -> void:
	var gate := game.stack_encounter("Forest Gate")
	var key := _reveal("Shadow Key")
	assert_eq(key.zone, GameState.Zone.STAGING_AREA)
	assert_eq(key.guarded_by, gate.id)
	var claim := {"type": "activate", "card": key.id, "action": Objectives.CLAIM}
	assert_false(claim in game.engine.legal_actions(0))
	game.engine.discard(gate)
	assert_true(claim in game.engine.legal_actions(0))
	game.reopen_action_window()
	var threat := game.state.players[0].threat
	game.answer(claim)
	game.answer([game.hero("Beravor").id])
	assert_eq(key.zone, GameState.Zone.ATTACHED)
	assert_eq(game.state.players[0].threat, threat + 2)

func test_objectives_go_back_to_staging_when_detached() -> void:
	var key := game.put_encounter("Shadow Key", GameState.Zone.STAGING_AREA)
	game.engine.attach(key, game.hero("Beravor"), 0)
	game.engine.deal_damage(game.hero("Beravor"), 99)
	assert_eq(key.zone, GameState.Zone.STAGING_AREA)

func test_attached_objectives_bite_at_the_end_of_the_round() -> void:
	var beravor := game.hero("Beravor")
	game.engine.attach(game.put_encounter("Shadow Key", GameState.Zone.STAGING_AREA), beravor, 0)
	game.engine.attach(game.put_encounter("Dungeon Torch", GameState.Zone.STAGING_AREA), game.hero("Éowyn"), 0)
	game.advance_to_phase(GameState.Phase.COMBAT)
	game.clear_encounter_area()
	var threat := game.state.players[0].threat
	var damage := beravor.damage
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_eq(beravor.damage, damage + 1)
	assert_eq(game.state.players[0].threat, threat + 1 + 2)

func test_gandalfs_map_keeps_its_hero_from_defending() -> void:
	var beravor := game.hero("Beravor")
	game.engine.attach(game.put_encounter("Gandalf's Map", GameState.Zone.STAGING_AREA), beravor, 0)
	assert_false(beravor in game.engine.combat.possible_defenders(0))
	assert_false(beravor in game.engine.combat.possible_attackers(0))

func test_dungeon_jailor_hides_an_objective_after_a_failed_quest() -> void:
	game.clear_encounter_area()
	game.put_encounter("Dungeon Jailor", GameState.Zone.STAGING_AREA)
	var key := game.put_encounter("Shadow Key", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"commit")
	game.answer([])
	game.advance_until(func(): return game.state.phase != GameState.Phase.QUEST)
	assert_eq(key.zone, GameState.Zone.ENCOUNTER_DECK)
