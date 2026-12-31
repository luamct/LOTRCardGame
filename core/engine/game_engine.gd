class_name GameEngine
extends RefCounted

# Runs the rules on a GameState. Work is a queue of tasks (Callables) executed in
# order until one of them asks a player for a decision; submit() resumes it.
# Tasks scheduled with later() while a task (or an answer callback) runs go right
# after it, in the order they were scheduled, before anything queued earlier.
#
# Some steps are played by everyone at once (in_parallel: mulligan, planning,
# commit, engagement, attacks, action windows). Each player then gets a queue of
# their own, a Track, that stops at that player's decisions, so several decisions
# are open together and answers come in any order. The history keeps the order they
# came in, so a replay is the same game. A track that asks someone else (a response
# to what the player did) holds the others until that is answered.
# The engine never waits on time or animation: the presentation listens to
# `event_emitted` and plays it back at its own pace.
#
# The phase rules live in QuestRules (quest, travel, stages), EncounterRules
# (engagement) and CombatRules; this file holds the task queue, the primitive
# actions card scripts use, setup, the round structure and playing cards.

signal event_emitted(event: Dictionary)
# A player's answer was accepted (the UI shows the decisions open after it)
signal answered(player: int)

const STARTING_HAND_SIZE := 6
const MAX_THREAT := 50
const DECKS: Array[GameState.Zone] = [GameState.Zone.DECK, GameState.Zone.ENCOUNTER_DECK]
const MAX_TASKS_PER_RUN := 100000

var state: GameState
var setup: GameSetup
# The first decision open, in turn order; null when the engine waits on no one
var pending: Decision:
	get:
		var open := pendings()
		return open[0] if not open.is_empty() else null
# Every accepted answer, in order: {"player": int, "answer": Variant, "kind": the
# decision's kind}, plus "auto": true for answers the table gave by itself (a window
# the player let pass) and "block": the parallel step it was given in, if any.
# "only_helps": true marks an automatic answer that was the decision's `automatic` one
var history: Array = []
# Where each phase began, as {"at": history index, "round": int, "phase": Phase}.
# Recorded while the game runs, so a replay rebuilds them too
var phase_marks: Array[Dictionary] = []
# When true, emitted events are also kept in `events` (used by tests)
var record_events: bool = false
var events: Array[Dictionary] = []
# Deck cards left out because their text is not implemented yet
var excluded_cards: Array[String] = []

var quest: QuestRules
var encounter: EncounterRules
var combat: CombatRules

# A queue of tasks and the decision it waits on: the game's own (owner -1), or one
# player's during a parallel step
class Track:
	var owner: int
	var block: int
	var tasks: Array[Callable] = []
	var insert_at: int = 0
	var pending: Decision
	# The cards this player is using now, innermost last: {"at": the index in `history` of
	# the answer that started it, "card"}. Like phase_marks, notes on the history, which
	# every replay takes again (see cancel_point)
	var uses: Array[Dictionary] = []
	# How long the history was when this player last saw a card of a deck
	var learned_at := -1

	func _init(track_owner: int, track_block: int) -> void:
		owner = track_owner
		block = track_block

var _main := Track.new(-1, -1)
# The players' tracks of the parallel step under way, in turn order; empty otherwise
var _tracks: Array[Track] = []
# Where later() puts tasks: the track running now
var _current := _main
var _decisions_opened := 0
var _blocks := 0
var _end_of_phase: Array[Callable] = []
var _end_of_round: Array[Callable] = []
# The card whose text is running now and has done nothing yet (see resolve_effect)
var _unannounced: CardState
var _sources: Array[CardState] = []
var _sources_dirty: bool = true

func _init() -> void:
	quest = QuestRules.new(self)
	encounter = EncounterRules.new(self)
	combat = CombatRules.new(self)

# ---------------------------------------------------------------- Lifecycle

func start(game_setup: GameSetup) -> void:
	setup = game_setup
	state = GameState.new()
	state.rng.seed = setup.seed
	for i in setup.decklists.size():
		state.players.append(PlayerState.new(i))
	later(_setup_game)
	run()

# Answers the player's open decision. Returns "" on success or the reason it was
# refused. `auto` marks an answer the player did not choose (undo skips those)
func submit(player: int, answer: Variant, auto: bool = false) -> String:
	var decision := pending_for(player)
	if decision == null:
		var open := pendings()
		if open.is_empty():
			return "no decision is pending"
		return "decision belongs to player %d" % open[0].player
	var normalized: Variant = decision.normalize(answer)
	if normalized == null:
		return "invalid answer %s for %s" % [var_to_str(answer), decision]
	var error := _validate_extra(decision, normalized)
	if error != "":
		return error

	var track := _track_of(decision)
	var entry := {"player": player, "answer": normalized, "kind": decision.kind}
	if auto:
		entry["auto"] = true
		if decision.automatic != null and normalized == decision.automatic:
			entry["only_helps"] = true
	if track.block >= 0:
		entry["block"] = track.block
	history.append(entry)
	_answer(track, normalized)
	answered.emit(player)
	return ""

# The decisions that can be answered now, in turn order
func pendings() -> Array[Decision]:
	var open: Array[Decision] = []
	if _tracks.is_empty():
		if _main.pending != null:
			open.append(_main.pending)
		return open
	for track in _tracks:
		if track.pending != null and track.pending.player != track.owner:
			open.append(track.pending)
			return open
	for track in _tracks:
		if track.pending != null:
			open.append(track.pending)
	return open

func pending_for(player: int) -> Decision:
	for decision in pendings():
		if decision.player == player:
			return decision
	return null

# Whether the game waits on this player's decision now
func is_deciding(player: int) -> bool:
	return pending_for(player) != null

func run() -> void:
	var count := 0
	while not state.game_over:
		var track := _next_track()
		if track == null:
			break
		_current = track
		track.insert_at = 0
		var task: Callable = track.tasks.pop_front()
		task.call()
		count += 1
		if count > MAX_TASKS_PER_RUN:
			push_error("GameEngine: too many tasks without a decision, stopping")
			break
	# Tasks scheduled from outside a task (tests, tools) go to the front of the queue
	_current = _main
	_main.insert_at = 0

# The track whose next task runs now: the main one, or during a parallel step the
# first player's track with work and no question open, unless a track waits on
# someone else's answer. Ends the parallel step when every track is done
func _next_track() -> Track:
	if _tracks.is_empty():
		return _main if _main.pending == null and not _main.tasks.is_empty() else null
	for track in _tracks:
		if track.pending != null and track.pending.player != track.owner:
			return null
	for track in _tracks:
		if track.pending == null and not track.tasks.is_empty():
			return track
	for track in _tracks:
		if track.pending != null:
			return null
	_tracks.clear()
	return _next_track()

func _answer(track: Track, answer: Variant) -> void:
	var decision := track.pending
	track.pending = null
	_current = track
	track.insert_at = 0
	decision.on_answer.call(answer)
	run()
	_refresh_open_decisions()

func _track_of(decision: Decision) -> Track:
	for track in _tracks:
		if track.pending == decision:
			return track
	return _main

# What another player did may change what the others can choose: their open
# decisions get their options again. One left with nothing to choose but "none" is
# answered here, the same way on every replay, so it needs no entry in the history
func _refresh_open_decisions() -> void:
	for track: Track in _tracks.duplicate():
		var decision := track.pending
		if decision == null or not decision.refresh.is_valid() or state.game_over:
			continue
		var options: Array = decision.refresh.call()
		if options == decision.options:
			continue
		decision.options = options
		decision.version += 1
		if decision.type == Decision.Type.SELECT_CARDS:
			decision.max_count = mini(decision.max_count, options.size())
			if options.is_empty() and decision.min_count == 0:
				_answer(track, [])
				return
		emit(&"decision_requested", {"player": decision.player, "type": decision.type, "kind": decision.kind})

# Runs `task` for every player still in the game at once, each in a track of their
# own; the game goes on when all of them are done. Inside a player's track (a
# trigger during planning, say) there is no step to split: they run one after the other
func in_parallel(task: Callable) -> void:
	if _current != _main:
		for player in state.turn_order():
			later(func(): task.call(player))
		return
	later(_start_parallel.bind(task))

func _start_parallel(task: Callable) -> void:
	_blocks += 1
	for player in state.turn_order():
		var track := Track.new(player, _blocks)
		track.tasks.append(func(): task.call(player))
		_tracks.append(track)

func to_save() -> Dictionary:
	return {"setup": setup.to_dict(), "history": history.duplicate(true)}

# Rebuilds a game by starting it again and replaying every answer. A `tolerant`
# replay (undoing one player's answer while the others' stay) skips answers that no
# longer fit: the player has no decision of that kind open, or it no longer allows them
static func from_save(data: Dictionary, tolerant: bool = false) -> GameEngine:
	var engine := GameEngine.new()
	var error := engine._replay(data, tolerant)
	if error != "":
		push_error("Replay diverged: " + error)
	return engine

# The game of a save that may come from an older version of the rules: null when its
# answers don't all fit this one, since half a game is not the game that was saved
static func from_old_save(data: Dictionary) -> GameEngine:
	var engine := GameEngine.new()
	return engine if engine._replay(data, false) == "" else null

# Starts the saved game and answers it again. Returns why it stopped, or ""
func _replay(data: Dictionary, tolerant: bool) -> String:
	start(GameSetup.from_dict(data["setup"]))
	for entry: Dictionary in data["history"]:
		var player := int(entry["player"])
		if tolerant:
			var open := pending_for(player)
			if open == null or (entry.has("kind") and String(open.kind) != String(entry["kind"])):
				continue
		var error := submit(player, entry["answer"], entry.get("auto", false))
		if error != "" and not tolerant:
			return error
	return ""

# ---------------------------------------------------------------- Undo
# Going back is playing the game again with fewer answers: the engine is
# deterministic, so the first `count` answers rebuild exactly the state that
# existed after them, with the decision that came next open again.

func save_until(count: int) -> Dictionary:
	return {"setup": setup.to_dict(), "history": history.slice(0, count).duplicate(true)}

func rewound(count: int) -> GameEngine:
	return GameEngine.from_save(save_until(count))

# Undo for one player: their last answer that was not automatic goes, and so does
# everything after it, except the other players' answers given in the same parallel
# step (they were choosing at the same time, so they stay). Returns the save to
# rebuild tolerantly (from_save), or an empty one when there is nothing to undo
func undo_save(player: int) -> Dictionary:
	return _save_without(player, undo_point(player))

# The same for the whole play or ability whose choice the player has open: the card goes
# back to where it was, with everything it cost (see cancel_point)
func cancel_save(player: int) -> Dictionary:
	return _save_without(player, cancel_point(player))

func _save_without(player: int, at: int) -> Dictionary:
	if at < 0:
		return {}
		return {}
	var block: int = history[at].get("block", -1)
	var kept := history.slice(0, at)
	for i in range(at + 1, history.size()):
		var entry: Dictionary = history[i]
		if block < 0 or entry.get("block", -1) != block:
			break
		if int(entry["player"]) != player:
			kept.append(entry)
	return {"setup": setup.to_dict(), "history": kept.duplicate(true)}

func undone(player: int) -> GameEngine:
	var save := undo_save(player)
	return GameEngine.from_save(save, true) if not save.is_empty() else null

# How many answers to keep so `player` is back at their last decision that was not
# answered automatically; -1 when there is nothing to undo
func undo_point(player: int) -> int:
	for i in range(history.size() - 1, -1, -1):
		if _is_choice_of(history[i], player):
			return i
	return -1

# How many answers to keep to take back the card the player is using, while it asks them
# something: a card played, an ability, a response. -1 when the open decision isn't such a
# choice: a step of the game, an effect the encounter deck imposes, or another card's
# response, which has its own way to decline. -1 too once the card has shown a card of a
# deck: canceling is not for peeking (undo, which is lenient, still goes back)
func cancel_point(player: int) -> int:
	var decision := pending_for(player)
	if decision == null or decision.type == Decision.Type.ACTION_WINDOW or decision.kind == &"response":
		return -1
	var track := _track_of(decision)
	if track.uses.is_empty():
		return -1
	var use: Dictionary = track.uses[-1]
	if int(history[use["at"]]["player"]) != player or track.learned_at > use["at"]:
		return -1
	if decision.context.get("responders", [use["card"]]) != [use["card"]]:
		return -1
	for i in range(state.resolving.size() - 1, -1, -1):
		var entry: Dictionary = state.resolving[i]
		if entry["track"] == track.owner:
			if entry["card"] != use["card"] and state.card(entry["card"]).owner < 0:
				return -1
			break
	return use["at"]

# How many answers to keep to go back to the start of the current phase. When
# nothing was chosen in it yet, the start of the latest phase where something was
func phase_start_point(player: int) -> int:
	for i in range(phase_marks.size() - 1, -1, -1):
		var at: int = phase_marks[i]["at"]
		for j in range(at, history.size()):
			if _is_choice_of(history[j], player):
				return at
	return -1

static func _is_choice_of(entry: Dictionary, player: int) -> bool:
	return int(entry["player"]) == player and not entry.get("auto", false)

# The player's last answer starts using `card`, until _end_use. A card that responds to
# being played is still the same play
func _begin_use(card: CardState) -> void:
	var at := history.size() - 1
	if not _current.uses.is_empty() and _current.uses[-1]["card"] == card.id:
		at = _current.uses[-1]["at"]
	_current.uses.append({"at": at, "card": card.id})

func _end_use() -> void:
	_current.uses.pop_back()

# ---------------------------------------------------------------- Tasks and decisions

# Runs `task` after the current task and whatever it scheduled before
func later(task: Callable) -> void:
	_announce_effect()
	_current.insert_at = mini(_current.insert_at, _current.tasks.size())
	_current.tasks.insert(_current.insert_at, task)
	_current.insert_at += 1

func at_end_of_phase(task: Callable) -> void:
	_end_of_phase.append(task)

func at_end_of_round(task: Callable) -> void:
	_end_of_round.append(task)

# Queues a question. Code after this call runs before the answer arrives.
func ask(decision: Decision) -> void:
	later(_open.bind(decision))

# Asks `player` to pick between min_count and max_count of `cards`; `callback` gets
# the chosen CardStates. A single card is asked about too: the click on it is part of
# playing. With no card there is no question, nor callback when a choice was required.
# What just happens to the player goes through select_or_take() instead.
# `source`, when given, lists the cards again after other players' answers (see
# Decision.refresh): for choices among cards anyone may take
func select_cards(player: int, kind: StringName, prompt: String, cards: Array, min_count: int, max_count: int, callback: Callable, context: Dictionary = {}, source: Callable = Callable()) -> void:
	if cards.is_empty() and min_count > 0:
		return
	min_count = mini(min_count, cards.size())
	max_count = mini(max_count, cards.size())
	if max_count == 0:
		later(callback.bind([]))
		return
	var decision := card_choice(player, kind, prompt, cards, callback)
	decision.min_count = min_count
	decision.max_count = max_count
	decision.context = context
	if source.is_valid():
		decision.refresh = func() -> Array:
			return source.call().map(func(card: CardState): return card.id)
	ask(decision)

# select_cards() for exactly `count` cards, taken without asking when there are no others
# to take: losses the encounter deck imposes, searches, and steps the rules force
func select_or_take(player: int, kind: StringName, prompt: String, cards: Array, count: int, callback: Callable) -> void:
	if not cards.is_empty() and cards.size() <= count:
		later(callback.bind(cards.duplicate()))
		return
	select_cards(player, kind, prompt, cards, count, count, callback)

# A choice of one of `cards`, built but not asked: for CardScript.response_choice
func card_choice(player: int, kind: StringName, prompt: String, cards: Array, callback: Callable) -> Decision:
	var ids: Array = cards.map(func(card: CardState): return card.id)
	var decision := Decision.new(Decision.Type.SELECT_CARDS, player, prompt, ids, func(answer: Array):
		callback.call(answer.map(func(card_id: int): return state.card(card_id))))
	decision.min_count = 1
	decision.max_count = 1
	decision.kind = kind
	return decision

# The same for a choice of one of the strings in `options`
func option_choice(player: int, kind: StringName, prompt: String, options: Array, callback: Callable) -> Decision:
	var decision := Decision.new(Decision.Type.CHOOSE_OPTION, player, prompt, options, callback)
	decision.kind = kind
	return decision

# Asks `player` to pick one of the strings in `options`; skipped when there is only one.
# `automatic`, when given, is the option a table may take by itself (Decision.automatic)
func choose_option(player: int, kind: StringName, prompt: String, options: Array, callback: Callable, context: Dictionary = {}, automatic: Variant = null) -> void:
	if options.size() == 1:
		later(callback.bind(options[0]))
		return
	var decision := option_choice(player, kind, prompt, options, callback)
	decision.context = context
	decision.automatic = automatic
	ask(decision)

# Asks `chooser` to pick a player still in the game; skipped when there is only one
func choose_player(chooser: int, prompt: String, callback: Callable, candidates: Array = []) -> void:
	var options: Array = candidates if not candidates.is_empty() else Array(state.turn_order())
	if options.size() == 1:
		later(callback.bind(options[0]))
		return
	var decision := Decision.new(Decision.Type.CHOOSE_PLAYER, chooser, prompt, options, callback)
	decision.kind = &"choose_player"
	ask(decision)

func emit(type: StringName, data: Dictionary = {}) -> void:
	_announce_effect()
	if type == &"encounter_peeked" or (type == &"card_moved" and data["from"] in DECKS and not data["face_down"]):
		_current.learned_at = history.size()
	data["type"] = type
	if record_events:
		events.append(data)
	event_emitted.emit(data)

# Runs `effect`, the text of a card in play: a Forced effect, a Response, an Action, a
# shadow. From the first thing it does until the last one is done, its questions
# included, the card is in state.resolving, between the events effect_started and
# effect_ended: the table holds it up meanwhile. A text that does nothing is not
# announced, so hooks that most cards ignore can all go through here
func resolve_effect(card: CardState, effect: Callable) -> void:
	var before := state.effects_begun
	var outer := _unannounced
	_unannounced = card
	effect.call()
	_unannounced = null
	if state.effects_begun > before:
		later(end_effect.bind(before))
	_unannounced = outer

func _announce_effect() -> void:
	if _unannounced != null:
		var card := _unannounced
		_unannounced = null
		begin_effect(card)

# The two ends of resolve_effect, for an effect that can be answered before it happens
# (a shadow, "when revealed"). Returns the effect's id
func begin_effect(card: CardState) -> int:
	var id := state.effects_begun
	state.effects_begun += 1
	# A treachery or an event is set aside while it resolves: that already shows it
	if card.zone != GameState.Zone.SET_ASIDE:
		state.resolving.append({"id": id, "card": card.id, "track": _current.owner})
		emit(&"effect_started", {"effect": id, "card": card.id})
	return id

func end_effect(id: int) -> void:
	for entry in state.resolving:
		if entry["id"] == id:
			state.resolving.erase(entry)
			emit(&"effect_ended", {"effect": id, "card": entry["card"]})
			return

# The effects a player's track was resolving end with it, when the player is eliminated
func _abandon(track: Track) -> void:
	track.tasks.clear()
	track.uses.clear()
	track.pending = null
	for entry in state.resolving.duplicate():
		if entry["track"] == track.owner:
			end_effect(entry["id"])

# A line for the game log, for effects that have no event of their own
func log(text: String) -> void:
	emit(&"log", {"text": text})

func _open(decision: Decision) -> void:
	if _current.owner >= 0 and state.players[_current.owner].eliminated:
		_abandon(_current)
		return
	decision.id = _decisions_opened
	_decisions_opened += 1
	if decision.type == Decision.Type.SELECT_CARDS and decision.options.any(func(id: int): return state.card(id).zone in DECKS):
		_current.learned_at = history.size()
	_current.pending = decision
	emit(&"decision_requested", {"player": decision.player, "type": decision.type, "kind": decision.kind})

# ---------------------------------------------------------------- Queries

func script_of(card: CardState) -> CardScript:
	return CardScripts.for_card(card.definition)

# Printed value + modifiers + constant abilities of cards in play, never below 0
const ORC_GUARD := {&"hit_points": 1, &"attack": 1, &"defense": 1}

func stat(card: CardState, stat_name: StringName) -> int:
	var value: int = ORC_GUARD.get(stat_name, 0) if card.is_orc_guard() else card.definition.get(stat_name)
	for modifier in state.modifiers:
		if modifier.card_id == card.id and modifier.stat == stat_name:
			value += modifier.amount
	for source in in_play_with_scripts():
		value += script_of(source).modify_stat(self, source, card, stat_name)
	return maxi(value, 0)

# Printed traits plus the ones given by cards in play (Steward of Gondor). Rules and card
# text always ask here, never the definition
func has_trait(card: CardState, trait_name: String) -> bool:
	if card.definition.has_trait(trait_name):
		return true
	for source in in_play_with_scripts():
		if script_of(source).grants_trait(self, source, card, trait_name):
			return true
	return false

func prevents(what: StringName, target: Variant) -> bool:
	if target is CardState:
		var key := _prevention_key(what)
		for modifier in state.modifiers:
			if modifier.card_id == target.id and modifier.stat == key:
				return true
	for source in in_play_with_scripts():
		if script_of(source).prevents(self, source, what, target):
			return true
	return false

# Face-up cards in play that have a card script: the ones whose text can be active
func in_play_with_scripts() -> Array[CardState]:
	if _sources_dirty:
		_sources.clear()
		for card: CardState in state.cards.values():
			if card.zone in GameState.IN_PLAY_ZONES and not card.face_down and script_of(card) != null:
				_sources.append(card)
		_sources.sort_custom(func(a: CardState, b: CardState): return a.id < b.id)
		_sources_dirty = false
	return _sources

func staging_threat() -> int:
	var total := 0
	for card in state.zone_cards(GameState.Zone.STAGING_AREA):
		if not prevents(&"contribute_threat", card):
			total += stat(card, &"threat")
	for modifier in state.modifiers:
		if modifier.stat == &"staging_threat":
			total += modifier.amount
	return maxi(total, 0)

func committed_willpower() -> int:
	var total := 0
	for card in state.all_characters():
		if card.committed:
			total += stat(card, &"willpower")
	return total

func find_in_zone(card_name: String, which: GameState.Zone, owner: int = -1) -> CardState:
	for card in state.zone_cards(which, owner):
		if card.definition.name == card_name:
			return card
	return null

func find_in_play(card_name: String) -> CardState:
	for card: CardState in state.cards.values():
		if card.definition.name == card_name and card.zone in GameState.IN_PLAY_ZONES and card.zone != GameState.Zone.SHADOW:
			return card
	return null

# Cards a player controls in play: their play area and their attachments anywhere
func controlled_in_play(player: int) -> Array[CardState]:
	var result: Array[CardState] = state.zone_cards(GameState.Zone.PLAY_AREA, player)
	for card in state.zone_cards(GameState.Zone.ATTACHED):
		if card.controller == player:
			result.append(card)
	return result

func ready_characters(player: int) -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(state.characters(player).filter(func(c: CardState): return not c.exhausted))
	return result

func payers_for(player: int, card: CardState) -> Array[CardState]:
	var sphere := card.definition.sphere
	var result: Array[CardState] = []
	result.assign(state.heroes(player).filter(func(hero: CardState):
		return sphere == "Neutral" or hero.definition.sphere == sphere))
	return result

func available_resources(player: int, card: CardState) -> int:
	var total := 0
	for hero in payers_for(player, card):
		total += hero.resources
	return total

func can_play(player: int, card: CardState) -> bool:
	return play_blocker(player, card) == ""

# Why the player can't play the card now, for the table to say; empty when they can
func play_blocker(player: int, card: CardState) -> String:
	var name := card.definition.name
	if card.zone != GameState.Zone.HAND or card.controller != player:
		return "%s is not in your hand" % name
	var script := script_of(card)
	var planning := state.phase == GameState.Phase.PLANNING
	match card.definition.type:
		"Ally", "Attachment":
			if not planning:
				return "%ss are played in the planning phase" % card.definition.type
			if card.definition.type == "Attachment":
				if script == null:
					return "%s is not implemented yet" % name
				if attach_targets(card).is_empty():
					return "%s has nothing it can be attached to" % name
		"Event":
			if script == null:
				return "%s is not implemented yet" % name
		_:
			return "%s can't be played from the hand" % name
	if card.definition.is_unique and find_in_play(card.definition.name) != null:
		return "%s is unique, and a copy is already in play" % name
	if script != null and not script.can_play(self, card):
		return "%s can't be played right now: what it needs isn't there" % name
	if card.definition.cost < 0:
		return ""
	var cost := stat(card, &"cost")
	var available := available_resources(player, card)
	if available < cost:
		var sphere := card.definition.sphere
		var payers := "your heroes" if sphere == "" or sphere == "Neutral" else "your %s heroes" % sphere
		return "%s costs %d, and %s have %d resource%s" % [name, cost, payers, available, "" if available == 1 else "s"]
	if CardScripts.overrides(card.definition, &"valid_payment") and payment_options(player, card).is_empty():
		return "%s can't be paid with the resources your heroes have" % name
	return ""

# Every action a player may take in an action window right now
func legal_actions(player: int) -> Array:
	var options: Array = [{"type": "pass"}]
	for card in state.zone_cards(GameState.Zone.HAND, player):
		if can_play(player, card):
			options.append({"type": "play", "card": card.id})
	for owner in state.players.size():
		for card in controlled_in_play(owner):
			var script := script_of(card)
			if script != null:
				for action in script.get_actions_for(self, card, player):
					options.append({"type": "activate", "card": card.id, "action": action})
	for card in state.zone_cards(GameState.Zone.STAGING_AREA):
		var script := script_of(card)
		if script != null:
			for action in script.get_actions_for(self, card, player):
				options.append({"type": "activate", "card": card.id, "action": action})
	return options

# ---------------------------------------------------------------- Actions for card scripts

func create_card(definition: CardData, owner: int, which: GameState.Zone) -> CardState:
	var card := CardState.new(state.next_card_id, definition, owner)
	state.next_card_id += 1
	state.cards[card.id] = card
	card.zone = which
	card.controller = owner if which in GameState.PLAYER_ZONES else -1
	state.zone(which, card.controller).append(card.id)
	_sources_dirty = true
	emit(&"card_created", {"card": card.id, "zone": which, "owner": owner})
	return card

# Moves a card to the end (bottom) of a zone, or to the front (top) with to_top.
# `player` picks whose zone for player zones; by default the card's owner.
func move_card(card: CardState, to: GameState.Zone, to_top: bool = false, player: int = -1) -> void:
	var from := card.zone
	state.zone(from, card.controller).erase(card.id)
	if from in GameState.IN_PLAY_ZONES and to not in GameState.IN_PLAY_ZONES:
		_leave_play(card)
	if to != GameState.Zone.ATTACHED and to != GameState.Zone.SHADOW:
		card.attached_to = -1
	if to != GameState.Zone.SHADOW and not (to == GameState.Zone.ENGAGED and card.owner >= 0):
		card.face_down = false

	if to in GameState.PLAYER_ZONES:
		card.controller = player if player >= 0 else card.owner
	elif to == GameState.Zone.ATTACHED:
		if player >= 0:
			card.controller = player
		elif card.owner >= 0:
			card.controller = card.owner
		else:
			card.controller = state.card(card.attached_to).controller
	else:
		card.controller = -1
	card.zone = to

	var target := state.zone(to, card.controller if to in GameState.PLAYER_ZONES else -1)
	if to_top:
		target.push_front(card.id)
	else:
		target.append(card.id)
	_sources_dirty = true
	emit(&"card_moved", {"card": card.id, "from": from, "to": to, "owner": card.owner,
		"controller": card.controller, "attached_to": card.attached_to, "face_down": card.face_down})
	if from in GameState.IN_PLAY_ZONES and to not in GameState.IN_PLAY_ZONES:
		trigger(&"left_play", {"card": card, "from": from})

# Player cards go to the top of their owner's discard pile, encounter cards to the encounter discard
func discard(card: CardState) -> void:
	var script := script_of(card)
	var instead := script.discard_destination(self, card) if script != null else -1
	if instead >= 0:
		move_card(card, instead, instead == GameState.Zone.ENCOUNTER_DECK)
		return
	if card.owner >= 0:
		move_card(card, GameState.Zone.DISCARD, true)
	else:
		move_card(card, GameState.Zone.ENCOUNTER_DISCARD, true)

func attach(attachment: CardState, host: CardState, controller: int = -1) -> void:
	attachment.attached_to = host.id
	move_card(attachment, GameState.Zone.ATTACHED, false, controller)
	emit(&"card_attached", {"card": attachment.id, "host": host.id})

func put_into_play(card: CardState, player: int) -> void:
	move_card(card, GameState.Zone.PLAY_AREA, false, player)
	trigger(&"entered_play", {"card": card})

# `player` takes control of a character in play, as it is, and of what is attached to it
func give_control(card: CardState, player: int) -> void:
	move_card(card, GameState.Zone.PLAY_AREA, false, player)
	for attachment in state.attachments(card.id):
		attachment.controller = player

func draw(player: int, amount: int) -> void:
	if amount <= 0:
		return
	if prevents(&"draw", player):
		emit(&"draw_prevented", {"player": player})
		return
	for i in amount:
		var deck := state.zone(GameState.Zone.DECK, player)
		if deck.is_empty():
			return
		var top := state.card(deck[0])
		if top.owner < 0:
			self.log("%s is discarded instead of the draw" % top.definition.name)
			discard(top)
			return
		move_card(top, GameState.Zone.HAND)

func shuffle(which: GameState.Zone, owner: int = -1) -> void:
	var ids := state.zone(which, owner)
	for i in range(ids.size() - 1, 0, -1):
		var j := state.rng.randi_range(0, i)
		var tmp := ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
	if which == GameState.Zone.DECK:
		var on_top := ids.filter(func(id: int): return state.card(id).owner < 0)
		for id in on_top:
			ids.erase(id)
			ids.push_front(id)
	emit(&"zone_shuffled", {"zone": which, "owner": owner})

func exhaust(card: CardState) -> void:
	if card.exhausted:
		return
	card.exhausted = true
	emit(&"card_exhausted", {"card": card.id, "exhausted": true})

func ready_card(card: CardState) -> void:
	if not card.exhausted:
		return
	card.exhausted = false
	emit(&"card_exhausted", {"card": card.id, "exhausted": false})

func add_resources(card: CardState, amount: int) -> void:
	card.resources = maxi(card.resources + amount, 0)
	emit(&"resources_changed", {"card": card.id, "resources": card.resources})

# Pays `amount` from the heroes able to pay for `card`, spreading it as needed
func pay(player: int, card: CardState, amount: int) -> void:
	var payment := _auto_payment(player, card, amount)
	for hero_id in payment:
		add_resources(state.card(hero_id), -payment[hero_id])

func raise_threat(player: int, amount: int) -> void:
	var player_state := state.players[player]
	if player_state.eliminated:
		return
	player_state.threat = maxi(player_state.threat + amount, 0)
	emit(&"threat_changed", {"player": player, "threat": player_state.threat})
	if player_state.threat >= MAX_THREAT:
		eliminate(player, "threat reached %d" % MAX_THREAT)

func reduce_threat(player: int, amount: int) -> void:
	raise_threat(player, -amount)

# Progress on a location explores it when it reaches its quest points; progress on
# the current quest card can defeat the stage
func add_progress(card: CardState, amount: int) -> void:
	if amount <= 0 or card.zone not in GameState.IN_PLAY_ZONES:
		return
	card.progress += amount
	emit(&"progress_changed", {"card": card.id, "progress": card.progress})
	if card.is_type("Location") and card.progress >= stat(card, &"quest_points"):
		quest.explore(card)
	elif card.is_type("Quest") and card == state.current_quest():
		quest.check_stage_defeated()

func deal_damage(card: CardState, amount: int) -> void:
	if amount <= 0 or card.zone not in GameState.IN_PLAY_ZONES:
		return
	card.damage += amount
	emit(&"damage_changed", {"card": card.id, "damage": card.damage, "amount": amount})
	if card.damage >= stat(card, &"hit_points"):
		destroy(card)
	else:
		trigger(&"damaged", {"card": card, "amount": amount})

func heal(card: CardState, amount: int) -> void:
	var healed := mini(amount, card.damage)
	if healed <= 0:
		return
	card.damage -= healed
	emit(&"damage_changed", {"card": card.id, "damage": card.damage, "amount": -healed})

func remove_progress(card: CardState, amount: int) -> void:
	var removed := mini(amount, card.progress)
	if removed <= 0:
		return
	card.progress -= removed
	emit(&"progress_changed", {"card": card.id, "progress": card.progress})

# Attachments the card can go on: the script's choice, less hosts that refuse attachments
func attach_targets(card: CardState) -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(script_of(card).attach_targets(self, card).filter(func(host: CardState): return not prevents(&"receive_attachment", host)))
	return result

# Characters go to their owner's discard pile, enemies to the victory display or encounter discard
func destroy(card: CardState) -> void:
	var controller := card.controller
	emit(&"card_destroyed", {"card": card.id})
	if card.definition.victory_points > 0 and card.owner < 0:
		move_card(card, GameState.Zone.VICTORY_DISPLAY)
	else:
		discard(card)
	notify_left_play(card)
	trigger(&"destroyed", {"card": card, "controller": controller})
	if card.is_type("Hero") and controller >= 0 and state.heroes(controller).is_empty():
		eliminate(controller, "all heroes were destroyed")

# Keeps `card` from readying in this refresh phase (see CardScript.before_refresh);
# `on` false lets it ready again
func keep_exhausted(card: CardState, on: bool = true) -> void:
	if on:
		card.used_this_phase["keep_exhausted"] = true
	else:
		card.used_this_phase.erase("keep_exhausted")

func notify_left_play(gone: CardState) -> void:
	for source in in_play_with_scripts().duplicate():
		if source.zone in GameState.IN_PLAY_ZONES:
			script_of(source).after_card_left_play(self, source, gone)

# Makes `prevents(what, card)` true until `duration` ends: the lasting effect of an
# event, such as Feint's "that enemy cannot attack"
func add_prevention(card: CardState, what: StringName, duration: Modifier.Duration, source: CardState = null) -> void:
	add_modifier(card, _prevention_key(what), 1, duration, source)

static func _prevention_key(what: StringName) -> StringName:
	return StringName("prevents_" + what)

func add_modifier(card: CardState, stat_name: StringName, amount: int, duration: Modifier.Duration, source: CardState = null) -> void:
	state.modifiers.append(Modifier.new(card.id, stat_name, amount, duration, -1 if source == null else source.id))
	emit(&"stats_changed", {"card": card.id})

# Something happened that cards may react to. Forced reactions of cards in play run
# first (CardScript.on_trigger), then one window opens for Responses: events from a
# player's hand or abilities of cards they control in play (CardScript.responds_to /
# respond). The players take turns, one response at a time from the first player on,
# until all of them pass in a row, so a response gives those who passed another chance.
# Nothing is asked of a player when none of their cards can respond, and each card
# responds once per trigger. Triggers and their context:
#   &"entered_play"      {"card"}               a character was played or put into play
#   &"played"            {"card", "player"}     an ally was played from the hand, not put into play
#   &"committed"         {"card", "player"}     a character committed to the quest
#   &"explored"          {"card"}               a location was explored
#   &"when_revealed"     {"card", "cancelled"}  an encounter card with "when revealed" text
#   &"revealed"          {"card"}               any card revealed from the encounter deck
#   &"shadow"            {"card", "cancelled", "attack"}  a shadow effect about to resolve
#   &"shadow_dealt"      {"card", "enemy"}
#   &"defender_declared" {"enemy", "defender", "attack"}
#   &"attack_destroyed"  {"enemy", "attackers", "player"}  a player attack destroyed the enemy
#   &"damaged"           {"card", "amount"}     after a card in play suffered damage
#   &"destroyed"         {"card", "controller"}
#   &"left_play"         {"card", "from"}       after any card left play
#   &"traveled"          {"card", "player"}     the player is the first player
#   &"quest_failed"      {"threat", "willpower"}  the players quested unsuccessfully
func trigger(name: StringName, context: Dictionary) -> void:
	if state.game_over:
		return
	later(_run_trigger.bind(name, context))

func _run_trigger(name: StringName, context: Dictionary) -> void:
	for source in in_play_with_scripts().duplicate():
		if CardScripts.overrides(source.definition, &"on_trigger"):
			later(func():
				if source.zone in GameState.IN_PLAY_ZONES:
					resolve_effect(source, script_of(source).on_trigger.bind(self, source, name, context)))
	later(_offer_response.bind(state.first_player, 0, name, context))

func eliminate(player: int, reason: String) -> void:
	var player_state := state.players[player]
	if player_state.eliminated:
		return
	player_state.eliminated = true
	for track in _tracks:
		if track.owner == player:
			_abandon(track)
	emit(&"player_eliminated", {"player": player, "reason": reason})
	for enemy in state.engaged(player):
		move_card(enemy, GameState.Zone.STAGING_AREA)
	for card in state.zone_cards(GameState.Zone.PLAY_AREA, player):
		move_card(card, GameState.Zone.REMOVED)
	if state.active_players().is_empty():
		end_game(GameState.Result.DEFEAT, "Every player was eliminated (%s)" % reason)
	elif state.first_player == player:
		_pass_first_player()

func end_game(result: GameState.Result, reason: String) -> void:
	if state.game_over:
		return
	state.result = result
	state.end_reason = reason
	_main.tasks.clear()
	_main.insert_at = 0
	_main.pending = null
	_tracks.clear()
	emit(&"game_over", {"result": result, "reason": reason, "score": score()})

# Official scoring, lower is better: threat, threat cost of the dead heroes, damage on the
# others and 10 per completed round (the game ends during one, which doesn't count), less
# the victory points. An eliminated player counts as 50 threat with every hero dead
func score() -> int:
	var total := 10 * maxi(state.round_number - 1, 0)
	for player in state.players:
		total += MAX_THREAT if player.eliminated else player.threat
	for card: CardState in state.cards.values():
		if card.owner < 0 or not card.is_type("Hero"):
			continue
		if state.players[card.owner].eliminated or card.zone == GameState.Zone.DISCARD:
			total += card.definition.threat_cost
		else:
			total += card.damage
	for card in state.zone_cards(GameState.Zone.VICTORY_DISPLAY):
		total -= card.definition.victory_points
	return total

# ---------------------------------------------------------------- Setup

func _setup_game() -> void:
	for player in state.players:
		var decklist := setup.decklists[player.index]
		decklist.load()
		for hero in decklist.heroes:
			# A unique hero another player already has stays out of play (rules, Unique
			# Cards). The lobby doesn't start such a game: this is for saves made before
			if hero.is_unique and find_in_play(hero.name) != null:
				continue
			create_card(hero, player.index, GameState.Zone.PLAY_AREA)
			player.threat += hero.threat_cost
		emit(&"threat_changed", {"player": player.index, "threat": player.threat})
		for definition in decklist.cards:
			if _include(definition):
				create_card(definition, player.index, GameState.Zone.DECK)
		shuffle(GameState.Zone.DECK, player.index)
	if setup.opening != null:
		_put_on_top(state.zone(GameState.Zone.DECK, state.first_player), setup.opening.draws)

	for definition in _encounter_cards(setup.scenario):
		if _include(definition):
			create_card(definition, -1, GameState.Zone.ENCOUNTER_DECK)
	shuffle(GameState.Zone.ENCOUNTER_DECK)
	for quest_card in setup.scenario.quest_cards:
		create_card(quest_card, -1, GameState.Zone.QUEST_DECK)

	for player in state.players:
		draw(player.index, STARTING_HAND_SIZE)
	if setup.opening == null:
		in_parallel(_offer_mulligan)
	later(quest.reveal_first_stage)
	later(_finish_setup)

# Brings the cards with these names to the top of a deck, in this order
func _put_on_top(ids: Array, names: Array[String]) -> void:
	var top := []
	for card_name in names:
		var found := ids.filter(func(id: int): return id not in top and state.card(id).definition.name == card_name)
		if found.is_empty():
			push_error("The opening asks for %s, which is not in the deck" % card_name)
			continue
		top.append(found[0])
	for id: int in top:
		ids.erase(id)
	top.reverse()
	for id: int in top:
		ids.push_front(id)

func _include(definition: CardData) -> bool:
	if CardScripts.is_implemented(definition):
		return true
	if definition.name not in excluded_cards:
		excluded_cards.append(definition.name)
	return false

func _encounter_cards(scenario: ScenarioData) -> Array[CardData]:
	var definitions: Array[CardData] = []
	for definition in CardDatabase.cards:
		if definition.encounter_set in scenario.encounter_sets and definition.type != "Quest":
			for i in definition.quantity:
				definitions.append(definition)
	definitions.sort_custom(func(a: CardData, b: CardData): return a.id < b.id)
	return definitions

func _offer_mulligan(player: int) -> void:
	choose_option(player, &"mulligan", "Keep this starting hand or take a mulligan?", ["Keep", "Mulligan"], func(choice: String):
		if choice != "Mulligan":
			return
		for card in state.zone_cards(GameState.Zone.HAND, player):
			move_card(card, GameState.Zone.DECK)
		shuffle(GameState.Zone.DECK, player)
		draw(player, STARTING_HAND_SIZE)
		emit(&"mulligan", {"player": player})
	)

func _finish_setup() -> void:
	# Only now: the first stage's setup takes cards from the encounter deck and shuffles it
	if setup.opening != null:
		_put_on_top(state.zone(GameState.Zone.ENCOUNTER_DECK), setup.opening.encounters)
	emit(&"setup_finished")
	_begin_round()

# ---------------------------------------------------------------- Round structure

func _begin_round() -> void:
	state.round_number += 1
	emit(&"round_started", {"round": state.round_number})
	later(_begin_phase.bind(GameState.Phase.RESOURCE))

func _begin_phase(phase: GameState.Phase) -> void:
	state.phase = phase
	phase_marks.append({"at": history.size(), "round": state.round_number, "phase": phase})
	emit(&"phase_started", {"phase": phase, "round": state.round_number})

	# The framework steps and action windows of the Rules Reference's timing chart. The
	# quest phase opens with a window before anyone commits (an ally put into play
	# there, by Sneak Attack, can quest); the encounter phase has one between the
	# optional engagements and the engagement checks. The windows after the enemy and
	# the player attacks are this engine's own
	var steps: Array[Callable] = []
	match phase:
		GameState.Phase.RESOURCE:
			steps = [_resource_gain, _action_windows.bind(&"resource")]
		GameState.Phase.PLANNING:
			steps = [_action_windows.bind(&"planning")]
		GameState.Phase.QUEST:
			steps = [_action_windows.bind(&"quest_start"), quest.commit_characters, _action_windows.bind(&"after_commit"), quest.staging,
				_action_windows.bind(&"after_staging"), quest.resolve, _action_windows.bind(&"after_quest")]
		GameState.Phase.TRAVEL:
			steps = [quest.travel, _action_windows.bind(&"travel")]
		GameState.Phase.ENCOUNTER:
			steps = [encounter.optional_engagement, _action_windows.bind(&"after_optional_engagement"),
				encounter.engagement_checks, _action_windows.bind(&"encounter")]
		GameState.Phase.COMBAT:
			steps = [combat.deal_shadows, _action_windows.bind(&"after_shadows"), combat.enemy_attacks,
				_action_windows.bind(&"after_enemy_attacks"), combat.player_attacks, _action_windows.bind(&"after_player_attacks")]
		GameState.Phase.REFRESH:
			steps = [_refresh, _action_windows.bind(&"refresh")]
	for step in steps:
		later(step)
	later(_end_phase.bind(phase))

func _end_phase(phase: GameState.Phase) -> void:
	var delayed := _end_of_phase
	_end_of_phase = []
	for task in delayed:
		later(task)
	later(_finish_phase.bind(phase))

func _finish_phase(phase: GameState.Phase) -> void:
	if phase == GameState.Phase.COMBAT:
		combat.discard_shadows()
	_expire_modifiers(Modifier.Duration.END_OF_PHASE)
	for card: CardState in state.cards.values():
		card.used_this_phase.clear()
	for player in state.players:
		player.used_this_phase.clear()
	emit(&"phase_ended", {"phase": phase})
	if phase == GameState.Phase.REFRESH:
		_end_round()
	else:
		later(_begin_phase.bind(phase + 1))

func _end_round() -> void:
	var delayed := _end_of_round
	_end_of_round = []
	for task in delayed:
		later(task)
	for source in in_play_with_scripts().duplicate():
		later(func():
			if source.zone in GameState.IN_PLAY_ZONES:
				resolve_effect(source, script_of(source).end_of_round.bind(self, source)))
	later(_finish_round)

func _finish_round() -> void:
	_expire_modifiers(Modifier.Duration.END_OF_ROUND)
	for card: CardState in state.cards.values():
		card.used_this_round.clear()
	emit(&"round_ended", {"round": state.round_number})
	_begin_round()

# Every player gets a window at once and keeps acting until they pass. `step` names
# the moment (&"planning", &"after_staging"...), in the decision's context, so a table
# can stop only where its player usually wants to act
func _action_windows(step: StringName) -> void:
	in_parallel(_action_window.bind(step))

func _action_window(player: int, step: StringName = &"") -> void:
	if state.players[player].eliminated:
		return
	var prompt := "Planning: play cards or pass" if state.phase == GameState.Phase.PLANNING else "Take an action or pass"
	var decision := Decision.new(Decision.Type.ACTION_WINDOW, player, prompt, legal_actions(player),
		func(answer: Dictionary): _resolve_action(player, answer, step))
	decision.kind = &"action_window"
	decision.context = {"step": step}
	decision.refresh = legal_actions.bind(player)
	ask(decision)

func _resolve_action(player: int, answer: Dictionary, step: StringName) -> void:
	match answer["type"]:
		"pass":
			return
		"play":
			_begin_use(state.card(answer["card"]))
			_play_card(player, state.card(answer["card"]), answer.get("payment", {}))
		"activate":
			var card := state.card(answer["card"])
			_begin_use(card)
			resolve_effect(card, func():
				emit(&"card_activated", {"card": card.id, "action": answer["action"], "player": player})
				script_of(card).activate_by(self, card, answer["action"], player))
	later(_end_use)
	later(_action_window.bind(player, step))

func _validate_extra(decision: Decision, answer: Variant) -> String:
	if decision.type == Decision.Type.ACTION_WINDOW and answer["type"] == "play" and answer.has("payment"):
		return _validate_payment(decision.player, state.card(answer["card"]), answer["payment"])
	return ""

# ---------------------------------------------------------------- Resource and planning

func _resource_gain() -> void:
	for player in state.turn_order():
		for hero in state.heroes(player):
			add_resources(hero, 1)
		draw(player, 1)

func _play_card(player: int, card: CardState, payment: Dictionary) -> void:
	var script := script_of(card)
	match card.definition.type:
		"Attachment":
			var on_target := func(chosen: Array):
				_pay_for(player, card, payment)
				# On someone else's character, they take control of it (rules, Control and Ownership)
				var host: CardState = chosen[0]
				attach(card, host, host.controller if host.is_character() else player)
				emit(&"card_played", {"card": card.id, "player": player})
			select_cards(player, &"attach_target", "Choose where to attach %s" % card.definition.name,
				attach_targets(card), 1, 1, on_target, {"card": card.id})
		"Event":
			_pay_for(player, card, payment)
			_set_aside_while_resolving(card, player)
			emit(&"card_played", {"card": card.id, "player": player})
			script.play(self, card)
			later(_finish_event.bind(card))
		_:
			_pay_for(player, card, payment)
			emit(&"card_played", {"card": card.id, "player": player})
			put_into_play(card, player)
			trigger(&"played", {"card": card, "player": player})

# An event leaves the hand while it resolves but its text still refers to the
# player who played it ("your hand", "your discard pile")
func _set_aside_while_resolving(card: CardState, player: int) -> void:
	move_card(card, GameState.Zone.SET_ASIDE)
	card.controller = player

func _finish_event(card: CardState) -> void:
	if card.zone == GameState.Zone.SET_ASIDE:
		discard(card)

func _pay_for(player: int, card: CardState, payment: Dictionary) -> void:
	if card.definition.cost < 0:
		return
	if payment.is_empty():
		payment = _auto_payment(player, card, stat(card, &"cost"))
	for hero_id in payment:
		add_resources(state.card(hero_id), -payment[hero_id])

func _auto_payment(player: int, card: CardState, amount: int) -> Dictionary:
	var options := _payments(player, card, amount, {})
	return options[0] if not options.is_empty() else {}

# Every way the player can pay for the card now, as {hero_id: amount}, the best first:
# the one that leaves the rest of the hand most playable. `fixed` holds resources the
# player picked beforehand ({hero_id: amount}): every payment spends them, and only them
# once they cover the cost
func payment_options(player: int, card: CardState, fixed: Dictionary = {}) -> Array[Dictionary]:
	if card.definition.cost < 0:
		return [{}]
	return _payments(player, card, stat(card, &"cost"), fixed)

func _payments(player: int, card: CardState, amount: int, fixed: Dictionary) -> Array[Dictionary]:
	var payers := payers_for(player, card)
	var picked := 0
	for hero in payers:
		picked += mini(int(fixed.get(hero.id, 0)), hero.resources)
	var found: Array[Dictionary] = []
	_split(payers, 0, amount, fixed, picked > amount, {}, found)
	var script := script_of(card)
	if script != null:
		found = found.filter(func(payment: Dictionary): return script.valid_payment(self, card, payment))
	var ranked := []
	for i in found.size():
		ranked.append([_payment_cost_to_hand(player, card, found[i]), i])
	ranked.sort()
	var result: Array[Dictionary] = []
	for entry in ranked:
		result.append(found[entry[1]])
	return result

# Splits `amount` among heroes[index..], each paying between what was picked from it and
# what it has (or, with more picked than needed, at most what was picked)
func _split(heroes: Array[CardState], index: int, amount: int, fixed: Dictionary, over_picked: bool, partial: Dictionary, found: Array[Dictionary]) -> void:
	if index == heroes.size():
		if amount == 0:
			found.append(partial.duplicate())
		return
	var hero := heroes[index]
	var picked := mini(int(fixed.get(hero.id, 0)), hero.resources)
	var low := 0 if over_picked else picked
	var high := picked if over_picked else hero.resources
	for paid in range(mini(high, amount), low - 1, -1):
		if paid > 0:
			partial[hero.id] = paid
		else:
			partial.erase(hero.id)
		_split(heroes, index + 1, amount - paid, fixed, over_picked, partial, found)
	partial.erase(hero.id)

# Lower is better: first how many other cards in the hand the payment leaves unaffordable,
# then how much of it comes from spheres the hand still asks for
func _payment_cost_to_hand(player: int, card: CardState, payment: Dictionary) -> Array:
	var others: Array[CardState] = []
	for card_id in state.zone(GameState.Zone.HAND, player):
		var other := state.card(card_id)
		if other != card and other.definition.cost >= 0:
			others.append(other)
	var lost := 0
	var demand := {}
	for other in others:
		var left := 0
		for hero in payers_for(player, other):
			left += hero.resources - int(payment.get(hero.id, 0))
		if left < stat(other, &"cost"):
			lost += 1
		demand[other.definition.sphere] = int(demand.get(other.definition.sphere, 0)) + stat(other, &"cost")
	var pressure := 0
	for hero_id in payment:
		pressure += payment[hero_id] * int(demand.get(state.card(hero_id).definition.sphere, 0))
	return [lost, pressure]

func _validate_payment(player: int, card: CardState, payment: Dictionary) -> String:
	var payers := payers_for(player, card).map(func(hero: CardState): return hero.id)
	var total := 0
	for hero_id in payment:
		if hero_id not in payers:
			return "card %d cannot pay for %s" % [hero_id, card]
		if payment[hero_id] < 0 or payment[hero_id] > state.card(hero_id).resources:
			return "card %d does not have %d resources" % [hero_id, payment[hero_id]]
		total += payment[hero_id]
	if total != stat(card, &"cost"):
		return "payment of %d does not match the cost of %s" % [total, card]
	var script := script_of(card)
	if script != null and not script.valid_payment(self, card, payment):
		return "%s can't be paid that way" % card.definition.name
	return ""

# One turn of a response window: `player` may take one response or pass, and the next
# player follows. `passes` counts the players who passed in a row, those with nothing to
# respond with included; the window closes when that is everyone, or when the trigger is
# cancelled. When a single card can respond and its text asks for a choice, the choice is
# the question, with a way to decline in it
func _offer_response(player: int, passes: int, trigger_name: StringName, context: Dictionary) -> void:
	var order := state.turn_order()
	if context.get("cancelled", false) or passes >= order.size():
		return
	var next := _seat_after(player)
	# Eliminated while the window was open: the turn goes on without counting a pass
	if state.players[player].eliminated:
		later(_offer_response.bind(next, passes, trigger_name, context))
		return
	var responders := _responders(player, trigger_name, context)
	if responders.is_empty():
		later(_offer_response.bind(next, passes + 1, trigger_name, context))
		return
	# `effect` is empty when the player passes
	var respond := func(card: CardState, effect: Callable):
		if effect.is_valid():
			_begin_use(card)
			_respond_with(player, card, trigger_name, context, effect)
			later(_end_use)
		later(_offer_response.bind(next, 0 if effect.is_valid() else passes + 1, trigger_name, context))
	var cards: Array = responders.values()
	var shown := {"trigger": trigger_name, "responders": cards.map(func(card: CardState): return card.id)}
	var subject := _trigger_subject(context)
	if subject != null:
		shown["card"] = subject.id
	if cards.size() == 1:
		var choice := script_of(cards[0]).response_choice(self, cards[0], context)
		if choice != null:
			_offer_choice(cards[0], choice, _is_free(cards[0], context), shown, respond)
			return
	# The free ones go first, so what is left to ask is only about the others
	var free: Array = responders.keys().filter(func(label: String): return _is_free(responders[label], context))
	var on_choice := func(label: String):
		if label == "Pass":
			respond.call(null, Callable())
			return
		var card: CardState = responders[label]
		var choice := script_of(card).response_choice(self, card, context)
		respond.call(card, _ask_choice.bind(choice, _is_free(card, context)) if choice != null else script_of(card).respond.bind(self, card, context))
	choose_option(player, &"response", _response_prompt(trigger_name, context, responders), ["Pass"] + responders.keys(),
		on_choice, shown, null if free.is_empty() else free[0])

# Whether the table may take the response by itself: it only helps, and there is nothing
# to choose
func _is_free(card: CardState, context: Dictionary) -> bool:
	var script := script_of(card)
	if not script.only_helps(self, card, context):
		return false
	var choice := script.response_choice(self, card, context)
	return choice == null or choice.options.size() == 1

# Asks the choice of a response, where declining the response is one more answer
func _offer_choice(card: CardState, choice: Decision, free: bool, shown: Dictionary, respond: Callable) -> void:
	var effect := choice.on_answer
	var by_cards := choice.type == Decision.Type.SELECT_CARDS
	if free:
		choice.automatic = [choice.options[0]] if by_cards else choice.options[0]
	if by_cards:
		choice.min_count = 0
	else:
		choice.options = [Decision.DECLINE] + choice.options
	choice.context.merge(shown)
	choice.on_answer = func(answer: Variant):
		var declined: bool = answer.is_empty() if by_cards else answer == Decision.DECLINE
		respond.call(card, Callable() if declined else effect.bind(answer))
	ask(choice)

# The choice of a response the player already agreed to use. A `free` one (_is_free) has
# nothing to ask
func _ask_choice(choice: Decision, free: bool) -> void:
	if not free:
		ask(choice)
		return
	var only: Variant = choice.options[0]
	later(choice.on_answer.bind([only] if choice.type == Decision.Type.SELECT_CARDS else only))

func _seat_after(player: int) -> int:
	return (player + 1) % state.players.size()

# The player's cards that can answer the trigger now, by the label of their option
func _responders(player: int, trigger_name: StringName, context: Dictionary) -> Dictionary:
	var used: Array = context.get("_responded", [])
	var by_label := {}
	for card in state.zone_cards(GameState.Zone.HAND, player):
		var script := script_of(card)
		if card.id in used or script == null or not script.responds_to(self, card, trigger_name, context):
			continue
		var free := script.enters_play_as_response()
		if not free and available_resources(player, card) < stat(card, &"cost"):
			continue
		var label := ("Put %s into play" if free else "Play %s") % card.definition.name
		if not by_label.has(label):
			by_label[label] = card
	for card in controlled_in_play(player):
		var script := script_of(card)
		if card.id in used or card.face_down or script == null or not script.responds_to(self, card, trigger_name, context):
			continue
		var label := "Use %s" % card.definition.name
		if by_label.has(label):
			label = "Use %s (#%d)" % [card.definition.name, card.id]
		by_label[label] = card
	return by_label

# Pays for the response and runs its `effect`
func _respond_with(player: int, card: CardState, trigger_name: StringName, context: Dictionary, effect: Callable) -> void:
	var used: Array = context.get("_responded", [])
	used.append(card.id)
	context["_responded"] = used
	if card.zone != GameState.Zone.HAND:
		resolve_effect(card, func():
			emit(&"card_activated", {"card": card.id, "action": String(trigger_name)})
			effect.call())
	elif script_of(card).enters_play_as_response():
		effect.call()
	else:
		_pay_for(player, card, {})
		_set_aside_while_resolving(card, player)
		emit(&"card_played", {"card": card.id, "player": player})
		effect.call()
		later(_finish_event.bind(card))

# What happened and, when only one card can respond, what its script says it would do
# ("Aragorn committed to the quest. Spend 1 resource to ready him?") or its option
func _response_prompt(trigger_name: StringName, context: Dictionary, responders: Dictionary) -> String:
	var offer := "Respond"
	if responders.size() == 1:
		var card: CardState = responders.values()[0]
		offer = script_of(card).response_text(self, card, context)
		if offer == "":
			offer = responders.keys()[0]
	return "%s. %s?" % [_what_happened(trigger_name, context), offer]

static func _what_happened(trigger_name: StringName, context: Dictionary) -> String:
	var name_of := func(key: String) -> String: return context[key].definition.name
	match trigger_name:
		&"entered_play":
			return "%s entered play" % name_of.call("card")
		&"played":
			return "%s was played" % name_of.call("card")
		&"committed":
			return "%s committed to the quest" % name_of.call("card")
		&"explored":
			return "%s was explored" % name_of.call("card")
		&"revealed", &"when_revealed":
			return "%s was revealed" % name_of.call("card")
		&"shadow":
			return "Shadow effect of %s" % name_of.call("card")
		&"shadow_dealt":
			# The card is face down: only its enemy is named
			return "A shadow card was dealt to %s" % name_of.call("enemy")
		&"defender_declared":
			return "%s defends against %s" % [name_of.call("defender"), name_of.call("enemy")]
		&"attack_destroyed":
			return "Your attack destroyed %s" % name_of.call("enemy")
		&"damaged":
			return "%s took %d damage" % [name_of.call("card"), context["amount"]]
		&"destroyed":
			return "%s was destroyed" % name_of.call("card")
		&"left_play":
			return "%s left play" % name_of.call("card")
		&"traveled":
			return "The players traveled to %s" % name_of.call("card")
		&"quest_failed":
			return "The quest failed"
	return String(trigger_name).capitalize()

static func _trigger_subject(context: Dictionary) -> CardState:
	for key in ["card", "enemy", "defender"]:
		if context.get(key) is CardState:
			return context[key]
	return null

# ---------------------------------------------------------------- Refresh

func _refresh() -> void:
	for source in in_play_with_scripts().duplicate():
		later(resolve_effect.bind(source, script_of(source).before_refresh.bind(self, source)))
	later(_ready_and_raise_threat)

func _ready_and_raise_threat() -> void:
	for player in state.turn_order():
		for card in controlled_in_play(player):
			if not card.used_this_phase.has("keep_exhausted"):
				ready_card(card)
	for player in state.turn_order():
		raise_threat(player, 1)
	_pass_first_player()

func _pass_first_player() -> void:
	for i in range(1, state.players.size() + 1):
		var next := (state.first_player + i) % state.players.size()
		if not state.players[next].eliminated:
			state.first_player = next
			emit(&"first_player_changed", {"player": next})
			return

# ---------------------------------------------------------------- Internals

func _leave_play(card: CardState) -> void:
	card.exhausted = false
	card.damage = 0
	card.resources = 0
	card.progress = 0
	card.committed = false
	card.guarded_by = -1
	card.used_this_round.clear()
	card.used_this_phase.clear()
	var before := state.modifiers.size()
	state.modifiers = state.modifiers.filter(func(m: Modifier): return m.card_id != card.id)
	if state.modifiers.size() != before:
		emit(&"stats_changed", {"card": card.id})
	for attachment in state.attachments(card.id):
		discard(attachment)
	for shadow in state.shadow_cards(card.id):
		discard(shadow)

func _expire_modifiers(duration: Modifier.Duration) -> void:
	var changed := {}
	var kept: Array[Modifier] = []
	for modifier in state.modifiers:
		if modifier.duration == duration:
			changed[modifier.card_id] = true
		else:
			kept.append(modifier)
	state.modifiers = kept
	for card_id in changed:
		emit(&"stats_changed", {"card": card_id})
