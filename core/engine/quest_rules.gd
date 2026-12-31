class_name QuestRules
extends RefCounted

# Quest phase (commit, staging, resolution), travel phase, locations and quest stages.

var engine: GameEngine:
	get: return _engine.get_ref()
var state: GameState:
	get: return engine.state

var _engine: WeakRef

func _init(owner: GameEngine) -> void:
	_engine = weakref(owner)

# ---------------------------------------------------------------- Stages

func reveal_first_stage() -> void:
	var deck := state.zone(GameState.Zone.QUEST_DECK)
	if not deck.is_empty():
		_reveal_stage(state.card(deck[0]))

# Moves on from the current stage to the next quest card, or wins when there is none
func advance() -> void:
	var deck := state.zone(GameState.Zone.QUEST_DECK)
	if deck.is_empty():
		engine.end_game(GameState.Result.VICTORY, "The players defeated the last quest stage")
		return
	advance_to(state.card(deck[0]))

func advance_to(next: CardState) -> void:
	var current := state.current_quest()
	if current != null:
		engine.move_card(current, GameState.Zone.SET_ASIDE)
	_reveal_stage(next)

func check_stage_defeated() -> void:
	var e := engine
	var current := state.current_quest()
	if current == null or state.game_over:
		return
	var points := e.stat(current, &"quest_points")
	if points <= 0 or current.progress < points or e.prevents(&"defeat_stage", current):
		return
	e.emit(&"stage_defeated", {"card": current.id, "stage": (current.definition as QuestCardData).stage})
	var script := e.script_of(current)
	if script == null or not script.on_defeated(e, current):
		advance()

# Side A first (setup instructions), then side B and its "when revealed" text
func _reveal_stage(card: CardState) -> void:
	var e := engine
	e.move_card(card, GameState.Zone.QUEST)
	var script := e.script_of(card)
	if script != null:
		script.setup(e, card)
	e.later(func(): e.emit(&"quest_flipped", {"card": card.id}))
	if script != null:
		e.later(e.resolve_effect.bind(card, script.when_revealed.bind(e, card)))

# ---------------------------------------------------------------- Commit

func commit_characters() -> void:
	engine.in_parallel(_ask_commit)

func _ask_commit(player: int) -> void:
	var e := engine
	var available := e.ready_characters(player)
	e.select_cards(player, &"commit", "Commit characters to the quest", available, 0, available.size(), func(chosen: Array):
		for card: CardState in chosen:
			e.exhaust(card)
			commit(card)
		for card: CardState in chosen:
			e.trigger(&"committed", {"card": card, "player": player})
	)

func commit(card: CardState) -> void:
	card.committed = true
	engine.emit(&"committed_changed", {"card": card.id, "committed": true})

func remove_from_quest(card: CardState) -> void:
	if not card.committed:
		return
	card.committed = false
	engine.emit(&"committed_changed", {"card": card.id, "committed": false})

func committed_characters() -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(state.all_characters().filter(func(c: CardState): return c.committed))
	return result

# ---------------------------------------------------------------- Staging

func staging() -> void:
	for player in state.turn_order():
		engine.later(reveal_encounter_card)

# Reveals the top encounter card: enemies and locations go to the staging area,
# treacheries resolve and go to the discard pile. Handles doomed, surge and
# "when revealed" (which players may cancel with a response). An empty encounter deck is
# reshuffled only during the quest phase; in another one (a travel cost) nothing is revealed
func reveal_encounter_card() -> void:
	var e := engine
	var deck := state.zone(GameState.Zone.ENCOUNTER_DECK)
	if deck.is_empty() and state.phase == GameState.Phase.QUEST:
		for card in state.zone_cards(GameState.Zone.ENCOUNTER_DISCARD):
			e.move_card(card, GameState.Zone.ENCOUNTER_DECK)
		e.shuffle(GameState.Zone.ENCOUNTER_DECK)
	if deck.is_empty():
		return

	var card := state.card(deck[0])
	e.emit(&"encounter_revealed", {"card": card.id})
	if card.is_type("Enemy") or card.is_type("Location") or card.is_type("Objective"):
		e.move_card(card, GameState.Zone.STAGING_AREA)
	else:
		e.move_card(card, GameState.Zone.SET_ASIDE)

	var doomed := int(card.definition.keywords.get("doomed", 0))
	if doomed > 0:
		for player in state.turn_order():
			e.raise_threat(player, doomed)

	e.trigger(&"revealed", {"card": card})
	if card.definition.has_keyword("guarded"):
		e.later(_guard.bind(card))
	var script := e.script_of(card)
	if CardScripts.overrides(card.definition, &"when_revealed"):
		var context := {"card": card, "cancelled": false}
		var effect := e.begin_effect(card)
		e.trigger(&"when_revealed", context)
		e.later(func():
			if context["cancelled"]:
				e.log("%s: \"when revealed\" cancelled" % card.definition.name)
			else:
				script.when_revealed(e, card))
		e.later(e.end_effect.bind(effect))
	e.later(func():
		if card.zone == GameState.Zone.SET_ASIDE:
			e.discard(card))
	if card.definition.has_keyword("surge"):
		e.later(reveal_encounter_card)

# ---------------------------------------------------------------- Resolution

# Guarded: the next encounter card is revealed to guard the objective. It stays guarded
# while that card is in play
func _guard(objective: CardState) -> void:
	var deck := state.zone(GameState.Zone.ENCOUNTER_DECK)
	if deck.is_empty():
		return
	objective.guarded_by = deck[0]
	reveal_encounter_card()

func is_guarded(objective: CardState) -> bool:
	return objective.guarded_by >= 0 and state.card(objective.guarded_by).zone in GameState.IN_PLAY_ZONES

func resolve() -> void:
	var e := engine
	var willpower := e.committed_willpower()
	var threat := e.staging_threat()
	var difference := willpower - threat
	e.emit(&"quest_resolved", {"willpower": willpower, "threat": threat})
	if difference > 0:
		place_progress(difference)
	elif difference < 0:
		for player in state.turn_order():
			e.raise_threat(player, -difference)
		e.trigger(&"quest_failed", {"threat": threat, "willpower": willpower})
	for card in committed_characters():
		remove_from_quest(card)

# Progress goes to the active location first, the rest to the current quest
func place_progress(amount: int) -> void:
	var e := engine
	var location := state.active_location()
	if location != null:
		var on_location := mini(amount, maxi(e.stat(location, &"quest_points") - location.progress, 0))
		e.add_progress(location, on_location)
		amount -= on_location
	var current := state.current_quest()
	if amount > 0 and current != null:
		e.add_progress(current, amount)

func explore(location: CardState) -> void:
	var e := engine
	e.emit(&"location_explored", {"card": location.id})
	if location.definition.victory_points > 0:
		e.move_card(location, GameState.Zone.VICTORY_DISPLAY)
	else:
		e.discard(location)
	var script := e.script_of(location)
	if script != null:
		e.later(e.resolve_effect.bind(location, script.after_explored.bind(e, location)))
	e.notify_left_play(location)
	e.trigger(&"explored", {"card": location})

func locations_in_play() -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(state.zone_cards(GameState.Zone.STAGING_AREA).filter(func(c: CardState): return c.is_type("Location")))
	if state.active_location() != null:
		result.append(state.active_location())
	return result

# ---------------------------------------------------------------- Travel

func travel() -> void:
	var e := engine
	if state.active_location() != null:
		return
	var options: Array[CardState] = []
	var forced: Array[CardState] = []
	for card in state.zone_cards(GameState.Zone.STAGING_AREA):
		if card.is_type("Location"):
			var script := e.script_of(card)
			if script == null or script.can_travel(e, card):
				options.append(card)
				if script != null and script.must_travel_to(e, card):
					forced.append(card)
	var prompt := "Travel to a location? Choose none to stay"
	if not forced.is_empty():
		options = forced
		prompt = "You must travel to %s" % forced[0].definition.name
	var on_choice := func(chosen: Array):
		if chosen.is_empty():
			return
		var location: CardState = chosen[0]
		var script := e.script_of(location)
		if script != null:
			e.resolve_effect(location, script.pay_travel_cost.bind(e, location))
		e.later(_arrive.bind(location))
	if forced.is_empty():
		e.select_cards(state.first_player, &"travel", prompt, options, 0, 1, on_choice)
	else:
		e.select_or_take(state.first_player, &"travel", prompt, options, 1, on_choice)

func _arrive(location: CardState) -> void:
	var e := engine
	if location.zone != GameState.Zone.STAGING_AREA:
		return
	e.move_card(location, GameState.Zone.ACTIVE_LOCATION)
	e.emit(&"traveled", {"card": location.id})
	var script := e.script_of(location)
	if script != null:
		e.later(e.resolve_effect.bind(location, script.after_travel.bind(e, location)))
	e.trigger(&"traveled", {"card": location, "player": state.first_player})
