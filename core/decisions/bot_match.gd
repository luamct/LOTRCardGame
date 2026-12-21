class_name BotMatch
extends RefCounted

# Plays one game to the end with a BotPlayer per player. Used by tools/bot_games.gd
# and by tests.

const SCENARIO := "res://assets/resources/scenarios/Passage Through Mirkwood.tres"
const DECKLIST := "res://assets/resources/decks/decklist_1.tres"
const MAX_DECISIONS := 20000

var engine := GameEngine.new()
var bots: Array[BotPlayer] = []
var decisions := 0
# Empty while the game went fine, otherwise what went wrong
var problem := ""
# When set, the open decision answered next is drawn from it, as players choosing at
# the same time answer in any order; otherwise the first in turn order
var interleave: RandomNumberGenerator

func _init(seed: int, randomness: float = 0.0, player_count: int = 1, decklist_path: String = DECKLIST) -> void:
	# The other seats get decks that share no hero with it
	var decklists := GameSetup.seat_decks(decklist_path, player_count)
	for i in player_count:
		bots.append(BotPlayer.new(engine, i, randomness, seed * 31 + i))
	engine.start(GameSetup.new(seed, load(SCENARIO), decklists))

# Plays until the game ends or something goes wrong. `errors` is checked after each
# answer so engine errors (counted by the caller's logger) stop the game.
func play(errors: Callable = func(): return 0) -> void:
	var errors_before: int = errors.call()
	while not engine.state.game_over:
		if errors.call() > errors_before:
			problem = "engine error"
			return
		var open := engine.pendings()
		var decision: Decision = null
		if not open.is_empty():
			decision = open[interleave.randi() % open.size()] if interleave != null else open[0]
		if decision == null:
			problem = "stuck with no decision in round %d" % engine.state.round_number
			return
		var error := engine.submit(decision.player, bots[decision.player].answer(decision))
		if error != "":
			problem = "answer refused: " + error
			return
		decisions += 1
		if decisions > MAX_DECISIONS:
			problem = "no result after %d decisions (round %d)" % [decisions, engine.state.round_number]
			return
	if errors.call() > errors_before:
		problem = "engine error"

var won: bool:
	get: return engine.state.result == GameState.Result.VICTORY
