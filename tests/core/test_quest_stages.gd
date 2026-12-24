extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func _commit_all_heroes() -> void:
	game.advance_to_decision(&"commit")
	game.answer(game.state.heroes(0).map(func(c): return c.id))
	if game.pending_kind() == &"response":
		game.answer("Use Théodred")
		game.answer([game.hero("Beravor").id])

func test_progress_fills_the_active_location_first() -> void:
	game.advance_to_decision(&"commit")
	game.clear_encounter_area()
	var road := game.put_encounter("Old Forest Road", GameState.Zone.ACTIVE_LOCATION)
	game.stack_encounter("Eyes of the Forest")
	_commit_all_heroes()
	game.advance_to_phase(GameState.Phase.TRAVEL)
	assert_eq(road.zone, GameState.Zone.ENCOUNTER_DISCARD)
	assert_eq(game.state.current_quest().progress, 7 - 3)

func test_travel_makes_a_location_active() -> void:
	game.advance_to_decision(&"travel")
	var road := game.card_named("Old Forest Road", GameState.Zone.STAGING_AREA)
	game.answer([road.id])
	assert_eq(game.state.active_location(), road)
	assert_eq(game.events_of(&"traveled").size(), 1)

func test_great_forest_web_costs_an_exhausted_hero() -> void:
	game.advance_to_decision(&"commit")
	game.quiet_encounter_deck()
	var web := game.put_encounter("Great Forest Web", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"travel")
	game.answer([web.id])
	assert_eq(game.pending_kind(), &"exhaust")
	var beravor := game.hero("Beravor")
	game.answer([beravor.id])
	assert_true(beravor.exhausted)
	assert_eq(game.state.active_location(), web)

func test_no_travel_while_a_location_is_active() -> void:
	game.advance_to_phase(GameState.Phase.QUEST)
	game.put_encounter("Forest Gate", GameState.Zone.ACTIVE_LOCATION)
	game.advance_to_phase(GameState.Phase.ENCOUNTER)
	assert_eq(game.events_of(&"traveled").size(), 0)

func test_forest_gate_draws_2_after_travel() -> void:
	game.advance_to_decision(&"commit")
	game.quiet_encounter_deck()
	var gate := game.put_encounter("Forest Gate", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"travel")
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	game.answer([gate.id])
	assert_eq(game.engine.pending.automatic, "Draw 2 cards", "the table takes it by itself")
	game.answer("Draw 2 cards")
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand + 2)

func test_forest_gate_may_be_declined() -> void:
	game.advance_to_decision(&"commit")
	game.quiet_encounter_deck()
	var gate := game.put_encounter("Forest Gate", GameState.Zone.STAGING_AREA)
	game.advance_to_decision(&"travel")
	var hand := game.state.zone(GameState.Zone.HAND, 0).size()
	game.answer([gate.id])
	assert_eq(game.answer("Pass"), "")
	assert_eq(game.state.zone(GameState.Zone.HAND, 0).size(), hand)

func test_enchanted_stream_stops_card_draw() -> void:
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	game.put_encounter("Enchanted Stream", GameState.Zone.ACTIVE_LOCATION)
	var deck := game.state.zone(GameState.Zone.DECK, 0).size()
	game.advance_to_phase(GameState.Phase.PLANNING, 2)
	assert_eq(game.state.zone(GameState.Zone.DECK, 0).size(), deck)

func test_defeating_stage_1_reveals_stage_2() -> void:
	game.advance_to_decision(&"commit")
	game.engine.add_progress(game.state.current_quest(), 8)
	assert_eq(game.state.current_quest().definition.name, "A Fork in the Road")
	assert_eq(game.events_of(&"stage_defeated").size(), 1)

func test_the_fork_leads_to_one_stage_3_and_removes_the_other() -> void:
	game.advance_to_decision(&"commit")
	game.current_quest_named("A Fork in the Road")
	game.engine.add_progress(game.state.current_quest(), 2)
	var stage := game.state.current_quest().definition as QuestCardData
	assert_eq(stage.stage, 3)
	assert_eq(game.state.zone(GameState.Zone.REMOVED).size(), 1)
	assert_eq(game.state.zone(GameState.Zone.QUEST_DECK).size(), 0)

func test_beorns_path_cannot_be_defeated_while_ungoliants_spawn_is_in_play() -> void:
	game.advance_to_decision(&"commit")
	game.current_quest_named("Beorn's Path")
	var spawn := game.put_encounter("Ungoliant's Spawn", GameState.Zone.STAGING_AREA)
	game.engine.add_progress(game.state.current_quest(), 10)
	assert_eq(game.state.result, GameState.Result.NONE)
	game.engine.deal_damage(spawn, 9)
	assert_eq(game.state.result, GameState.Result.VICTORY)

func test_beorns_path_is_the_last_stage() -> void:
	game.advance_to_decision(&"commit")
	game.current_quest_named("Beorn's Path")
	game.engine.add_progress(game.state.current_quest(), 10)
	assert_eq(game.state.result, GameState.Result.VICTORY)

func test_dont_leave_the_path_brings_spiders_and_is_won_by_killing_the_spawn() -> void:
	game.advance_to_decision(&"commit")
	game.current_quest_named("Don't Leave the Path!")
	game.advance_to_decision(&"search_encounter")
	game.answer_cards(["Ungoliant's Spawn"])
	var spawn := game.card_named("Ungoliant's Spawn", GameState.Zone.STAGING_AREA)
	assert_not_null(spawn)
	game.engine.deal_damage(spawn, 9)
	assert_eq(game.state.result, GameState.Result.VICTORY)

func test_staging_reveals_one_card_per_player() -> void:
	game = GameFixture.multi(2)
	game.advance_to_phase(GameState.Phase.TRAVEL)
	assert_eq(game.events_of(&"encounter_revealed").size(), 2)

func test_driven_by_shadow_surges_into_an_empty_staging_area() -> void:
	game.advance_to_decision(&"commit")
	game.clear_encounter_area()
	game.stack_encounter("Forest Gate")
	game.stack_encounter("Driven by Shadow")
	game.answer([])
	game.advance_to_phase(GameState.Phase.TRAVEL)
	var revealed := game.events_of(&"encounter_revealed").map(func(e): return game.state.card(e["card"]).definition.name)
	assert_eq(revealed, ["Driven by Shadow", "Forest Gate"])

func test_a_test_of_will_cancels_when_revealed() -> void:
	game.advance_to_decision(&"commit")
	game.put_in_hand("A Test of Will")
	game.stack_encounter("The Necromancer's Reach")
	_commit_all_heroes()
	game.advance_to_decision(&"response")
	assert_eq(game.answer("Play A Test of Will"), "")
	game.advance_to_phase(GameState.Phase.TRAVEL)
	for hero in game.state.heroes(0):
		assert_eq(hero.damage, 0)
	assert_not_null(game.card_named("A Test of Will", GameState.Zone.DISCARD, 0))

func test_necromancers_reach_damages_exhausted_characters() -> void:
	game.advance_to_decision(&"commit")
	game.stack_encounter("The Necromancer's Reach")
	_commit_all_heroes()
	game.advance_to_phase(GameState.Phase.TRAVEL)
	for hero in game.state.heroes(0):
		assert_eq(hero.damage, 1)

func _synthetic_treachery(card_name: String, keywords: Dictionary) -> CardState:
	var definition := CardData.new()
	definition.name = card_name
	definition.type = "Treachery"
	definition.keywords = keywords
	var card := game.engine.create_card(definition, -1, GameState.Zone.ENCOUNTER_DECK)
	game.engine.move_card(card, GameState.Zone.ENCOUNTER_DECK, true)
	return card

func test_surge_reveals_one_more_card() -> void:
	game.advance_to_decision(&"commit")
	game.stack_encounter("Forest Gate")
	_synthetic_treachery("Surging Test Card", {"surge": true})
	game.answer([])
	game.advance_to_phase(GameState.Phase.TRAVEL)
	var revealed := game.events_of(&"encounter_revealed").map(func(e): return game.state.card(e["card"]).definition.name)
	assert_eq(revealed, ["Surging Test Card", "Forest Gate"])

func test_doomed_raises_every_players_threat() -> void:
	game.advance_to_decision(&"commit")
	var threat := game.state.players[0].threat
	_synthetic_treachery("Doomed Test Card", {"doomed": 2})
	_commit_all_heroes()
	game.advance_to_phase(GameState.Phase.TRAVEL)
	assert_eq(game.state.players[0].threat, threat + 2)
