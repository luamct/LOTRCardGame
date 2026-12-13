class_name Scenario
extends Node3D

# Presentation root. Owns the GameEngine, replays its events on the table at a
# readable pace, and is the local controller: it turns the engine's decisions
# into UI and the player's clicks and drags into answers.

const SAVE_PATH := "user://last_game.save"
const LOCAL_PLAYER := 0
# Pauses after events, so each step of the round can be followed
const PHASE_PAUSE := 0.4
const REVEAL_PAUSE := 0.6
# How long a revealed treachery or a played event stays held up before it goes to the discard pile
const RESOLVE_HOLD := 1.5
const RESOLVE_SCALE := 1.6
# On screen, between the centered prompt panel (a response to the card shows there) and the phases panel
const RESOLVE_SPOT := Vector3(17, 3, 9.5)
const ATTACK_PAUSE := 0.6
const SHORT_PAUSE := 0.3

@export var scenario_data: ScenarioData
# 0 picks a random seed; set one to replay a specific game
@export var seed: int = 0

@onready var player: Player = $Player
@onready var encounter_deck: Deck = $EncounterDeck
@onready var quests_area: Marker3D = $QuestsArea
@onready var ui: ScenarioUI = $UI
@onready var staging_area: PlayArea = $StagingArea
@onready var engaged_area: PlayArea = $EngagedArea
@onready var active_location_area: PlayArea = $ActiveLocationArea
@onready var interaction_button: Button = $UI.action_button

var engine := GameEngine.new()
var cards: Dictionary = {}

# Undo and redo rebuild the game from fewer (or more) answers and reload this scene,
# so nothing from the old table survives: no tween, timer or stale node. The new
# scene finds here the game to rebuild, the log so far, and the answers redo can
# bring back (the history as it was before undoing, while play still follows it)
static var _resume: Dictionary = {}
static var _resume_log: Array[String] = []
static var _resume_label := ""
static var _future: Array = []

var _events: Array[Dictionary] = []
var _clock: float = 0.0
var _busy_until: float = 0.0
var _decision: Decision
var _selected: Array[int] = []
var _selectable: Array[int] = []
var _encounter_discard: Node3D
# Where a revealed treachery or a played event is shown while it resolves
var _resolve_spot: Node3D
var _offstage: Node3D
# Cards still held up at the resolve spot after the engine moved them on
var _holding := 0

func _ready():
	ui.action_pressed.connect(on_interaction_button_down)
	ui.primary_shortcut.connect(func():
		var short := _decision != null and _decision.type == Decision.Type.SELECT_CARDS \
				and _selected.size() < _decision.min_count
		if not short:
			on_interaction_button_down())
	ui.undo_requested.connect(undo)
	ui.redo_requested.connect(redo)
	ui.phase_undo_requested.connect(undo_phase)

	_encounter_discard = _pile("EncounterDiscard", encounter_deck.position + Vector3(-6, 0, 0))
	_resolve_spot = _pile("ResolveSpot", RESOLVE_SPOT)
	_offstage = _pile("Offstage", Vector3(0, -5, 0))

	if not _resume.is_empty():
		_restore()
		return
	_future.clear()
	if seed == 0:
		seed = randi()
	print("Seed: %d" % seed)

	engine.event_emitted.connect(func(event: Dictionary): _events.append(event))
	var decklists: Array[DeckList] = [player.decklist]
	engine.start(GameSetup.new(seed, scenario_data, decklists))
	for card_name in engine.excluded_cards:
		ui.add_log("[color=#888]Left out (not implemented): %s[/color]" % card_name)
	_update_undo_bar()

# The scene was reloaded by undo or redo: rebuild the game, then the table from its state
func _restore():
	var save := _resume
	_resume = {}
	engine = GameEngine.from_save(save)
	seed = engine.setup.seed
	for line in _resume_log:
		ui.add_log(line)
	var back_to := engine.pending.prompt if engine.pending != null else "the end of the game"
	ui.add_log("[color=#8cf]%s: back to \"%s\" (round %d, %s)[/color]" % [_resume_label, back_to,
		engine.state.round_number, GameState.Phase.keys()[engine.state.phase].capitalize()])
	_rebuild_table()
	engine.event_emitted.connect(func(event: Dictionary): _events.append(event))
	_update_undo_bar()
	_show_decision(engine.pending)

# ---------------------------------------------------------------- Undo

func undo():
	_rewind(engine.undo_point(LOCAL_PLAYER), "Undo")

func undo_phase():
	_rewind(engine.phase_start_point(LOCAL_PLAYER), "Back to the start of the phase")

# Forward to the next decision of yours that was undone
func redo():
	if not _can_redo():
		return
	var target := _future.size()
	for i in range(engine.history.size() + 1, _future.size()):
		if GameEngine._is_choice_of(_future[i], LOCAL_PLAYER):
			target = i
			break
	_reload({"setup": engine.setup.to_dict(), "history": _future.slice(0, target).duplicate(true)}, "Redo")

func _rewind(count: int, label: String):
	if count < 0:
		return
	if not _can_redo():
		_future = engine.history.duplicate(true)
	_reload(engine.save_until(count), label)

func _reload(save: Dictionary, label: String):
	_resume = save
	_resume_log = ui.log_lines.duplicate()
	_resume_label = label
	get_tree().reload_current_scene()

func _can_redo() -> bool:
	return _future.size() > engine.history.size()

# Redo follows the undone answers only while play repeats them
func _forget_future_if_diverged():
	var last := engine.history.size() - 1
	if last < 0 or last >= _future.size() or var_to_str(_future[last]) != var_to_str(engine.history[last]):
		_future.clear()

func _update_undo_bar():
	ui.set_undo_state(engine.undo_point(LOCAL_PLAYER) >= 0, engine.phase_start_point(LOCAL_PLAYER) >= 0, _can_redo())

# Builds the whole table straight from the state, the way it is now, without
# animation. Whatever the events show on the table has to be shown here too: the
# table audit (tools/table_audit) compares both
func _rebuild_table():
	var s := engine.state
	Card.instant_moves = true
	player.deck.set_count(s.zone(GameState.Zone.DECK, LOCAL_PLAYER).size())
	encounter_deck.set_count(s.zone(GameState.Zone.ENCOUNTER_DECK).size())
	player.set_threat(s.players[LOCAL_PLAYER].threat)
	if s.round_number > 0:
		ui.set_round(s.round_number)
	if s.phase != GameState.Phase.SETUP:
		_show_phase(s.phase)
	var on_table: Array[CardState] = []
	for card_state: CardState in s.cards.values():
		if card_state.zone not in [GameState.Zone.DECK, GameState.Zone.ENCOUNTER_DECK]:
			on_table.append(card_state)
	# Hosts before what hangs under them, and each zone in its own order
	on_table.sort_custom(func(a: CardState, b: CardState):
		var rank_a := _rebuild_rank(a)
		var rank_b := _rebuild_rank(b)
		return rank_a < rank_b if rank_a != rank_b else _zone_index(a) < _zone_index(b))
	for card_state in on_table:
		var card := _new_card_node(card_state.id)
		_offstage.add_child(card)
		card.exhausted = card_state.exhausted
		card.committed = card_state.committed
		var local := card_state.controller == LOCAL_PLAYER or card_state.zone not in GameState.PLAYER_ZONES
		if not local:
			_hide(card)
		elif card_state.zone == GameState.Zone.HAND:
			player.add_to_hand_now(card)
		else:
			_place(card, card_state.zone, {"card": card_state.id, "controller": card_state.controller,
				"attached_to": card_state.attached_to, "face_down": card_state.face_down})
		if card_state.zone == GameState.Zone.QUEST:
			card.show_side_b(true)
		card.set_damage(card_state.damage)
		card.set_progress(card_state.progress)
		card.set_resources(card_state.resources)
	if s.phase == GameState.Phase.QUEST:
		var willpower := 0
		for character in engine.quest.committed_characters():
			willpower += engine.stat(character, &"willpower")
		ui.set_willpower(willpower)
	Card.instant_moves = false
	if s.game_over:
		ui.show_game_over(s.result == GameState.Result.VICTORY, s.end_reason, engine.score(), s.round_number)

# ---------------------------------------------------------------- Table audit
# The table must show the state. Checked by tools/table_audit.gd after each batch of
# events and after each undo, so a new visual that the rebuild misses breaks a check
# instead of showing up only when someone undoes.

# Nothing left to animate: events applied, pauses over, no card held up, no card in flight
func is_settled() -> bool:
	if not _events.is_empty() or _clock < _busy_until or _holding > 0:
		return false
	for card: Card in cards.values():
		if card._motion != null and card._motion.is_running():
			return false
	return true

func audit_table() -> Array[String]:
	var problems: Array[String] = []
	var s := engine.state
	if player.deck.count != s.zone(GameState.Zone.DECK, LOCAL_PLAYER).size():
		problems.append("player deck shows %d, state has %d" % [player.deck.count, s.zone(GameState.Zone.DECK, LOCAL_PLAYER).size()])
	if encounter_deck.count != s.zone(GameState.Zone.ENCOUNTER_DECK).size():
		problems.append("encounter deck shows %d, state has %d" % [encounter_deck.count, s.zone(GameState.Zone.ENCOUNTER_DECK).size()])
	if player.ui_threat.text != str(s.players[LOCAL_PLAYER].threat):
		problems.append("threat shows %s, state has %d" % [player.ui_threat.text, s.players[LOCAL_PLAYER].threat])
	if player.hand_cards.size() != s.zone(GameState.Zone.HAND, LOCAL_PLAYER).size():
		problems.append("hand shows %d cards, state has %d" % [player.hand_cards.size(), s.zone(GameState.Zone.HAND, LOCAL_PLAYER).size()])
	for card_state: CardState in s.cards.values():
		var where := "%s (#%d, %s)" % [card_state.definition.name, card_state.id, GameState.Zone.keys()[card_state.zone]]
		var in_deck := card_state.zone in [GameState.Zone.DECK, GameState.Zone.ENCOUNTER_DECK]
		if in_deck:
			if cards.has(card_state.id):
				problems.append("%s has a node while in a deck" % where)
			continue
		if not cards.has(card_state.id):
			problems.append("%s has no node" % where)
			continue
		var card: Card = cards[card_state.id]
		var shown := _shown_in(card, card_state)
		if shown != "":
			problems.append("%s %s" % [where, shown])
		if card_state.zone in GameState.IN_PLAY_ZONES and card.visible:
			if card.exhausted != card_state.exhausted:
				problems.append("%s exhausted shows %s" % [where, card.exhausted])
			if card.committed != card_state.committed:
				problems.append("%s committed shows %s" % [where, card.committed])
			if card.face_down != card_state.face_down:
				problems.append("%s face down shows %s" % [where, card.face_down])
			for kind in [&"damage", &"progress"]:
				var value: int = card_state.get(kind)
				if card.token_value(kind) != value:
					problems.append("%s %s shows %d, state has %d" % [where, kind, card.token_value(kind), value])
			if card.resource_count() != card_state.resources:
				problems.append("%s resources show %d, state has %d" % [where, card.resource_count(), card_state.resources])
	return problems

# "" when the node is where the zone is drawn, else what is wrong
func _shown_in(card: Card, card_state: CardState) -> String:
	var local := card_state.controller == LOCAL_PLAYER or card_state.zone not in GameState.PLAYER_ZONES
	if not local:
		return "" if not card.visible else "is visible but belongs to another player"
	var ok := true
	match card_state.zone:
		GameState.Zone.HAND:
			ok = card in player.hand_cards
		GameState.Zone.PLAY_AREA:
			ok = card in player.area_for(card).cards
		GameState.Zone.STAGING_AREA:
			ok = card in staging_area.cards
		GameState.Zone.ENGAGED:
			ok = card in engaged_area.cards
		GameState.Zone.ACTIVE_LOCATION:
			ok = card in active_location_area.cards
		GameState.Zone.ATTACHED:
			ok = card.host == cards.get(card_state.attached_to) and card in card.host.attachments
		GameState.Zone.SHADOW:
			ok = card.host == cards.get(card_state.attached_to) and card in card.host.shadows
		GameState.Zone.QUEST:
			ok = card.get_parent() == quests_area
		GameState.Zone.DISCARD:
			ok = card.get_parent() == player.discard_pile
		GameState.Zone.ENCOUNTER_DISCARD:
			ok = card.get_parent() == _encounter_discard
		GameState.Zone.SET_ASIDE when card.data.type in ["Treachery", "Event"]:
			ok = card.get_parent() == _resolve_spot
		_:
			ok = not card.visible
	if not ok:
		return "is shown under %s" % card.get_parent().name
	if card_state.zone not in [GameState.Zone.QUEST_DECK, GameState.Zone.SET_ASIDE, GameState.Zone.REMOVED, GameState.Zone.VICTORY_DISPLAY] and not card.visible:
		return "is hidden"
	return ""

static func _rebuild_rank(card_state: CardState) -> int:
	match card_state.zone:
		GameState.Zone.ATTACHED:
			return 1
		GameState.Zone.SHADOW:
			return 2
	return 0

func _zone_index(card_state: CardState) -> int:
	return engine.state.zone(card_state.zone, card_state.controller).find(card_state.id)

func _pile(pile_name: String, at: Vector3) -> Node3D:
	var pile := Node3D.new()
	pile.name = pile_name
	add_child(pile)
	pile.position = at
	return pile

func _process(delta):
	_clock += delta
	while not _events.is_empty() and _clock >= _busy_until:
		var wait := _apply_event(_events.pop_front())
		if wait > 0:
			_busy_until = _clock + wait

func _input(_event):
	if Input.is_key_pressed(KEY_ESCAPE):
		_save_game()
		get_tree().quit()

func _save_game():
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(var_to_str(engine.to_save()))

# ---------------------------------------------------------------- Events

# Shows one engine event. Returns how long to wait before the next one.
# Handlers read the event, not the state: the state is already ahead of the table.
func _apply_event(event: Dictionary) -> float:
	var line := GameLog.describe(engine.state, event)
	if line != "":
		ui.add_log(line)
	match event["type"]:
		&"card_created":
			_create_card_node(event)
		&"card_moved":
			var from_deck := _deck_for(event["from"])
			if from_deck != null and from_deck == _deck_for(event["to"]):
				return 0.0
			return _move_card_node(_card_node(event, from_deck), event)
		&"zone_shuffled":
			var deck := _deck_for(event["zone"])
			if deck != null:
				deck.shuffle()
				return SHORT_PAUSE
		&"card_exhausted":
			cards[event["card"]].set_exhausted(event["exhausted"])
		&"resources_changed":
			cards[event["card"]].set_resources(event["resources"])
		&"damage_changed":
			cards[event["card"]].set_damage(event["damage"])
			return SHORT_PAUSE if event["amount"] > 0 else 0.0
		&"progress_changed":
			cards[event["card"]].set_progress(event["progress"])
		&"threat_changed":
			if event["player"] == LOCAL_PLAYER:
				player.set_threat(event["threat"])
		&"committed_changed":
			cards[event["card"]].set_committed(event["committed"])
		&"round_started":
			ui.set_round(event["round"])
		&"phase_started":
			_show_phase(event["phase"])
			return PHASE_PAUSE
		&"encounter_revealed", &"traveled", &"location_explored", &"stage_defeated":
			return REVEAL_PAUSE
		&"quest_flipped":
			cards[event["card"]].show_side_b()
			return REVEAL_PAUSE
		&"shadow_revealed":
			cards[event["card"]].set_face_down(false)
			return REVEAL_PAUSE
		&"enemy_attacks", &"player_attack":
			return ATTACK_PAUSE
		&"card_destroyed", &"enemy_engaged":
			return SHORT_PAUSE
		&"quest_resolved":
			ui.set_willpower(event["willpower"])
			ui.set_questing_threat(event["threat"])
			return PHASE_PAUSE
		&"game_over":
			_clear_prompt()
			ui.hide_options()
			ui.hide_picker()
			ui.show_game_over(event["result"] == GameState.Result.VICTORY, event["reason"], event["score"], engine.state.round_number)
		&"decision_requested":
			_show_decision(engine.pending)
	return 0.0

func _create_card_node(event: Dictionary):
	var deck := _deck_for(event["zone"])
	if deck != null:
		deck.set_count(deck.count + 1)
		return
	var card := _new_card_node(event["card"])
	var card_state := engine.state.card(event["card"])
	_place(card, event["zone"], {"card": card_state.id, "controller": card_state.controller, "attached_to": -1, "face_down": false})

func _new_card_node(card_id: int) -> Card:
	var card_state := engine.state.card(card_id)
	var owner_view: Player = player if card_state.owner == LOCAL_PLAYER else null
	var card := Card.create(card_state.id, card_state.definition, owner_view)
	cards[card_state.id] = card
	return card

# Cards in a deck are only data: their node is made when they leave it
func _card_node(event: Dictionary, from_deck: Deck) -> Card:
	if from_deck == null:
		return cards[event["card"]]
	var card := _new_card_node(event["card"])
	from_deck.take(card)
	return card

func _deck_for(zone: GameState.Zone) -> Deck:
	match zone:
		GameState.Zone.DECK:
			return player.deck
		GameState.Zone.ENCOUNTER_DECK:
			return encounter_deck
	return null

func _move_card_node(card: Card, event: Dictionary) -> float:
	var from: GameState.Zone = event["from"]
	var to: GameState.Zone = event["to"]
	if card.get_parent() == _resolve_spot and to != GameState.Zone.SET_ASIDE:
		return _leave_resolve_spot(card, to, event)
	match from:
		GameState.Zone.HAND:
			player.remove_from_hand(card)
		GameState.Zone.PLAY_AREA:
			player.area_for(card).remove_card(card)
		GameState.Zone.STAGING_AREA:
			staging_area.remove_card(card)
		GameState.Zone.ENGAGED:
			engaged_area.remove_card(card)
		GameState.Zone.ACTIVE_LOCATION:
			active_location_area.remove_card(card)
		GameState.Zone.ATTACHED, GameState.Zone.SHADOW:
			card.remove_from_host()
	if from in GameState.IN_PLAY_ZONES and to not in GameState.IN_PLAY_ZONES:
		card.clear_tokens()
		card.set_selected(false)
		card.committed = false
		card.exhausted = false
		card.face_down = false
	return _place(card, to, event)

# Puts a card node where `zone` is shown on the table
func _place(card: Card, zone: GameState.Zone, event: Dictionary) -> float:
	card.visible = true
	match zone:
		GameState.Zone.DECK:
			_into_deck(card, player.deck)
		GameState.Zone.HAND:
			return player.add_to_hand(card)
		GameState.Zone.DISCARD:
			player.add_to_discard(card)
		GameState.Zone.PLAY_AREA:
			player.area_for(card).add_card(card)
		GameState.Zone.ENCOUNTER_DECK:
			_into_deck(card, encounter_deck)
		GameState.Zone.ENCOUNTER_DISCARD:
			_to_pile(card, _encounter_discard)
		GameState.Zone.STAGING_AREA:
			staging_area.add_card(card)
		GameState.Zone.ENGAGED:
			if event["controller"] != LOCAL_PLAYER:
				return _hide(card)
			engaged_area.add_card(card)
		GameState.Zone.ACTIVE_LOCATION:
			active_location_area.add_card(card)
		GameState.Zone.ATTACHED:
			cards[event["attached_to"]].add_attachment(card)
		GameState.Zone.SHADOW:
			card.face_down = event["face_down"]
			cards[event["attached_to"]].add_shadow(card)
		GameState.Zone.QUEST:
			_reparent(card, quests_area)
			card.zone = Card.Zone.BATTLEFIELD
			card.move_to(Vector3.ZERO, Vector3(0, card.rotation_at_rest, 0), 0.3)
		GameState.Zone.SET_ASIDE when card.data.type in ["Treachery", "Event"]:
			return _hold_up(card)
		_:
			# Quest deck, set aside, removed, victory display: not shown on the table
			return _hide(card)
	return 0.0

# A revealed treachery or a played event leaves its zone while it resolves: show it
# big and face up instead of hiding it, so the player sees what is happening
func _hold_up(card: Card) -> float:
	_reparent(card, _resolve_spot)
	card.zone = Card.Zone.BATTLEFIELD
	card.move_to(Vector3(0, 0.02 * _resolve_spot.get_child_count(), 0), Vector3(0, card.rotation_at_rest, 0), 0.35, 0.0, RESOLVE_SCALE)
	return 0.4

# Keeps the card readable a moment longer, then sends it where the engine put it
func _leave_resolve_spot(card: Card, to: GameState.Zone, event: Dictionary) -> float:
	var hold := RESOLVE_HOLD
	_holding += 1
	get_tree().create_timer(hold).timeout.connect(func():
		_holding -= 1
		if card.get_parent() == _resolve_spot:
			_place(card, to, event))
	return hold + 0.3

func _into_deck(card: Card, deck: Deck):
	cards.erase(card.card_id)
	deck.put(card)

func _hide(card: Card) -> float:
	card.stop_motion()
	_reparent(card, _offstage)
	card.zone = Card.Zone.DISCARD
	card.visible = false
	return 0.0

func _to_pile(card: Card, pile: Node3D):
	_reparent(card, pile)
	card.zone = Card.Zone.DISCARD
	card.move_to(Vector3(0, 0.02 * pile.get_child_count(), 0), Vector3.ZERO, 0.3)

func _reparent(card: Card, parent: Node):
	if card.get_parent():
		card.reparent(parent, true)
	else:
		parent.add_child(card)

func _show_phase(phase: GameState.Phase):
	ui.set_turn_phase(phase as Enums.TurnPhase)
	if phase == GameState.Phase.QUEST:
		ui.set_willpower(0)
		ui.set_questing_threat(engine.staging_threat())
		ui.show_questing_panel()
	elif phase == GameState.Phase.TRAVEL:
		ui.hide_questing_panel()

# ---------------------------------------------------------------- Decisions (local controller)

func _show_decision(decision: Decision):
	if decision == null or decision.player != LOCAL_PLAYER or engine.state.game_over:
		return
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			# Nothing to do but pass: answer right away
			if decision.options.size() == 1:
				_answer({"type": "pass"}, true)
				return
			_ask_on_table(decision, "PASS")
		Decision.Type.SELECT_CARDS:
			if decision.options.all(_is_on_table):
				_ask_on_table(decision, "CONFIRM" if decision.min_count > 0 else "NONE")
				if decision.kind == &"commit":
					ui.set_questing_threat(engine.staging_threat())
					ui.set_willpower(0)
			else:
				_show_picker(decision)
		Decision.Type.CHOOSE_OPTION:
			ui.show_options(decision.prompt, decision.options, func(option: String): _answer(option), decision.kind)
		Decision.Type.CHOOSE_PLAYER:
			_answer(decision.options[0], true)

func _ask_on_table(decision: Decision, button_text: String):
	_decision = decision
	_selected.clear()
	ui.show_action(decision.prompt, decision.kind, button_text)
	var outline := Color(ScenarioUI.accent_of(decision.kind), 0.55)
	if decision.type == Decision.Type.SELECT_CARDS:
		_mark_selectable(decision.options, outline)
	else:
		var usable := {}
		for option: Dictionary in decision.options:
			if option["type"] != "pass":
				usable[option["card"]] = true
		_mark_selectable(usable.keys(), outline)

# Outlines the cards that answer the decision: on the table, or playable from the hand
func _mark_selectable(card_ids: Array, color: Color):
	for card_id: int in card_ids:
		if _is_on_table(card_id) or engine.state.card(card_id).zone == GameState.Zone.HAND:
			cards[card_id].set_selectable(true, color)
			_selectable.append(card_id)

func _is_on_table(card_id: int) -> bool:
	var zone := engine.state.card(card_id).zone
	return zone in GameState.IN_PLAY_ZONES and zone != GameState.Zone.SHADOW

func _show_picker(decision: Decision):
	var entries := []
	for card_id: int in decision.options:
		var definition := engine.state.card(card_id).definition
		entries.append({"id": card_id, "texture": Card.get_card_art_texture(definition), "name": definition.name})
	ui.show_picker(decision.prompt, entries, decision.min_count, decision.max_count, func(selected: Array): _answer(selected), decision.kind)

# The outline only ever shows the decision being answered, so it all goes with it
func _clear_prompt():
	for card_id in _selectable:
		cards[card_id].set_selectable(false)
	_selectable.clear()
	for card_id in _selected:
		if cards.has(card_id):
			cards[card_id].set_selected(false)
	_selected.clear()
	_decision = null
	ui.hide_action()

# `auto` marks an answer the table gave by itself, which undo skips
func _answer(answer: Variant, auto: bool = false) -> bool:
	var decision := engine.pending
	_clear_prompt()
	var error := engine.submit(decision.player, answer, auto)
	if error != "":
		push_warning(error)
		ui.add_log("[color=#e66]%s[/color]" % error)
		_show_decision(engine.pending)
		return false
	_forget_future_if_diverged()
	_update_undo_bar()
	return true

func on_interaction_button_down():
	if _decision == null:
		return
	match _decision.type:
		Decision.Type.ACTION_WINDOW:
			_answer({"type": "pass"})
		Decision.Type.SELECT_CARDS:
			_answer(_selected.duplicate())

func on_card_clicked(card: Card):
	if _decision == null:
		return
	match _decision.type:
		Decision.Type.SELECT_CARDS:
			if card.card_id not in _decision.options:
				return
			if card.card_id in _selected:
				_selected.erase(card.card_id)
			else:
				if _decision.max_count == 1 and not _selected.is_empty():
					cards[_selected[0]].set_selected(false)
					_selected.clear()
				_selected.append(card.card_id)
			card.set_selected(card.card_id in _selected)
			interaction_button.text = "CONFIRM" if not _selected.is_empty() or _decision.min_count > 0 else "NONE"
			if _decision.kind == &"commit":
				var willpower := 0
				for card_id in _selected:
					willpower += engine.stat(engine.state.card(card_id), &"willpower")
				ui.set_willpower(willpower)
		Decision.Type.ACTION_WINDOW:
			var actions := _decision.options.filter(func(option: Dictionary):
				return option["type"] == "activate" and option["card"] == card.card_id)
			if actions.size() == 1:
				_answer(actions[0])
			elif actions.size() > 1:
				var names: Array = actions.map(func(option: Dictionary): return option["action"])
				names.append("Cancel")
				ui.show_options("%s: which ability?" % card.data.name, names, func(choice: String):
					for option: Dictionary in actions:
						if option["action"] == choice:
							_answer(option))

func on_card_dropped_to_play(card: Card):
	if _decision == null or _decision.type != Decision.Type.ACTION_WINDOW:
		return
	var option := {"type": "play", "card": card.card_id}
	if option in _decision.options:
		_answer(option)
	else:
		ui.warn_action("%s can't be played now" % card.data.name)
