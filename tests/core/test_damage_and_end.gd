extends TestCase

var game: GameFixture

func before_each() -> void:
	game = GameFixture.solo()

func test_character_is_destroyed_at_its_hit_points() -> void:
	var eowyn := game.hero("Éowyn")
	game.engine.deal_damage(eowyn, 2)
	assert_eq(eowyn.zone, GameState.Zone.PLAY_AREA)
	game.engine.deal_damage(eowyn, 1)
	assert_eq(eowyn.zone, GameState.Zone.DISCARD)
	assert_eq(eowyn.damage, 0)

func test_healing_removes_damage() -> void:
	var beravor := game.hero("Beravor")
	game.engine.deal_damage(beravor, 3)
	game.engine.heal(beravor, 2)
	assert_eq(beravor.damage, 1)

func test_losing_every_hero_is_a_defeat() -> void:
	for hero in game.state.heroes(0):
		game.engine.deal_damage(hero, 10)
	assert_eq(game.state.result, GameState.Result.DEFEAT)
	assert_true(game.state.players[0].eliminated)
	assert_null(game.engine.pending)

func test_threat_50_is_a_defeat() -> void:
	game.engine.raise_threat(0, 50 - game.state.players[0].threat)
	assert_eq(game.state.result, GameState.Result.DEFEAT)
	assert_true(game.state.end_reason.contains("threat"))
	assert_eq(game.events_of(&"game_over").size(), 1)

func test_one_eliminated_player_does_not_end_a_two_player_game() -> void:
	game = GameFixture.multi(2)
	var enemy := game.put_encounter("King Spider", GameState.Zone.ENGAGED, 1)
	game.engine.raise_threat(1, 50)
	assert_eq(game.state.result, GameState.Result.NONE)
	assert_true(game.state.players[1].eliminated)
	assert_eq(enemy.zone, GameState.Zone.STAGING_AREA)
	assert_eq(game.state.turn_order(), [0] as Array[int])
	assert_true(game.advance_to_phase(GameState.Phase.RESOURCE, 2))

func test_score_counts_threat_damage_rounds_and_victory_points() -> void:
	var threat := game.state.players[0].threat
	game.engine.deal_damage(game.hero("Beravor"), 2)
	var ufthak := game.put_encounter("Chieftan Ufthak", GameState.Zone.ENGAGED, 0)
	game.engine.deal_damage(ufthak, 6)
	assert_eq(game.engine.score(), threat + 2 + 10 * game.state.round_number - 4)
