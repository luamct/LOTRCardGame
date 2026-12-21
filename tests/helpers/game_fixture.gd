class_name GameFixture
extends RefCounted

# Builds games for tests and drives them with ScriptedPlayers.

const SCENARIO := "res://assets/resources/scenarios/Passage Through Mirkwood.tres"
const DECKLIST := "res://assets/resources/decks/decklist_1.tres"

var engine := GameEngine.new()
var players: Array[ScriptedPlayer] = []

# A solo game, already past the mulligan (the starting hand is kept)
static func solo(seed: int = 1) -> GameFixture:
	return multi(1, seed)

static func multi(player_count: int, seed: int = 1, keep_hands: bool = true) -> GameFixture:
	var fixture := GameFixture.new()
	# One deck per seat, none sharing a hero with another
	var decklists := GameSetup.seat_decks(DECKLIST, player_count)
	for i in player_count:
		fixture.players.append(ScriptedPlayer.new())
	fixture.engine.record_events = true
	fixture.engine.start(GameSetup.new(seed, load(SCENARIO), decklists))
	while keep_hands and fixture.engine.pending != null and fixture.engine.pending.kind == &"mulligan":
		fixture.answer("Keep")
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

# Answers the pending decision by picking cards by name, for SELECT_CARDS
func answer_cards(names: Array) -> String:
	var ids: Array = []
	for card_id in engine.pending.options:
		var card := state.card(card_id)
		if card.definition.name in names and card_id not in ids and ids.size() < names.size():
			ids.append(card_id)
	return answer(ids)

func pending_kind() -> StringName:
	return engine.pending.kind if engine.pending != null else &""

# Answers decisions with the scripted players until one of `kind` is pending
func advance_to_decision(kind: StringName, max_decisions: int = 500) -> bool:
	return advance_until(func(): return pending_kind() == kind, max_decisions)

func events_of(type: StringName) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event in engine.events:
		if event["type"] == type:
			result.append(event)
	return result

# Takes a card from anywhere (deck first) and puts it into play for `player`
func put_in_play(card_name: String, player: int = 0) -> CardState:
	var card := _find_anywhere(card_name, player)
	if card != null:
		engine.move_card(card, GameState.Zone.PLAY_AREA, false, player)
	return card

# Takes an encounter card that is not in play and puts it in `zone`
func put_encounter(card_name: String, zone: GameState.Zone, player: int = -1) -> CardState:
	var card := _find_encounter(card_name)
	if card != null:
		engine.move_card(card, zone, false, player)
	return card

# Moves an encounter card to the top of the encounter deck, so it is revealed next
func stack_encounter(card_name: String) -> CardState:
	var card := _find_encounter(card_name)
	if card != null:
		engine.move_card(card, GameState.Zone.ENCOUNTER_DECK, true)
	return card

# A card of another scenario's encounter sets is created on the spot
func _find_encounter(card_name: String) -> CardState:
	for zone in [GameState.Zone.ENCOUNTER_DECK, GameState.Zone.ENCOUNTER_DISCARD, GameState.Zone.REMOVED]:
		var card := card_named(card_name, zone)
		if card != null:
			return card
	var definition := CardDatabase.card_by_name(card_name)
	if definition == null or definition.encounter_set == "":
		return null
	return engine.create_card(definition, -1, GameState.Zone.REMOVED)

# Discards everything in the staging area, the active location and engaged enemies
func clear_encounter_area() -> void:
	for zone in [GameState.Zone.STAGING_AREA, GameState.Zone.ACTIVE_LOCATION]:
		for card in state.zone_cards(zone):
			engine.discard(card)
	for player in state.players:
		for card in state.engaged(player.index):
			engine.discard(card)

# Goes to the first enemy attack of round 1 with only `enemy_name` engaged with
# `player` and `shadow_name` as its shadow card. Stops at the "defend" decision.
func setup_attack(enemy_name: String, shadow_name: String = "Forest Gate", player: int = 0) -> CardState:
	advance_to_phase(GameState.Phase.TRAVEL)
	clear_encounter_area()
	var enemy := put_encounter(enemy_name, GameState.Zone.ENGAGED, player)
	stack_encounter(shadow_name)
	advance_to_decision(&"defend")
	return enemy

# Jumps to a quest stage; earlier stages and the other stage 3 leave the game
func current_quest_named(card_name: String) -> CardState:
	var card := card_named(card_name, GameState.Zone.QUEST_DECK)
	var stage := (card.definition as QuestCardData).stage
	for other in state.zone_cards(GameState.Zone.QUEST_DECK):
		if other != card and (other.definition as QuestCardData).stage <= stage:
			engine.move_card(other, GameState.Zone.REMOVED)
	engine.quest.advance_to(card)
	return card

# Replaces the pending action window with a new one, so its options include cards
# the test has just set up
func reopen_action_window() -> void:
	var decision := engine.pending
	assert(decision.type == Decision.Type.ACTION_WINDOW)
	var track = engine._track_of(decision)
	track.pending = null
	track.tasks.push_front(engine._action_window.bind(decision.player, decision.context.get("step", &"")))
	engine.run()

# Leaves only locations in the encounter deck and discard, and nothing in the
# staging area or engaged, so rounds pass without attacks or encounter effects
func quiet_encounter_deck() -> void:
	clear_encounter_area()
	for zone in [GameState.Zone.ENCOUNTER_DECK, GameState.Zone.ENCOUNTER_DISCARD]:
		for card in state.zone_cards(zone):
			if not card.is_type("Location"):
				engine.move_card(card, GameState.Zone.REMOVED)

func _find_anywhere(card_name: String, player: int) -> CardState:
	for zone in [GameState.Zone.DECK, GameState.Zone.HAND, GameState.Zone.DISCARD]:
		var card := card_named(card_name, zone, player)
		if card != null:
			return card
	return null

func card_named(card_name: String, which: GameState.Zone, owner: int = -1) -> CardState:
	return engine.find_in_zone(card_name, which, owner)

func hero(card_name: String) -> CardState:
	return card_named(card_name, GameState.Zone.PLAY_AREA, 0)

# Creates a card that is not in the game yet (one outside the fixture's deck)
func create(card_name: String, zone: GameState.Zone = GameState.Zone.HAND, player: int = 0) -> CardState:
	return engine.create_card(CardDatabase.card_by_name(card_name), player, zone)

# Moves a card of the player's deck into the hand, for setting up a test
func put_in_hand(card_name: String, player: int = 0) -> CardState:
	var card := card_named(card_name, GameState.Zone.DECK, player)
	if card != null:
		engine.move_card(card, GameState.Zone.HAND)
	return card
