class_name TableView
extends Node

# Shows the game on the table. Replays the engine's events at a readable pace (each
# handler returns how long to wait before the next one), rebuilds the whole table
# from the state after an undo, and audits that the table shows the state.
#
# Where a card is shown is decided in one place, spot(): event playback, the rebuild
# and the audit all go through it, so a new zone or visual is added once.
#
# With more than one player, the others' heroes, allies and engaged enemies are shown
# smaller, in the far left corner of the table, which the local player's rows leave
# free; their hands, decks and discard piles only as counts, in the players panel.

const PHASE_PAUSE := 0.4
const REVEAL_PAUSE := 0.6
# Between one attacker's strike and the next, when several attack together
const STRIKE_GAP := 0.12
const DAMAGE_COLOR := Color(1.0, 0.3, 0.22)
const HEAL_COLOR := Color(0.5, 0.95, 0.45)
const BLOCKED_COLOR := Color(0.85, 0.88, 0.92)
const SHORT_PAUSE := 0.3
# Between one card and the next going from the hand back to the deck, so they never cross
const RETURN_GAP := 0.12
# How long a revealed treachery or a played event stays held up before it goes to the discard pile
const RESOLVE_HOLD := 1.5
const RESOLVE_SCALE := 1.6
# On screen, between the centered prompt panel (a response to the card shows there) and the phases panel
const RESOLVE_SPOT := Vector3(17, 3, 9.5)
# On screen, below the phases panel: over no card that could be chosen as its target
const PLAYING_SPOT := Vector3(24.9, 3, 25.2)
const UNDER_TABLE_COLOR := Color(0.11, 0.085, 0.065)

enum Spot { DECK, HAND, ROW, ATTACHMENT, SHADOW, PILE, QUEST, RESOLVE, HIDDEN }

var scenario: Scenario
var cards: Dictionary = {}

var engine: GameEngine:
	get: return scenario.engine
var player: Player:
	get: return scenario.player
var ui: ScenarioUI:
	get: return scenario.ui

var _events: Array[Dictionary] = []
var _clock: float = 0.0
var _answered := false
var _busy_until: float = 0.0
# Cards still held up at the resolve spot after the engine moved them on
var _holding := 0
var _encounter_discard: Node3D
# Where a revealed treachery is shown while it resolves
var _resolve_spot: Node3D
# Where a card played from a hand is shown while it resolves or waits for a choice
var _playing_spot: Node3D
# The card the local player is choosing a target for: held up at the playing spot,
# though the engine keeps it in the hand until they choose
var _awaiting: Card
var _offstage: Node3D
# The quest panel follows the committed willpower until the quest resolves, then
# keeps the resolved numbers until the phase ends
var _quest_resolved := false
# Each player's board, by player index (SeatBoard)
var boards: Dictionary = {}
var table_camera: TableCamera
var players_panel: PlayersPanel
var sounds := TableSounds.new()

func _init(owner: Scenario) -> void:
	scenario = owner
	name = "TableView"

func setup():
	_encounter_discard = _pile("EncounterDiscard", scenario.encounter_deck.position + Vector3(-6, 0, 0))
	_resolve_spot = _pile("ResolveSpot", RESOLVE_SPOT)
	_playing_spot = _pile("PlayingSpot", PLAYING_SPOT)
	_offstage = _pile("Offstage", Vector3(0, -5, 0))
	var band := Node3D.new()
	band.name = "EncounterBand"
	scenario.add_child(band)
	for node: Node3D in [scenario.staging_area, scenario.active_location_area, scenario.quests_area,
			scenario.encounter_deck, _encounter_discard, _resolve_spot, _playing_spot]:
		node.reparent(band)
	_add_under_table()
	add_child(sounds)
	table_camera = TableCamera.new(scenario)
	add_child(table_camera)
	table_camera.setup(band)

# Every player's board, once the number of players is known
func build_seats():
	boards[Scenario.local_player] = SeatBoard.wrap(scenario)
	for index in engine.state.players.size():
		if index != Scenario.local_player:
			boards[index] = SeatBoard.build(scenario, index)
	for board: SeatBoard in boards.values():
		board.name_plate.visible = SeatBoard.SHOW_NAME_PLATES and boards.size() > 1
	if boards.size() > 1:
		boards[Scenario.local_player].tint_local(scenario)
	refresh_seat_tabs()

func board_of(player_index: int) -> SeatBoard:
	return boards.get(player_index)

# The player whose board shows the card, the local one for the hand, -1 for what is
# always in view (the encounter band) or not shown
func seat_of(card_id: int) -> int:
	var card_state := engine.state.card(card_id)
	match card_state.zone:
		GameState.Zone.HAND:
			return Scenario.local_player
		GameState.Zone.PLAY_AREA, GameState.Zone.ENGAGED, GameState.Zone.DISCARD, GameState.Zone.DECK:
			return card_state.controller
		GameState.Zone.ATTACHED, GameState.Zone.SHADOW:
			return seat_of(card_state.attached_to)
	return -1

# The tabs at the screen's edges name the boards on each side of the one in view, and
# light up when the decision shown has cards there
func refresh_seat_tabs():
	if table_camera == null or ui == null:
		return
	var names := scenario.player_names()
	var count := engine.state.players.size() if engine != null and engine.state != null else 1
	var focus := table_camera.focus
	var shown_overview := table_camera.overview or count < 2
	var left := "" if shown_overview or focus == 0 else _board_name(names, focus - 1)
	var right := "" if shown_overview or focus >= count - 1 else _board_name(names, focus + 1)
	var lit := [false, false]
	var accent := Color.WHITE
	var decision := scenario.controller.shown_decision()
	if decision != null and not shown_overview:
		accent = ScenarioUI.accent_of(decision.kind)
		for card_id in scenario.controller.selectable_cards():
			var seat := seat_of(card_id)
			if seat >= 0 and seat < focus:
				lit[0] = true
			elif seat > focus:
				lit[1] = true
	ui.show_seat_tabs(left, right, lit, accent)

func _board_name(names: Array, index: int) -> String:
	if index == Scenario.local_player:
		return "Your board"
	return names[index] if index < names.size() else "Player %d" % (index + 1)

func _add_under_table():
	var under := MeshInstance3D.new()
	under.name = "UnderTable"
	var plane := PlaneMesh.new()
	plane.size = Vector2(1200, 400)
	var material := StandardMaterial3D.new()
	material.albedo_color = UNDER_TABLE_COLOR
	material.roughness = 0.9
	plane.material = material
	under.mesh = plane
	scenario.add_child(under)
	under.position = Vector3(0, -0.03, 0)

func enqueue(event: Dictionary):
	_events.append(event)

func _process(delta):
	_clock += delta
	while not _events.is_empty() and _clock >= _busy_until:
		var wait := _apply_event(_events.pop_front())
		if wait > 0:
			_busy_until = _clock + wait
	if _answered and _events.is_empty():
		show_current_decision()

# Nothing left to animate: events applied, pauses over, no card held up, no card in flight
func is_settled() -> bool:
	if not _events.is_empty() or _clock < _busy_until or _holding > 0:
		return false
	for card: Card in cards.values():
		if card.is_moving():
			return false
	return true

# ---------------------------------------------------------------- Where cards are shown

# Where the table shows a card that is in `zone`: the kind of spot and its node
# (the deck, the row, the host card, the pile), or null when the kind needs none
func spot(card: Card, zone: GameState.Zone, controller: int, attached_to: int) -> Array:
	if zone in GameState.PLAYER_ZONES and controller != Scenario.local_player:
		var board := board_of(controller)
		match zone:
			GameState.Zone.DECK:
				return [Spot.DECK, board.deck]
			GameState.Zone.PLAY_AREA:
				return [Spot.ROW, board.area_for(card)]
			GameState.Zone.ENGAGED:
				return [Spot.ROW, board.engaged_area]
			GameState.Zone.DISCARD:
				return [Spot.PILE, board.discard_pile]
		return [Spot.HIDDEN, null]
	match zone:
		GameState.Zone.DECK:
			return [Spot.DECK, player.deck]
		GameState.Zone.ENCOUNTER_DECK:
			return [Spot.DECK, scenario.encounter_deck]
		GameState.Zone.HAND:
			return [Spot.HAND, null]
		GameState.Zone.PLAY_AREA:
			return [Spot.ROW, player.area_for(card)]
		GameState.Zone.STAGING_AREA:
			return [Spot.ROW, scenario.staging_area]
		GameState.Zone.ENGAGED:
			return [Spot.ROW, scenario.engaged_area]
		GameState.Zone.ACTIVE_LOCATION:
			return [Spot.ROW, scenario.active_location_area]
		GameState.Zone.ATTACHED:
			return [Spot.ATTACHMENT, cards.get(attached_to)]
		GameState.Zone.SHADOW:
			return [Spot.SHADOW, cards.get(attached_to)]
		GameState.Zone.DISCARD:
			return [Spot.PILE, player.discard_pile]
		GameState.Zone.ENCOUNTER_DISCARD:
			return [Spot.PILE, _encounter_discard]
		GameState.Zone.QUEST:
			return [Spot.QUEST, scenario.quests_area]
		GameState.Zone.SET_ASIDE when card.data.type == "Treachery":
			return [Spot.RESOLVE, _resolve_spot]
		GameState.Zone.SET_ASIDE when card.data.type == "Event":
			return [Spot.RESOLVE, _playing_spot]
	# Quest deck, set aside, removed, victory display: not shown on the table
	return [Spot.HIDDEN, null]

# Puts a card node at its spot. Returns how long to wait before the next event
func place(card: Card, zone: GameState.Zone, controller: int, attached_to: int, face_down: bool = false) -> float:
	card.visible = true
	var at := spot(card, zone, controller, attached_to)
	var node: Node = at[1]
	match at[0]:
		Spot.DECK:
			cards.erase(card.card_id)
			if node != null and card.zone == Card.Zone.HAND:
				node.put_from_hand(card, player.camera.global_position)
				return RETURN_GAP
			elif node != null:
				node.put(card)
			else:
				# Another player's deck has no pile on the table
				card.stop_motion()
				card.queue_free()
		Spot.HAND:
			return player.add_to_hand(card)
		Spot.ROW:
			node.add_card(card)
		Spot.ATTACHMENT:
			node.add_attachment(card)
		Spot.SHADOW:
			card.face_down = face_down
			node.add_shadow(card)
		Spot.PILE:
			_reparent(card, node)
			card.zone = Card.Zone.DISCARD
			card.move_to(Vector3(0, 0.02 * node.get_child_count(), 0), Vector3.ZERO, 0.3)
		Spot.QUEST:
			_reparent(card, node)
			card.zone = Card.Zone.BATTLEFIELD
			card.move_to(Vector3.ZERO, Vector3(0, card.rotation_at_rest, 0), 0.3)
		Spot.RESOLVE:
			return _hold_up(card, node)
		Spot.HIDDEN:
			return _hide(card)
	return 0.0

# "" when the node is at the spot of its zone, else what is wrong
func _check_spot(card: Card, card_state: CardState) -> String:
	var at := spot(card, card_state.zone, card_state.controller, card_state.attached_to)
	var node: Node = at[1]
	var ok := true
	match at[0]:
		Spot.HAND:
			ok = card in player.hand_cards or (card == _awaiting and card.get_parent() == _playing_spot)
		Spot.ROW:
			ok = card in node.cards
		Spot.ATTACHMENT:
			ok = card.host == node and card in node.attachments
		Spot.SHADOW:
			ok = card.host == node and card in node.shadows
		Spot.PILE, Spot.QUEST, Spot.RESOLVE:
			ok = card.get_parent() == node
		Spot.HIDDEN:
			return "" if not card.visible else "is visible but should be hidden"
	if not ok:
		return "is shown under %s" % card.get_parent().name
	if not card.visible:
		return "is hidden"
	return ""

# Takes the node out of wherever it is shown now, before it goes somewhere else
func _take_away(card: Card):
	if card.zone == Card.Zone.HAND:
		player.remove_from_hand(card)
	elif card.host != null:
		card.remove_from_host()
	elif card.get_parent() is PlayArea:
		card.get_parent().remove_card(card)

# ---------------------------------------------------------------- Events

# Shows one engine event. Returns how long to wait before the next one.
# Handlers read the event, not the state: the state is already ahead of the table.
func _apply_event(event: Dictionary) -> float:
	var line := GameLog.describe(engine.state, event, Scenario.local_player)
	if line != "":
		ui.add_log(line)
	var wait := _show_event(event)
	refresh_players()
	if event["type"] != &"decision_requested":
		# A stat changes with modifiers and with constant abilities of other cards
		# entering or leaving play, which no single event announces: recount them all
		_show_stats()
		if engine.state.phase == GameState.Phase.QUEST and not _quest_resolved:
			ui.set_willpower(_committed_willpower())
			ui.set_questing_threat(_staging_threat())
	return wait

func _show_stats():
	for card_id in cards:
		var card: Card = cards[card_id]
		if card.visible:
			card.set_stats(_stats_of(card))

# The current value of each stat the card shows, or nothing while it is out of play or face down
func _stats_of(card: Card) -> Dictionary:
	var card_state := engine.state.card(card.card_id)
	var values := {}
	if card_state.zone not in GameState.IN_PLAY_ZONES or card_state.face_down:
		return values
	for stat_name in Card.shown_stats(card.data.type):
		values[stat_name] = engine.stat(card_state, stat_name)
	return values

func _show_event(event: Dictionary) -> float:
	match event["type"]:
		&"card_created":
			_create_card_node(event)
		&"card_moved":
			var from_deck := _deck_for(event["from"], event["owner"])
			if _in_deck(event["from"]) and _in_deck(event["to"]):
				var to_deck := _deck_for(event["to"], event["controller"])
				if from_deck != to_deck:
					if from_deck != null:
						from_deck.set_count(from_deck.count - 1)
					if to_deck != null:
						to_deck.set_count(to_deck.count + 1)
				return 0.0
			return _move_card_node(_card_node(event, from_deck), event)
		&"zone_shuffled":
			var deck := _deck_for(event["zone"], event["owner"])
			if deck != null and deck.is_receiving():
				# The cards of a mulligan land before the pile is shuffled
				_events.push_front(event)
				return RETURN_GAP
			if deck != null:
				deck.shuffle()
				return SHORT_PAUSE
		&"card_exhausted":
			cards[event["card"]].set_exhausted(event["exhausted"])
		&"resources_changed":
			cards[event["card"]].set_resources(event["resources"])
		&"damage_changed":
			cards[event["card"]].set_damage(event["damage"])
			if event["amount"] > 0:
				cards[event["card"]].pop_text("-%d" % event["amount"], DAMAGE_COLOR)
				sounds.play(&"hit")
			elif event["amount"] < 0:
				cards[event["card"]].pop_text("+%d" % -event["amount"], HEAL_COLOR)
			return SHORT_PAUSE if event["amount"] > 0 else 0.0
		&"progress_changed":
			if event["progress"] > cards[event["card"]].token_value(&"progress"):
				sounds.play(&"progress")
			cards[event["card"]].set_progress(event["progress"])
		&"threat_changed":
			if event["player"] == Scenario.local_player:
				if event["threat"] > player.threat_dial.value and engine.state.round_number > 0:
					sounds.play(&"threat")
				player.set_threat(event["threat"])
		&"committed_changed":
			cards[event["card"]].set_committed(event["committed"])
		&"encounter_peeked":
			if event["player"] == Scenario.local_player:
				return _show_peek(event["card"])
		&"shadow_peeked":
			if event["player"] == Scenario.local_player:
				return _show_peek(event["card"], false)
		&"round_started":
			ui.set_round(event["round"])
		&"phase_started":
			show_phase(event["phase"])
			return PHASE_PAUSE
		&"encounter_revealed":
			sounds.play(&"reveal")
			return REVEAL_PAUSE
		&"traveled", &"location_explored", &"stage_defeated":
			return REVEAL_PAUSE
		&"quest_flipped":
			cards[event["card"]].show_side_b()
			return REVEAL_PAUSE
		&"shadow_revealed":
			sounds.play(&"reveal")
			return maxf(REVEAL_PAUSE, cards[event["card"]].set_face_down(false))
		&"enemy_attacks":
			return SHORT_PAUSE
		&"attack_resolved":
			return _strike([event["enemy"]], event["target"], event["damage"])
		&"player_attack":
			return _strike(event["attackers"], event["enemy"], event["damage"])
		&"card_destroyed":
			sounds.play(&"destroyed")
			return SHORT_PAUSE
		&"enemy_engaged":
			return SHORT_PAUSE
		&"quest_resolved":
			_quest_resolved = true
			ui.set_willpower(event["willpower"])
			ui.set_questing_threat(event["threat"])
			return PHASE_PAUSE
		&"game_over":
			scenario.controller.clear_prompt()
			ui.hide_options()
			ui.hide_picker()
			sounds.play(&"victory" if event["result"] == GameState.Result.VICTORY else &"defeat")
			ui.show_game_over(event["result"] == GameState.Result.VICTORY, event["reason"], event["score"], engine.state.round_number)
		&"decision_requested":
			show_current_decision()
	return 0.0

# The attackers strike the target one right after the other. The damage comes in an event
# of its own, shown when the last one hits; an attack that does none says so
func _strike(attackers: Array, target_id: int, damage: int) -> float:
	var target: Card = cards[target_id]
	var hit := 0.0
	for i in attackers.size():
		hit = cards[attackers[i]].lunge(target.global_position, i * STRIKE_GAP)
	if damage > 0:
		return hit
	get_tree().create_timer(hit).timeout.connect(func():
		if is_instance_valid(target) and target.is_inside_tree():
			target.pop_text("Blocked", BLOCKED_COLOR)
			sounds.play(&"block"))
	return hit + SHORT_PAUSE

# Shows the decision the engine waits on, once the table has caught up with it. In a
# network game the other players' answers move the engine on while the table still
# plays earlier events: the decision is shown with the last of them
func show_current_decision():
	if _events.is_empty():
		_answered = false
		scenario.controller.show_current()

# Another player's answer may close or change what this table shows, with no event
# to say so: look again once the table has caught up
func on_answered(_player: int):
	_answered = true

# The players panel follows the state, which is ahead of the table by the events
# still queued: close enough for counts and threat
func refresh_players():
	var deciding := _deciding_players()
	var names := scenario.player_names()
	if players_panel != null:
		players_panel.refresh(engine.state, names, deciding, scenario.connected_players())
	for index in boards:
		var board: SeatBoard = boards[index]
		var who: String = names[index] if index < names.size() else "Player %d" % (index + 1)
		board.set_label("%s  ·  threat %d" % [who, engine.state.players[index].threat], index in deciding)

func _deciding_players() -> Array:
	return engine.pendings().map(func(decision: Decision): return decision.player)

func show_phase(phase: GameState.Phase):
	_quest_resolved = false
	ui.set_turn_phase(phase as Enums.TurnPhase)
	if phase == GameState.Phase.QUEST:
		ui.set_willpower(_committed_willpower())
		ui.set_questing_threat(_staging_threat())
		ui.show_questing_panel()
	elif phase == GameState.Phase.TRAVEL:
		ui.hide_questing_panel()

# The threat of the cards the table shows in the staging area, which may be behind
# the engine's while revealed cards are still being animated
func _staging_threat() -> int:
	var total := 0
	for card: Card in scenario.staging_area.cards:
		var card_state := engine.state.card(card.card_id)
		if card_state.zone == GameState.Zone.STAGING_AREA and not engine.prevents(&"contribute_threat", card_state):
			total += engine.stat(card_state, &"threat")
	return total

func _committed_willpower() -> int:
	var total := 0
	for card_id in cards:
		var card: Card = cards[card_id]
		if card.committed:
			total += engine.stat(engine.state.card(card_id), &"willpower")
	return total

func _create_card_node(event: Dictionary):
	if _in_deck(event["zone"]):
		var deck := _deck_for(event["zone"], event["owner"])
		if deck != null:
			deck.set_count(deck.count + 1)
		return
	var card := new_card_node(event["card"])
	var card_state := engine.state.card(event["card"])
	place(card, event["zone"], card_state.controller, -1)

func new_card_node(card_id: int) -> Card:
	var card_state := engine.state.card(card_id)
	var owner_view: Player = player if card_state.owner == Scenario.local_player else null
	var card := Card.create(card_state.id, card_state.definition, owner_view)
	cards[card_state.id] = card
	return card

# Cards in a deck are only data: their node is made when they leave it
func _card_node(event: Dictionary, from_deck: Deck) -> Card:
	if not _in_deck(event["from"]):
		return cards[event["card"]]
	var card := new_card_node(event["card"])
	if from_deck != null:
		from_deck.take(card)
	else:
		_offstage.add_child(card)
	return card

static func _in_deck(zone: GameState.Zone) -> bool:
	return zone == GameState.Zone.DECK or zone == GameState.Zone.ENCOUNTER_DECK

# The pile on the table for a deck zone: none for another player's deck
func _deck_for(zone: GameState.Zone, owner: int) -> Deck:
	match zone:
		GameState.Zone.DECK:
			var board := board_of(owner)
			return board.deck if board != null else null
		GameState.Zone.ENCOUNTER_DECK:
			return scenario.encounter_deck
	return null

func _move_card_node(card: Card, event: Dictionary) -> float:
	sounds.play(&"card")
	var from: GameState.Zone = event["from"]
	var to: GameState.Zone = event["to"]
	if card == _awaiting:
		_awaiting = null
	if from == GameState.Zone.SET_ASIDE and card.get_parent() in [_resolve_spot, _playing_spot]:
		return _leave_resolve_spot(card, to, event)
	_take_away(card)
	if from in GameState.IN_PLAY_ZONES and to not in GameState.IN_PLAY_ZONES:
		card.leave_play()
	return place(card, to, event["controller"], event["attached_to"], event["face_down"])

# A revealed treachery or a played event leaves its zone while it resolves: show it
# big and face up instead of hiding it, so the player sees what is happening
func _hold_up(card: Card, at: Node3D) -> float:
	_reparent(card, at)
	card.zone = Card.Zone.BATTLEFIELD
	card.move_to(Vector3(0, 0.02 * at.get_child_count(), 0), Vector3(0, card.rotation_at_rest, 0), 0.35, 0.0, RESOLVE_SCALE)
	return 0.4

# While the local player chooses what `card_id` goes on, the card waits at the playing
# spot instead of lying where it was dropped. With -1, or another card, one that was
# waiting and wasn't played after all goes back to the hand
func hold_for_choice(card_id: int):
	if _awaiting != null and _awaiting.card_id == card_id:
		return
	if _awaiting != null:
		var dropped := _awaiting
		_awaiting = null
		player.add_to_hand_now(dropped, true)
	if card_id < 0 or engine.state.card(card_id).zone != GameState.Zone.HAND:
		return
	_awaiting = cards[card_id]
	player.remove_from_hand(_awaiting)
	_hold_up(_awaiting, _playing_spot)

# Keeps the card readable a moment longer, then sends it where the engine put it
func _leave_resolve_spot(card: Card, to: GameState.Zone, event: Dictionary) -> float:
	_holding += 1
	var held_at := card.get_parent()
	get_tree().create_timer(RESOLVE_HOLD).timeout.connect(func():
		_holding -= 1
		if card.get_parent() == held_at:
			place(card, to, event["controller"], event["attached_to"], event["face_down"]))
	return RESOLVE_HOLD + 0.3

# A card looked at stays held up, face up, while the player decides what to do with
# what they saw, and goes back onto the deck with their next answer. Its node is only a
# view: the card is still in the deck, so it is not one of `cards`
var _peeked: Card
var _peeked_from_deck := true

# A card only this player may look at, held up face up until their next answer: the top
# of the encounter deck (it flies back there) or a shadow card (the copy just vanishes)
func _show_peek(card_id: int, from_deck: bool = true) -> float:
	release_peek()
	_peeked = Card.create(card_id, engine.state.card(card_id).definition, null)
	_peeked_from_deck = from_deck
	if from_deck:
		scenario.encounter_deck.show_top(_peeked)
	else:
		_resolve_spot.add_child(_peeked)
	return _hold_up(_peeked, _resolve_spot)

# The pile the clicked card lies in, laid out by the UI from the state: index 0, the top,
# comes first
func show_pile_of(card: Card):
	var card_state := engine.state.card(card.card_id)
	var title := "Encounter discard pile"
	if card_state.zone == GameState.Zone.DISCARD:
		title = "Your discard pile" if card_state.controller == Scenario.local_player else "%s's discard pile" % _board_name(scenario.player_names(), card_state.controller)
	var ids: Array = engine.state.zone(card_state.zone, card_state.controller) if card_state.zone == GameState.Zone.DISCARD else engine.state.zone(card_state.zone)
	var textures := []
	for card_id: int in ids:
		textures.append(Card.get_card_art_texture(engine.state.card(card_id).definition))
	_unhover(card)
	ui.show_pile(title, textures)

# The enlarged view of the clicked card goes away under a pile shown over the table
func _unhover(card: Card):
	if card.state == Card.State.HIGHLIGHT:
		card.leave_highlight()
		card.state = Card.State.REST

const ENCOUNTER_TYPE_ORDER := ["Enemy", "Location", "Treachery", "Objective"]

# What is left in the encounter deck, grouped by type and then by name: never in deck
# order, which no player may know
func show_encounter_deck():
	var ids: Array = engine.state.zone(GameState.Zone.ENCOUNTER_DECK).duplicate()
	var rank := func(card_id: int) -> Array:
		var data: CardData = engine.state.card(card_id).definition
		var type_rank := ENCOUNTER_TYPE_ORDER.find(data.type)
		return [type_rank if type_rank >= 0 else ENCOUNTER_TYPE_ORDER.size(), data.name]
	ids.sort_custom(func(a: int, b: int) -> bool:
		var first: Array = rank.call(a)
		var second: Array = rank.call(b)
		return first[0] < second[0] or (first[0] == second[0] and first[1] < second[1]))
	var textures := []
	for card_id: int in ids:
		textures.append(Card.get_card_art_texture(engine.state.card(card_id).definition))
	ui.show_pile("Encounter deck, by type (the order stays secret)", textures)

# The quest: the stage in play and then the stages still to come, in order, each by
# both of its sides. clicked: the quest card the click came from
func show_quest_deck(clicked: Card):
	_unhover(clicked)
	var ids: Array = engine.state.zone(GameState.Zone.QUEST) + engine.state.zone(GameState.Zone.QUEST_DECK)
	var textures := []
	for card_id: int in ids:
		var data: CardData = engine.state.card(card_id).definition
		textures.append(Card.quest_art_texture(data, "A"))
		textures.append(Card.quest_art_texture(data, "B"))
	ui.show_pile("Quest: the current stage and the ones ahead", textures, "%d stages" % ids.size())

func release_peek():
	if _peeked != null and is_instance_valid(_peeked):
		if _peeked_from_deck:
			scenario.encounter_deck.hide_top(_peeked)
		else:
			_peeked.queue_free()
	_peeked = null

func _hide(card: Card) -> float:
	card.stop_motion()
	_reparent(card, _offstage)
	card.zone = Card.Zone.DISCARD
	card.visible = false
	return 0.0

func _reparent(card: Card, parent: Node):
	if card.get_parent():
		card.reparent(parent, true)
	else:
		parent.add_child(card)

func _pile(pile_name: String, at: Vector3) -> Node3D:
	var pile := Node3D.new()
	pile.name = pile_name
	scenario.add_child(pile)
	pile.position = at
	return pile

# ---------------------------------------------------------------- Rebuild

# Builds the whole table straight from the state, the way it is now, without
# animation. Whatever the events show on the table has to be shown here too: the
# audit compares both
func rebuild():
	var s := engine.state
	Card.instant_moves = true
	for index in boards:
		boards[index].deck.set_count(s.zone(GameState.Zone.DECK, index).size())
	scenario.encounter_deck.set_count(s.zone(GameState.Zone.ENCOUNTER_DECK).size())
	player.set_threat(s.players[Scenario.local_player].threat)
	if s.round_number > 0:
		ui.set_round(s.round_number)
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
		var card := new_card_node(card_state.id)
		_offstage.add_child(card)
		card.exhausted = card_state.exhausted
		card.committed = card_state.committed
		if spot(card, card_state.zone, card_state.controller, card_state.attached_to)[0] == Spot.HAND:
			player.add_to_hand_now(card)
		else:
			place(card, card_state.zone, card_state.controller, card_state.attached_to, card_state.face_down)
		if card_state.zone == GameState.Zone.QUEST:
			card.show_side_b(true)
		card.set_damage(card_state.damage)
		card.set_progress(card_state.progress)
		card.set_resources(card_state.resources)
	_show_stats()
	refresh_players()
	if s.phase != GameState.Phase.SETUP:
		show_phase(s.phase)
	Card.instant_moves = false
	if s.game_over:
		ui.show_game_over(s.result == GameState.Result.VICTORY, s.end_reason, engine.score(), s.round_number)

static func _rebuild_rank(card_state: CardState) -> int:
	match card_state.zone:
		GameState.Zone.ATTACHED:
			return 1
		GameState.Zone.SHADOW:
			return 2
	return 0

func _zone_index(card_state: CardState) -> int:
	return engine.state.zone(card_state.zone, card_state.controller).find(card_state.id)

# ---------------------------------------------------------------- Audit
# The table must show the state. Checked by tools/table_audit.gd after each batch of
# events and after each undo, so a new visual that the rebuild misses breaks a check
# instead of showing up only when someone undoes.

func audit() -> Array[String]:
	var problems: Array[String] = []
	var s := engine.state
	var local := Scenario.local_player
	# By itself the table only passes, or accepts a response that only helps (the engine
	# marks those): every other answer is the player's
	for entry: Dictionary in engine.history:
		if entry.get("auto", false) and not entry.get("only_helps", false) and str(entry["answer"]) != str({"type": "pass"}):
			problems.append("the table answered %s by itself with %s" % [entry["kind"], entry["answer"]])
			break
	var choosing := engine.pending_for(local)
	# In a network game the answer may still be on its way to the host
	if choosing != null and LocalController.takes_by_itself(choosing) and not Net.in_game:
		problems.append("the table asks about %s instead of taking it" % choosing.automatic)
	if LocalController.card_awaiting(choosing) != (_awaiting.card_id if _awaiting != null else -1):
		problems.append("the card waiting for a choice is not the one held up")
	for index in boards:
		var deck: Deck = boards[index].deck
		if deck.count != s.zone(GameState.Zone.DECK, index).size():
			problems.append("deck of player %d shows %d, state has %d" % [index + 1, deck.count, s.zone(GameState.Zone.DECK, index).size()])
	if scenario.encounter_deck.count != s.zone(GameState.Zone.ENCOUNTER_DECK).size():
		problems.append("encounter deck shows %d, state has %d" % [scenario.encounter_deck.count, s.zone(GameState.Zone.ENCOUNTER_DECK).size()])
	if player.threat_dial.value != s.players[local].threat:
		problems.append("threat shows %d, state has %d" % [player.threat_dial.value, s.players[local].threat])
	var in_hand := player.hand_cards.size() + (1 if _awaiting != null else 0)
	if in_hand != s.zone(GameState.Zone.HAND, local).size():
		problems.append("hand shows %d cards, state has %d" % [in_hand, s.zone(GameState.Zone.HAND, local).size()])
	if s.phase == GameState.Phase.QUEST and not _quest_resolved and ui.quest_power != engine.committed_willpower():
		problems.append("quest power shows %d, committed willpower is %d" % [ui.quest_power, engine.committed_willpower()])
	if s.phase == GameState.Phase.QUEST and not _quest_resolved and ui.questing_threat != engine.staging_threat():
		problems.append("questing threat shows %d, staging threat is %d" % [ui.questing_threat, engine.staging_threat()])
	for card_state: CardState in s.cards.values():
		var where := "%s (#%d, %s)" % [card_state.definition.name, card_state.id, GameState.Zone.keys()[card_state.zone]]
		if card_state.zone in [GameState.Zone.DECK, GameState.Zone.ENCOUNTER_DECK]:
			if cards.has(card_state.id):
				problems.append("%s has a node while in a deck" % where)
			continue
		if not cards.has(card_state.id):
			problems.append("%s has no node" % where)
			continue
		var card: Card = cards[card_state.id]
		var shown := _check_spot(card, card_state)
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
			var modified := {}
			var values := _stats_of(card)
			for stat_name in values:
				if values[stat_name] != card.data.get(stat_name):
					modified[stat_name] = values[stat_name]
			if card.shown_modified_stats() != modified:
				problems.append("%s modified stats show %s, state has %s" % [where, card.shown_modified_stats(), modified])
	return problems
