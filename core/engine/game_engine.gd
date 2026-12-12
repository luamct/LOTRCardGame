class_name GameEngine
extends RefCounted

# Runs the rules on a GameState. Work is a queue of tasks (Callables) executed in
# order until one of them asks a player for a decision; submit() resumes it.
# The engine never waits on time or animation: the presentation listens to
# `event_emitted` and plays it back at its own pace.

signal event_emitted(event: Dictionary)

const STARTING_HAND_SIZE := 6
const MAX_TASKS_PER_RUN := 100000

var state: GameState
var setup: GameSetup
var pending: Decision
# Every accepted answer, in order: [{"player": int, "answer": Variant}]
var history: Array = []
# When true, emitted events are also kept in `events` (used by tests)
var record_events: bool = false
var events: Array[Dictionary] = []

var _tasks: Array[Callable] = []

# ---------------------------------------------------------------- Lifecycle

func start(game_setup: GameSetup) -> void:
	setup = game_setup
	state = GameState.new()
	state.rng.seed = setup.seed
	for i in setup.decklists.size():
		state.players.append(PlayerState.new(i))
	_queue(_setup_game)
	run()

# Answers the pending decision. Returns "" on success or the reason it was refused.
func submit(player: int, answer: Variant) -> String:
	if pending == null:
		return "no decision is pending"
	if player != pending.player:
		return "decision belongs to player %d" % pending.player
	var normalized: Variant = pending.normalize(answer)
	if normalized == null:
		return "invalid answer %s for %s" % [var_to_str(answer), pending]
	var error := _validate_extra(pending, normalized)
	if error != "":
		return error

	var decision := pending
	pending = null
	history.append({"player": player, "answer": normalized})
	decision.on_answer.call(normalized)
	run()
	return ""

func run() -> void:
	var count := 0
	while pending == null and not _tasks.is_empty():
		var task: Callable = _tasks.pop_front()
		task.call()
		count += 1
		if count > MAX_TASKS_PER_RUN:
			push_error("GameEngine: too many tasks without a decision, stopping")
			return

func to_save() -> Dictionary:
	return {"setup": setup.to_dict(), "history": history.duplicate(true)}

# Rebuilds a game by starting it again and replaying every answer
static func from_save(data: Dictionary) -> GameEngine:
	var engine := GameEngine.new()
	engine.start(GameSetup.from_dict(data["setup"]))
	for entry: Dictionary in data["history"]:
		var error := engine.submit(int(entry["player"]), entry["answer"])
		if error != "":
			push_error("Replay diverged: " + error)
			break
	return engine

# ---------------------------------------------------------------- Queries

func stat(card: CardState, stat_name: StringName) -> int:
	var value: int = card.definition.get(stat_name)
	for modifier in state.modifiers:
		if modifier.card_id == card.id and modifier.stat == stat_name:
			value += modifier.amount
	return maxi(value, 0)

func staging_threat() -> int:
	var total := 0
	for card in state.zone_cards(GameState.Zone.STAGING_AREA):
		total += stat(card, &"threat")
	return total

func committed_willpower() -> int:
	var total := 0
	for player in state.players:
		for card in state.characters(player.index):
			if card.committed:
				total += stat(card, &"willpower")
	return total

func find_in_zone(card_name: String, which: GameState.Zone, owner: int = -1) -> CardState:
	for card in state.zone_cards(which, owner):
		if card.definition.name == card_name:
			return card
	return null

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
	if card.zone != GameState.Zone.HAND or card.owner != player:
		return false
	if not card.is_type("Ally"):
		return false
	if card.definition.is_unique and _unique_in_play(card.definition.name):
		return false
	return available_resources(player, card) >= stat(card, &"cost")

# ---------------------------------------------------------------- Actions for card scripts

func create_card(definition: CardData, owner: int, which: GameState.Zone) -> CardState:
	var card := CardState.new(state.next_card_id, definition, owner)
	state.next_card_id += 1
	state.cards[card.id] = card
	card.zone = which
	state.zone(which, owner).append(card.id)
	emit(&"card_created", {"card": card.id, "zone": which, "owner": owner})
	return card

func move_card(card: CardState, to: GameState.Zone, to_top: bool = false) -> void:
	var from := card.zone
	state.zone(from, _zone_owner(from, card)).erase(card.id)
	if from == GameState.Zone.PLAY_AREA and to != GameState.Zone.PLAY_AREA:
		_leave_play(card)
	card.zone = to
	var target := state.zone(to, _zone_owner(to, card))
	if to_top:
		target.push_front(card.id)
	else:
		target.append(card.id)
	emit(&"card_moved", {"card": card.id, "from": from, "to": to, "owner": card.owner})

func draw(player: int, amount: int) -> void:
	for i in amount:
		var deck := state.zone(GameState.Zone.DECK, player)
		if deck.is_empty():
			return
		move_card(state.card(deck[0]), GameState.Zone.HAND)

func shuffle(which: GameState.Zone, owner: int = -1) -> void:
	var ids := state.zone(which, owner)
	for i in range(ids.size() - 1, 0, -1):
		var j := state.rng.randi_range(0, i)
		var tmp := ids[i]
		ids[i] = ids[j]
		ids[j] = tmp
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

func raise_threat(player: int, amount: int) -> void:
	var player_state := state.players[player]
	player_state.threat = maxi(player_state.threat + amount, 0)
	emit(&"threat_changed", {"player": player, "threat": player_state.threat})

func add_progress(card: CardState, amount: int) -> void:
	card.progress += amount
	emit(&"progress_changed", {"card": card.id, "progress": card.progress})

func add_modifier(card: CardState, stat_name: StringName, amount: int, duration: Modifier.Duration, source: CardState = null) -> void:
	state.modifiers.append(Modifier.new(card.id, stat_name, amount, duration, -1 if source == null else source.id))
	emit(&"stats_changed", {"card": card.id})

# Asks `chooser` to pick a player, skipping the question when there is only one
func choose_player(chooser: int, prompt: String, callback: Callable) -> void:
	var options: Array = []
	for player in state.players:
		options.append(player.index)
	if options.size() == 1:
		callback.call(options[0])
		return
	request(Decision.new(Decision.Type.CHOOSE_PLAYER, chooser, prompt, options, callback))

func request(decision: Decision) -> void:
	assert(pending == null, "A decision is already pending")
	pending = decision
	emit(&"decision_requested", {"player": decision.player, "type": decision.type})

func emit(type: StringName, data: Dictionary = {}) -> void:
	data["type"] = type
	if record_events:
		events.append(data)
	event_emitted.emit(data)

# ---------------------------------------------------------------- Setup

func _setup_game() -> void:
	for player in state.players:
		var decklist := setup.decklists[player.index]
		decklist.load()
		for hero in decklist.heroes:
			create_card(hero, player.index, GameState.Zone.PLAY_AREA)
			player.threat += hero.threat_cost
		emit(&"threat_changed", {"player": player.index, "threat": player.threat})
		for definition in decklist.cards:
			create_card(definition, player.index, GameState.Zone.DECK)
		shuffle(GameState.Zone.DECK, player.index)

	for definition in _encounter_cards(setup.scenario):
		create_card(definition, -1, GameState.Zone.ENCOUNTER_DECK)
	shuffle(GameState.Zone.ENCOUNTER_DECK)
	for quest in setup.scenario.quest_cards:
		create_card(quest, -1, GameState.Zone.QUEST_DECK)

	for player in state.players:
		draw(player.index, STARTING_HAND_SIZE)

	_reveal_next_quest()
	emit(&"setup_finished")
	_begin_round()

func _encounter_cards(scenario: ScenarioData) -> Array[CardData]:
	var definitions: Array[CardData] = []
	for definition in CardDatabase.cards:
		if definition.encounter_set in scenario.encounter_sets and definition.type != "Quest":
			for i in definition.quantity:
				definitions.append(definition)
	definitions.sort_custom(func(a: CardData, b: CardData): return a.id < b.id)
	return definitions

func _reveal_next_quest() -> void:
	var quest_deck := state.zone(GameState.Zone.QUEST_DECK)
	if quest_deck.is_empty():
		return
	var quest := state.card(quest_deck[0])
	move_card(quest, GameState.Zone.QUEST)
	var script := CardScripts.for_card(quest.definition)
	if script != null:
		script.setup(self, quest)

# ---------------------------------------------------------------- Turn structure

func _begin_round() -> void:
	state.round_number += 1
	emit(&"round_started", {"round": state.round_number})
	_push([_begin_phase.bind(GameState.Phase.RESOURCE)])

func _begin_phase(phase: GameState.Phase) -> void:
	state.phase = phase
	emit(&"phase_started", {"phase": phase, "round": state.round_number})

	var steps: Array[Callable] = []
	match phase:
		GameState.Phase.RESOURCE:
			steps = [_resource_gain, _action_windows.bind(false)]
		GameState.Phase.PLANNING:
			steps = [_action_windows.bind(true)]
		GameState.Phase.QUEST:
			steps = [_quest_commit, _action_windows.bind(false), _quest_staging,
				_action_windows.bind(false), _quest_resolve, _action_windows.bind(false)]
		GameState.Phase.TRAVEL, GameState.Phase.ENCOUNTER, GameState.Phase.COMBAT:
			steps = [_action_windows.bind(false)]
		GameState.Phase.REFRESH:
			steps = [_refresh, _action_windows.bind(false)]
	steps.append(_end_phase.bind(phase))
	_push(steps)

func _end_phase(phase: GameState.Phase) -> void:
	_expire_modifiers(Modifier.Duration.END_OF_PHASE)
	emit(&"phase_ended", {"phase": phase})
	if phase == GameState.Phase.REFRESH:
		_end_round()
	else:
		_push([_begin_phase.bind(phase + 1)])

func _end_round() -> void:
	_expire_modifiers(Modifier.Duration.END_OF_ROUND)
	for card: CardState in state.cards.values():
		card.used_this_round.clear()
	emit(&"round_ended", {"round": state.round_number})
	_begin_round()

# Each player in turn order gets a window and keeps acting until they pass.
func _action_windows(planning: bool) -> void:
	var windows: Array[Callable] = []
	for player in state.turn_order():
		windows.append(_action_window.bind(player, planning))
	_push(windows)

func _action_window(player: int, planning: bool) -> void:
	var options: Array = [{"type": "pass"}]
	if planning:
		for card in state.zone_cards(GameState.Zone.HAND, player):
			if can_play(player, card):
				options.append({"type": "play", "card": card.id})
	for card in state.zone_cards(GameState.Zone.PLAY_AREA, player):
		var script := CardScripts.for_card(card.definition)
		if script != null:
			for action in script.get_actions(self, card):
				options.append({"type": "activate", "card": card.id, "action": action})

	var prompt := "Planning: play cards or pass" if planning else "Take an action or pass"
	request(Decision.new(Decision.Type.ACTION_WINDOW, player, prompt, options,
		func(answer: Dictionary): _resolve_action(player, planning, answer)))

func _resolve_action(player: int, planning: bool, answer: Dictionary) -> void:
	match answer["type"]:
		"pass":
			return
		"play":
			_play_card(player, state.card(answer["card"]), answer.get("payment", {}))
		"activate":
			var card := state.card(answer["card"])
			CardScripts.for_card(card.definition).activate(self, card, answer["action"])
	_push([_action_window.bind(player, planning)])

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
	if payment.is_empty():
		payment = _auto_payment(player, card)
	for hero_id in payment:
		add_resources(state.card(hero_id), -payment[hero_id])
	move_card(card, GameState.Zone.PLAY_AREA)
	emit(&"card_played", {"card": card.id, "player": player})

func _auto_payment(player: int, card: CardState) -> Dictionary:
	var payment := {}
	var remaining := stat(card, &"cost")
	for hero in payers_for(player, card):
		if remaining == 0:
			break
		var amount := mini(hero.resources, remaining)
		if amount > 0:
			payment[hero.id] = amount
			remaining -= amount
	return payment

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
	return ""

func _unique_in_play(card_name: String) -> bool:
	for player in state.players:
		if find_in_zone(card_name, GameState.Zone.PLAY_AREA, player.index) != null:
			return true
	return false

# ---------------------------------------------------------------- Quest

func _quest_commit() -> void:
	var commits: Array[Callable] = []
	for player in state.turn_order():
		commits.append(_ask_commit.bind(player))
	_push(commits)

func _ask_commit(player: int) -> void:
	var options: Array = []
	for card in state.characters(player):
		if not card.exhausted:
			options.append(card.id)
	request(Decision.new(Decision.Type.SELECT_CARDS, player, "Commit characters to the quest", options,
		func(ids: Array[int]):
			for card_id in ids:
				var card := state.card(card_id)
				exhaust(card)
				card.committed = true
				emit(&"committed_changed", {"card": card_id, "committed": true})))

func _quest_staging() -> void:
	for player in state.players:
		_reveal_encounter_card()

func _reveal_encounter_card() -> void:
	var deck := state.zone(GameState.Zone.ENCOUNTER_DECK)
	if deck.is_empty():
		for card_id in state.zone(GameState.Zone.ENCOUNTER_DISCARD).duplicate():
			move_card(state.card(card_id), GameState.Zone.ENCOUNTER_DECK)
		shuffle(GameState.Zone.ENCOUNTER_DECK)
	if deck.is_empty():
		return
	var card := state.card(deck[0])
	emit(&"encounter_revealed", {"card": card.id})
	if card.is_type("Enemy") or card.is_type("Location"):
		move_card(card, GameState.Zone.STAGING_AREA)
	else:
		move_card(card, GameState.Zone.ENCOUNTER_DISCARD)

func _quest_resolve() -> void:
	var willpower := committed_willpower()
	var threat := staging_threat()
	var difference := willpower - threat
	if difference > 0:
		var quest := state.current_quest()
		add_progress(quest, mini(difference, quest.definition.quest_points - quest.progress))
	elif difference < 0:
		for player in state.players:
			raise_threat(player.index, -difference)
	emit(&"quest_resolved", {"willpower": willpower, "threat": threat})

	for card: CardState in state.cards.values():
		if card.committed:
			card.committed = false
			emit(&"committed_changed", {"card": card.id, "committed": false})

# ---------------------------------------------------------------- Refresh

func _refresh() -> void:
	for player in state.players:
		for card in state.zone_cards(GameState.Zone.PLAY_AREA, player.index):
			ready_card(card)
	for player in state.players:
		raise_threat(player.index, 1)
	state.first_player = (state.first_player + 1) % state.players.size()

# ---------------------------------------------------------------- Internals

func _queue(task: Callable) -> void:
	_tasks.append(task)

# Runs `tasks` next, in order, before anything already queued
func _push(tasks: Array[Callable]) -> void:
	for i in range(tasks.size() - 1, -1, -1):
		_tasks.push_front(tasks[i])

func _zone_owner(which: GameState.Zone, card: CardState) -> int:
	return card.owner if which in GameState.PLAYER_ZONES else -1

func _leave_play(card: CardState) -> void:
	card.exhausted = false
	card.damage = 0
	card.resources = 0
	card.committed = false
	var before := state.modifiers.size()
	state.modifiers = state.modifiers.filter(func(m: Modifier): return m.card_id != card.id)
	if state.modifiers.size() != before:
		emit(&"stats_changed", {"card": card.id})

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
