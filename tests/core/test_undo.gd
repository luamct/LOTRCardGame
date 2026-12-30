extends TestCase

# Undo rebuilds the game from fewer answers, so it is only right while the game is
# deterministic. These tests check that at many points of real games, and guard
# the rules card scripts must follow for it to stay true.

const DECKS := ["decklist_1", "mirkwood_equilibrado", "mirkwood_missao_rapida", "mirkwood_muralha"]

# Plays a bot game recording, after each answer count, the state hash and the open decision
func _play_recorded(seed: int, randomness: float, player_count: int, deck: String) -> Dictionary:
	var game := BotMatch.new(seed, randomness, player_count, "res://assets/resources/decks/%s.tres" % deck)
	var hashes: Array[int] = [game.engine.state.snapshot_hash()]
	var decisions: Array[String] = [_describe(game.engine.pending)]
	while not game.engine.state.game_over and game.engine.pending != null and game.decisions < 3000:
		var decision := game.engine.pending
		game.engine.submit(decision.player, game.bots[decision.player].answer(decision))
		game.decisions += 1
		hashes.append(game.engine.state.snapshot_hash())
		decisions.append(_describe(game.engine.pending))
	return {"engine": game.engine, "hashes": hashes, "decisions": decisions}

static func _describe(decision: Decision) -> String:
	if decision == null:
		return "none"
	return "%d %s %s %s" % [decision.type, decision.player, decision.kind, var_to_str(decision.options)]

func _cut_points(size: int, rng: RandomNumberGenerator) -> Array[int]:
	var points: Array[int] = [0, 1, size / 2, size - 1, size]
	for i in 6:
		points.append(rng.randi_range(0, size))
	return points

func test_rewinding_to_any_point_rebuilds_that_exact_moment() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var seed := 100
	for deck in DECKS:
		for randomness in [0.0, 0.3]:
			seed += 1
			var game := _play_recorded(seed, randomness, 1, deck)
			var engine: GameEngine = game["engine"]
			for count in _cut_points(engine.history.size(), rng):
				var copy := engine.rewound(count)
				var where := "%s seed %d, %d of %d answers" % [deck, seed, count, engine.history.size()]
				assert_eq(copy.state.snapshot_hash(), game["hashes"][count], where)
				assert_eq(_describe(copy.pending), game["decisions"][count], where)

func test_rewinding_a_two_player_game() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var game := _play_recorded(42, 0.2, 2, "decklist_1")
	var engine: GameEngine = game["engine"]
	for count in _cut_points(engine.history.size(), rng):
		assert_eq(engine.rewound(count).state.snapshot_hash(), game["hashes"][count], "%d answers" % count)

func test_a_rewound_game_replayed_forward_reaches_the_same_end() -> void:
	var game := _play_recorded(77, 0.3, 1, "mirkwood_equilibrado")
	var engine: GameEngine = game["engine"]
	var count := engine.history.size() / 3
	var copy := engine.rewound(count)
	for entry: Dictionary in engine.history.slice(count):
		assert_eq(copy.submit(int(entry["player"]), entry["answer"], entry.get("auto", false)), "")
	assert_eq(copy.state.snapshot_hash(), engine.state.snapshot_hash())
	assert_eq(copy.history, engine.history)

func test_undo_skips_answers_given_automatically() -> void:
	var game := GameFixture.solo()
	game.advance_to_phase(GameState.Phase.PLANNING)
	var engine := game.engine
	var bot := BotPlayer.new(engine, 0)
	var chosen := engine.history.size()
	engine.submit(0, bot.answer(engine.pending))
	for i in 3:
		engine.submit(0, bot.answer(engine.pending), true)
	assert_eq(engine.history.size(), chosen + 4)
	assert_eq(engine.undo_point(0), chosen)
	assert_true(engine.history[chosen + 1]["auto"])
	assert_false(engine.history[chosen].has("auto"))
	# The automatic answers survive a save and a replay
	var copy := GameEngine.from_save(str_to_var(var_to_str(engine.to_save())))
	assert_eq(copy.undo_point(0), chosen)

func test_phase_start_point_is_where_the_phase_began_or_the_one_before() -> void:
	var game := GameFixture.solo()
	game.advance_to_phase(GameState.Phase.QUEST)
	var engine := game.engine
	var quest_mark: Dictionary = engine.phase_marks[-1]
	assert_eq(quest_mark["phase"], GameState.Phase.QUEST)
	# Nothing chosen in the quest phase yet: back to the latest phase where something was
	var back := engine.phase_start_point(0)
	assert_true(back < quest_mark["at"], "goes to an earlier phase")
	assert_true(back >= 0)
	var rewound := engine.rewound(back)
	assert_ne(rewound.state.phase, GameState.Phase.QUEST)
	# Once something is chosen in the quest phase, its start is the point
	engine.submit(0, engine.pending.options.slice(0, 0) if engine.pending.type == Decision.Type.SELECT_CARDS else {"type": "pass"})
	assert_eq(engine.phase_start_point(0), quest_mark["at"])

func test_snapshot_sees_every_change() -> void:
	var game := GameFixture.solo()
	var before := game.state.snapshot_hash()
	var hero: CardState = game.state.heroes(0)[0]
	game.engine.add_resources(hero, 1)
	assert_ne(game.state.snapshot_hash(), before, "resources")
	before = game.state.snapshot_hash()
	game.state.rng.randi()
	assert_ne(game.state.snapshot_hash(), before, "rng")

# ---------------------------------------------------------------- Guards for card scripts

# Each card has a single script instance shared by every game (CardScripts caches one
# per name), so a variable on it would leak from the game into its rebuilt copy
func test_card_scripts_keep_no_state_of_their_own() -> void:
	var declaration := RegEx.create_from_string("^(@\\w+\\s+)*(static\\s+)?var\\s")
	for path in _scripts("res://cards/scripts"):
		var lines := FileAccess.get_file_as_string(path).split("\n")
		for i in lines.size():
			if declaration.search(lines[i]) != null:
				fail("%s:%d declares a variable; keep card memory in CardState or GameState" % [path, i + 1])

# Every random choice goes through state.rng, which the save's seed recreates
func test_rules_use_no_randomness_or_clock_outside_state_rng() -> void:
	var forbidden := RegEx.create_from_string("(?<!rng\\.)\\brand[if](_range)?\\(|\\brandomize\\(|\\bTime\\.|OS\\.get_(ticks|unix)|\\.shuffle\\(\\)|pick_random\\(|RandomNumberGenerator\\.new")
	# The bot and the bot match choose like players, outside the game: not rules
	var allowed := ["res://core/state/game_state.gd", "res://core/decisions/bot_player.gd", "res://core/decisions/bot_match.gd"]
	for root in ["res://core", "res://cards"]:
		for path in _scripts(root):
			if path in allowed:
				continue
			var lines := FileAccess.get_file_as_string(path).split("\n")
			for i in lines.size():
				var code := lines[i].split("#")[0]
				if forbidden.search(code) != null:
					fail("%s:%d uses randomness or the clock outside state.rng: %s" % [path, i + 1, lines[i].strip_edges()])

func _scripts(root: String) -> Array[String]:
	var found: Array[String] = []
	var dir := DirAccess.open(root)
	for file in dir.get_files():
		if file.ends_with(".gd"):
			found.append(root.path_join(file))
	for sub in dir.get_directories():
		found.append_array(_scripts(root.path_join(sub)))
	return found

# Facts of the game live in GameState, where snapshot() sees them. The engine and its
# rule modules may hold only wiring and work in progress, all rebuilt by a replay;
# a new variable here has to be added on purpose, after deciding where it belongs
func test_engine_keeps_no_game_facts_outside_the_state() -> void:
	var allowed := {
		"res://core/engine/game_engine.gd": ["state", "setup", "pending", "history", "phase_marks", "record_events",
			"events", "excluded_cards", "quest", "encounter", "combat", "_main", "_tracks", "_current",
			"_decisions_opened", "_blocks", "_end_of_phase",
			"_end_of_round", "_sources", "_sources_dirty", "_unannounced"],
		"res://core/engine/combat_rules.gd": ["engine", "state", "step", "_engine"],
		"res://core/engine/quest_rules.gd": ["engine", "state", "_engine"],
		"res://core/engine/encounter_rules.gd": ["engine", "state", "_engine"],
	}
	var declaration := RegEx.create_from_string("^var\\s+(\\w+)")
	for path in allowed:
		for line in FileAccess.get_file_as_string(path).split("\n"):
			var found := declaration.search(line)
			if found != null and found.get_string(1) not in allowed[path]:
				fail("%s declares `%s`: game facts go in GameState or CardState" % [path, found.get_string(1)])

func test_combat_marks_are_part_of_the_snapshot() -> void:
	var game := GameFixture.solo()
	var enemy := game.setup_attack("Forest Spider")
	assert_true(enemy.used_this_phase.has(CombatRules.ATTACKED))
	assert_eq(game.state.combat_step, &"enemy_attacks")
	var before := game.state.snapshot_hash()
	enemy.used_this_phase.erase(CombatRules.ATTACKED)
	assert_ne(game.state.snapshot_hash(), before)
