extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func test_defender_takes_attack_minus_defense() -> void:
	game.setup_attack("King Spider")
	var theodred := game.hero("Théodred")
	assert_eq(game.answer([theodred.id]), "")
	assert_true(theodred.exhausted)
	assert_eq(theodred.damage, 3 - 1)

func test_defense_at_or_above_attack_blocks_all_damage() -> void:
	game.setup_attack("Dol Guldur Orcs")
	var beravor := game.hero("Beravor")
	game.answer([beravor.id])
	assert_eq(beravor.damage, 0)

func test_undefended_attack_goes_to_one_hero_without_defense() -> void:
	game.setup_attack("King Spider")
	game.answer([])
	assert_eq(game.pending_kind(), &"undefended_damage")
	var beravor := game.hero("Beravor")
	game.answer([beravor.id])
	assert_eq(beravor.damage, 3)

func test_each_engaged_enemy_gets_a_shadow_card_discarded_after_combat() -> void:
	var enemy := game.setup_attack("King Spider", "Forest Gate")
	var shadows := game.state.shadow_cards(enemy.id)
	assert_eq(shadows.size(), 1)
	assert_eq(shadows[0].definition.name, "Forest Gate")
	game.advance_to_phase(GameState.Phase.REFRESH)
	assert_eq(game.state.zone(GameState.Zone.SHADOW).size(), 0)
	assert_eq(shadows[0].zone, GameState.Zone.ENCOUNTER_DISCARD)

func test_shadow_effect_resolves_before_damage() -> void:
	game.setup_attack("King Spider", "East Bight Patrol")
	var threat := game.state.players[0].threat
	game.answer([])
	assert_eq(game.engine.pending.context["damage"], 3 + 1)
	assert_eq(game.state.players[0].threat, threat + 3)

func test_hasty_stroke_cancels_a_shadow_effect() -> void:
	game.setup_attack("King Spider", "East Bight Patrol")
	game.put_in_hand("Hasty Stroke")
	var threat := game.state.players[0].threat
	game.answer([])
	assert_eq(game.pending_kind(), &"response")
	assert_eq(game.answer("Play Hasty Stroke"), "")
	assert_eq(game.engine.pending.context["damage"], 3)
	assert_eq(game.state.players[0].threat, threat)

func test_players_attack_and_destroy_an_enemy() -> void:
	var enemy := game.setup_attack("East Bight Patrol")
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"attack_target")
	game.answer([enemy.id])
	assert_eq(game.pending_kind(), &"attackers")
	game.answer([game.hero("Théodred").id, game.hero("Éowyn").id])
	assert_eq(enemy.zone, GameState.Zone.ENCOUNTER_DISCARD)
	assert_eq(game.events_of(&"card_destroyed").size(), 1)

func test_damage_on_an_enemy_stays_between_rounds() -> void:
	var enemy := game.setup_attack("Dol Guldur Orcs")
	game.answer([game.hero("Beravor").id])
	game.advance_to_decision(&"attack_target")
	game.answer([enemy.id])
	game.answer([game.hero("Théodred").id])
	assert_eq(enemy.damage, 2)
	game.advance_to_phase(GameState.Phase.RESOURCE, 2)
	assert_eq(enemy.damage, 2)

func test_enemy_with_victory_points_goes_to_the_victory_display() -> void:
	var ufthak := game.put_encounter("Chieftan Ufthak", GameState.Zone.ENGAGED, 0)
	game.engine.deal_damage(ufthak, 6)
	assert_eq(ufthak.zone, GameState.Zone.VICTORY_DISPLAY)

func test_forest_snare_stops_the_attack() -> void:
	game.advance_to_phase(GameState.Phase.TRAVEL)
	game.clear_encounter_area()
	var spider := game.put_encounter("Forest Spider", GameState.Zone.ENGAGED, 0)
	var snare := game.put_in_hand("Forest Snare")
	game.engine.attach(snare, spider, 0)
	game.advance_to_phase(GameState.Phase.REFRESH)
	assert_eq(game.events_of(&"attack_prevented").size(), 1)
	assert_eq(game.events_of(&"enemy_attacks").size(), 0)

func test_chieftain_ufthak_grows_after_attacking() -> void:
	var ufthak := game.setup_attack("Chieftan Ufthak")
	game.answer([game.hero("Beravor").id])
	assert_eq(ufthak.resources, 1)
	assert_eq(game.engine.stat(ufthak, &"attack"), 3 + 2)

func test_beastmaster_gets_an_extra_shadow_card() -> void:
	var beastmaster := game.setup_attack("Dol Guldur Beastmaster")
	assert_eq(game.state.shadow_cards(beastmaster.id).size(), 2)
