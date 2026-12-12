class_name Scenario
extends Node3D

# Presentation root. Owns the GameEngine, replays its events on the table at a
# readable pace, and is the local controller: it turns the engine's decisions
# into UI and the player's clicks and drags into answers.

const SAVE_PATH := "user://last_game.save"
# Pause after an event, so each step of the round can be seen
const PHASE_PAUSE := 0.4
const REVEAL_PAUSE := 0.5

@export var scenario_data: ScenarioData
# 0 picks a random seed; set one to replay a specific game
@export var seed: int = 0

@onready var player: Player = $Player
@onready var encounter_deck: Deck = $EncounterDeck
@onready var quests_area: Marker3D = $QuestsArea
@onready var ui: ScenarioUI = $UI
@onready var staging_area: PlayArea = $StagingArea
@onready var instructions_label: Label = %InstructionsLabel
@onready var interaction_button: Button = %PassButton

var engine := GameEngine.new()
var cards: Dictionary = {}

var _events: Array[Dictionary] = []
var _clock: float = 0.0
var _busy_until: float = 0.0
var _decision: Decision
var _selected: Array[int] = []
var _encounter_discard: Node3D

func _ready():
	interaction_button.button_down.connect(on_interaction_button_down)
	interaction_button.visible = false

	_encounter_discard = Node3D.new()
	_encounter_discard.name = "EncounterDiscard"
	add_child(_encounter_discard)
	_encounter_discard.position = encounter_deck.position + Vector3(-6, 0, 0)

	if seed == 0:
		seed = randi()
	print("Seed: %d" % seed)

	engine.event_emitted.connect(func(event: Dictionary): _events.append(event))
	var decklists: Array[DeckList] = [player.decklist]
	engine.start(GameSetup.new(seed, scenario_data, decklists))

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
func _apply_event(event: Dictionary) -> float:
	match event["type"]:
		&"card_created":
			_create_card_node(event)
		&"card_moved":
			return _move_card_node(cards[event["card"]], event["from"], event["to"])
		&"card_exhausted":
			cards[event["card"]].set_exhausted(event["exhausted"])
		&"resources_changed":
			cards[event["card"]].set_resources(event["resources"])
		&"threat_changed":
			player.set_threat(event["threat"])
		&"committed_changed":
			cards[event["card"]].set_selected(event["committed"])
		&"progress_changed":
			print("Quest progress: %d/%d" % [event["progress"], cards[event["card"]].data.quest_points])
		&"phase_started":
			_show_phase(event["phase"])
			return PHASE_PAUSE
		&"encounter_revealed":
			return REVEAL_PAUSE
		&"quest_resolved":
			ui.set_willpower(event["willpower"])
			ui.set_questing_threat(event["threat"])
			return PHASE_PAUSE
		&"decision_requested":
			_show_decision(engine.pending)
	return 0.0

func _create_card_node(event: Dictionary):
	var card_state := engine.state.card(event["card"])
	var owner_view: Player = player if card_state.owner == 0 else null
	var card := Card.create(card_state.id, card_state.definition, owner_view)
	cards[card_state.id] = card
	_attach(card, event["zone"])

func _move_card_node(card: Card, from: GameState.Zone, to: GameState.Zone) -> float:
	match from:
		GameState.Zone.HAND:
			player.remove_from_hand(card)
		GameState.Zone.PLAY_AREA:
			player.area_for(card).remove_card(card)
		GameState.Zone.STAGING_AREA:
			staging_area.remove_card(card)
		GameState.Zone.QUEST_DECK:
			card.visible = true
	if card.exhausted and to != GameState.Zone.PLAY_AREA:
		card.exhausted = false
	return _attach(card, to)

func _attach(card: Card, zone: GameState.Zone) -> float:
	match zone:
		GameState.Zone.DECK:
			card.zone = Card.Zone.DECK
			player.deck.add_card(card)
		GameState.Zone.HAND:
			return player.add_to_hand(card)
		GameState.Zone.DISCARD:
			player.add_to_discard(card)
		GameState.Zone.PLAY_AREA:
			player.area_for(card).add_card(card)
		GameState.Zone.ENCOUNTER_DECK:
			card.zone = Card.Zone.DECK
			encounter_deck.add_card(card)
		GameState.Zone.ENCOUNTER_DISCARD:
			_reparent(card, _encounter_discard)
			card.zone = Card.Zone.DISCARD
			var tween := create_tween().set_parallel(true)
			tween.tween_property(card, "position", Vector3(0, 0.02 * _encounter_discard.get_child_count(), 0), 0.3)
			tween.tween_property(card, "rotation_degrees", Vector3.ZERO, 0.3)
		GameState.Zone.STAGING_AREA:
			staging_area.add_card(card)
		GameState.Zone.QUEST:
			_reparent(card, quests_area)
			card.zone = Card.Zone.BATTLEFIELD
			card.visible = true
			var tween := create_tween().set_parallel(true)
			tween.tween_property(card, "position", Vector3.ZERO, 0.3)
			tween.tween_property(card, "rotation_degrees", Vector3(0, card.rotation_at_rest, 0), 0.3)
		GameState.Zone.QUEST_DECK:
			_reparent(card, quests_area)
			card.visible = false
		_:
			push_warning("No view for zone %s yet" % GameState.Zone.keys()[zone])
			_reparent(card, self)
			card.visible = false
	return 0.0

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
	if decision == null or decision.player != 0:
		return

	# Nothing to choose: pass right away
	if decision.type == Decision.Type.ACTION_WINDOW and decision.options.size() == 1:
		_answer({"type": "pass"})
		return
	if decision.type == Decision.Type.CHOOSE_PLAYER:
		_answer(decision.options[0])
		return

	_decision = decision
	instructions_label.text = decision.prompt
	interaction_button.visible = true
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			interaction_button.text = "PASS"
		Decision.Type.SELECT_CARDS:
			interaction_button.text = "CONFIRM"
			_selected.clear()
			ui.set_questing_threat(engine.staging_threat())
			ui.set_willpower(0)

func _answer(answer: Variant) -> bool:
	var decision := engine.pending
	_decision = null
	interaction_button.visible = false
	instructions_label.text = ""
	var error := engine.submit(decision.player, answer)
	if error != "":
		push_warning(error)
		_show_decision(engine.pending)
		return false
	return true

func on_interaction_button_down():
	if _decision == null:
		return
	match _decision.type:
		Decision.Type.ACTION_WINDOW:
			_answer({"type": "pass"})
		Decision.Type.SELECT_CARDS:
			var selected := _selected.duplicate()
			for card_id in selected:
				cards[card_id].set_selected(false)
			_selected.clear()
			_answer(selected)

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
				_selected.append(card.card_id)
			card.set_selected(card.card_id in _selected)
			var willpower := 0
			for card_id in _selected:
				willpower += engine.stat(engine.state.card(card_id), &"willpower")
			ui.set_willpower(willpower)
		Decision.Type.ACTION_WINDOW:
			for option: Dictionary in _decision.options:
				if option["type"] == "activate" and option["card"] == card.card_id:
					_answer(option)
					return

func on_card_dropped_to_play(card: Card):
	if _decision == null or _decision.type != Decision.Type.ACTION_WINDOW:
		return
	var option := {"type": "play", "card": card.card_id}
	if option in _decision.options:
		_answer(option)
	else:
		instructions_label.text = "%s can't be played now" % card.data.name
