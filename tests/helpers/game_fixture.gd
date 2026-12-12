class_name GameFixture
extends RefCounted

# Builds games for tests and drives them with ScriptedPlayers.

const SCENARIO := "res://assets/resources/scenarios/Passage Through Mirkwood.tres"
const DECKLIST := "res://assets/resources/decks/decklist_1.tres"

var engine := GameEngine.new()
var players: Array[ScriptedPlayer] = []

static func solo(seed: int = 1) -> GameFixture:
	var fixture := GameFixture.new()
	var decklists: Array[DeckList] = [load(DECKLIST)]
	fixture.players.append(ScriptedPlayer.new())
	fixture.engine.record_events = true
	fixture.engine.start(GameSetup.new(seed, load(SCENARIO), decklists))
	return fixture

var state: GameState:
	get: return engine.state

# Answers pending decisions with the scripted players until `done` returns true.
# Returns false if it gave up (an answer was refused or too many decisions).
func advance_until(done: Callable, max_decisions: int = 500) -> bool:
	for i in max_decisions:
		if done.call():
			return true
		if engine.pending == null:
			return false
		var decision := engine.pending
		var error := engine.submit(decision.player, players[decision.player].answer(decision))
		if error != "":
			push_error("advance_until: " + error)
			return false
	return done.call()

func advance_to_phase(phase: GameState.Phase, round_number: int = -1) -> bool:
	return advance_until(func():
		return state.phase == phase and (round_number < 0 or state.round_number == round_number))

func answer(value: Variant) -> String:
	return engine.submit(engine.pending.player, value)

func card_named(card_name: String, which: GameState.Zone, owner: int = -1) -> CardState:
	return engine.find_in_zone(card_name, which, owner)

func hero(card_name: String) -> CardState:
	return card_named(card_name, GameState.Zone.PLAY_AREA, 0)

# Moves a card of the player's deck into the hand, for setting up a test
func put_in_hand(card_name: String, player: int = 0) -> CardState:
	var card := card_named(card_name, GameState.Zone.DECK, player)
	if card != null:
		engine.move_card(card, GameState.Zone.HAND)
	return card
