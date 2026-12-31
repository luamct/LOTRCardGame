class_name LocalController
extends RefCounted

# The local player's side of the conversation with the engine: turns each decision
# into UI (outlined cards on the table, the picker, option buttons) and the player's
# clicks and drags into answers. A network player would be another controller.

var scenario: Scenario

var engine: GameEngine:
	get: return scenario.engine
var ui: ScenarioUI:
	get: return scenario.ui
var cards: Dictionary:
	get: return scenario.view.cards

# The moments a table stops for its player to act: planning, after the staging step
# (before the quest resolves) and once shadows are dealt (before the enemies attack).
# Every other chance to act is passed by the table, unless full control is on
const STOPS: Array[StringName] = [&"planning", &"after_staging", &"after_shadows"]

# Kept through scene reloads (undo, network games), like a setting
static var full_control := false

var _decision: Decision
var _shown_version := -1
var _selected: Array[int] = []
var _selectable: Array[int] = []
# Shift+Space: the table passes everything until this phase of this round ends
var _passing_until: Array = []

func _init(owner: Scenario) -> void:
	scenario = owner

# Shows what the game waits on: the local player's own decision, or who it waits
# for. Several players decide at once in parallel steps, so this is called after
# every answer; a decision already shown stays as it is, with the cards picked so far
func show_current():
	if engine.state.game_over:
		return
	var mine := engine.pending_for(Scenario.local_player)
	# Answered already, and the answer is on its way: a refusal shows it again
	if scenario.net != null and scenario.net.is_awaiting(mine):
		return
	scenario.view.show_offered(offered_card(mine), mine != null and mine.kind == &"attach_target")
	if mine != null:
		if mine != _decision or mine.version != _shown_version:
			show_decision(mine)
		return
	var open := engine.pendings()
	if not open.is_empty():
		_show_waiting(open)

# The card this decision is about, which the table holds up while it is open: the one being
# attached, or the response whose target is being chosen. -1 when there is none, as when
# the question is whether to respond at all: what is held up then is what the player would
# respond to, and the cards that can do it glow where they are
static func offered_card(decision: Decision) -> int:
	if decision == null or decision.kind == &"response":
		return -1
	if decision.kind == &"attach_target":
		return decision.context.get("card", -1)
	# A response the table turns down by itself is not shown at all
	if decision.automatic is Array and decision.automatic.is_empty() and takes_by_itself(decision):
		return -1
	var responders: Array = decision.context.get("responders", [])
	return responders[0] if responders.size() == 1 else -1

# The answer that uses each card able to respond, by card id. `options` are "Pass" and then
# one per responder, in the same order. Copies of a card in the hand share one option
static func responses(decision: Decision, state: GameState) -> Dictionary:
	var answers := {}
	if decision == null or decision.kind != &"response":
		return answers
	var responders: Array = decision.context["responders"]
	for i in responders.size():
		var card := state.card(responders[i])
		answers[card.id] = decision.options[i + 1]
		if card.zone == GameState.Zone.HAND:
			for other in state.zone_cards(GameState.Zone.HAND, card.controller):
				if other.definition == card.definition:
					answers[other.id] = decision.options[i + 1]
	return answers

func show_decision(decision: Decision):
	if decision == null or engine.state.game_over:
		return
	if decision.player != Scenario.local_player:
		_show_waiting([decision])
		return
	# The same decision again, with options another player's answer changed: the cards
	# picked so far stay picked if they still can be
	var kept: Array = _selected.filter(func(card_id: int): return card_id in decision.options) if decision == _decision else []
	clear_prompt()
	# A response that only helps needs no click
	if takes_by_itself(decision):
		answer(decision.automatic, true)
		return
	# The tutorial leaves this for later
	var skipped: Variant = scenario.coach.skipped_answer(decision)
	if skipped != null:
		answer(skipped, true)
		return
	# Nothing to do but pass, or a moment the player lets pass: answer right away
	if decision.type == Decision.Type.ACTION_WINDOW and (decision.options.size() == 1 or _lets_pass(decision)):
		answer({"type": "pass"}, true)
		return
	scenario.coach.decision_opened(decision)
	ui.offer_cancel(engine.cancel_point(Scenario.local_player) >= 0)
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			_ask_on_table(decision, "PASS")
		Decision.Type.SELECT_CARDS:
			# Cards on the table or in the hand are chosen where they are; the picker is
			# for those that are not shown (deck, discard pile, encounter deck)
			if decision.options.all(_is_shown):
				_ask_on_table(decision, _main_button_text(decision))
				for card_id: int in kept:
					_selected.append(card_id)
					cards[card_id].set_selected(true)
				if decision.kind == &"commit":
					ui.set_questing_threat(engine.staging_threat())
					ui.set_willpower(engine.committed_willpower())
			else:
				_decision = decision
				_show_picker(decision)
		Decision.Type.CHOOSE_OPTION:
			if decision.kind == &"response":
				_ask_on_table(decision, "PASS")
			else:
				_decision = decision
				ui.show_options(decision.prompt, decision.options, func(option: String): answer(option), decision.kind)
		Decision.Type.CHOOSE_PLAYER:
			_decision = decision
			var labels := player_labels(decision.options, scenario.player_names(), Scenario.local_player)
			ui.show_options(decision.prompt, labels, func(label: String): answer(decision.options[labels.find(label)]), decision.kind)
	_show_fight(decision)
	_shown_version = decision.version
	scenario.view.table_camera.follow_decision(decision)
	scenario.view.refresh_seat_tabs()

# Whether the table answers with the decision's `automatic` option instead of asking
static func takes_by_itself(decision: Decision) -> bool:
	return decision.automatic != null and not full_control

# One button per player, in the order of `options`, the local one marked
static func player_labels(options: Array, names: Array, local: int) -> Array[String]:
	var labels: Array[String] = []
	for index: int in options:
		var label: String = names[index] if index < names.size() else "Player %d" % (index + 1)
		if index == local:
			label += " (you)"
		if label in labels:
			label += " #%d" % (index + 1)
		labels.append(label)
	return labels

# The decision on screen now, if any, and the cards that answer it
func shown_decision() -> Decision:
	return _decision

# Shows the open decision again from scratch, when what the player may do changed
func show_again():
	_shown_version = -1
	scenario.view.show_current_decision()

func selectable_cards() -> Array[int]:
	return _selectable

func _lets_pass(decision: Decision) -> bool:
	if scenario.coach.is_leading():
		return not scenario.coach.asks_about(decision)
	if _passing_until == [engine.state.round_number, engine.state.phase]:
		return true
	return not full_control and decision.context.get("step", &"") not in STOPS

func toggle_full_control():
	if scenario.coach.is_leading():
		return
	full_control = not full_control
	ui.show_full_control(full_control)
	ui.add_log("[color=#fc6]Full control %s[/color]" % ("on: the table stops at every chance to act" if full_control
		else "off: the table stops only in planning, before the quest resolves and before enemies attack"))

# Shift+Space: passes this window and every other until the phase ends
func pass_phase():
	if scenario.coach.is_leading():
		return
	_passing_until = [engine.state.round_number, engine.state.phase]
	if _decision != null and _decision.type == Decision.Type.ACTION_WINDOW:
		answer({"type": "pass"})

# The main button (PASS / CONFIRM / NONE), or its shortcut
func press_main_button(from_shortcut: bool = false):
	if _decision == null:
		return
	match _decision.type:
		Decision.Type.ACTION_WINDOW:
			answer({"type": "pass"})
		Decision.Type.SELECT_CARDS:
			if from_shortcut and _selected.size() < _decision.min_count:
				return
			answer(_selected.duplicate())
		Decision.Type.CHOOSE_OPTION:
			if _decision.kind == &"response":
				answer(_decision.options[0])

# ESC: takes back the card whose choice is open, declines a response that asks for one, or
# closes the question of which ability to use. False when there is nothing to cancel
func cancel() -> bool:
	if engine.cancel_point(Scenario.local_player) >= 0:
		scenario.cancel_play()
		return true
	if _decision == null:
		return false
	if _decision.type == Decision.Type.ACTION_WINDOW and ui.prompt_panel.visible:
		ui.hide_options()
		return true
	if _decision.kind != &"response" and _decision.context.has("responders"):
		var nothing: Variant = [] if _decision.type == Decision.Type.SELECT_CARDS else Decision.DECLINE
		if _decision.normalize(nothing) != null:
			answer(nothing)
			return true
	return false

# Whether a click on this card answers the decision, instead of starting a drag
func takes_click(card: Card) -> bool:
	return _decision != null and (_decision.type == Decision.Type.SELECT_CARDS and card.card_id in _decision.options \
		or responses(_decision, engine.state).has(card.card_id))

# Whether the click answered the open decision (or asked which ability): if not, the
# table may use it to show something
func card_clicked(card: Card) -> bool:
	if _decision == null:
		return false
	match _decision.type:
		Decision.Type.CHOOSE_OPTION:
			var uses := responses(_decision, engine.state)
			if uses.has(card.card_id):
				answer(uses[card.card_id])
				return true
		Decision.Type.SELECT_CARDS:
			if card.card_id not in _decision.options:
				return false
			# A choice of one card is answered by the click: undo takes back a wrong one.
			# Only choices of several cards wait for CONFIRM
			if _decision.max_count == 1:
				answer([card.card_id])
				return true
			if not scenario.coach.lets_pick(card.card_id):
				return true
			if card.card_id in _selected:
				_selected.erase(card.card_id)
			else:
				_selected.append(card.card_id)
			card.set_selected(card.card_id in _selected)
			_show_outcome()
			scenario.interaction_button.text = "CONFIRM" if not _selected.is_empty() or _decision.min_count > 0 else "NONE"
			if _decision.kind == &"commit":
				var willpower := engine.committed_willpower()
				for card_id in _selected:
					willpower += engine.stat(engine.state.card(card_id), &"willpower")
				ui.set_willpower(willpower)
			return true
		Decision.Type.ACTION_WINDOW:
			var actions := _decision.options.filter(func(option: Dictionary):
				return option["type"] == "activate" and option["card"] == card.card_id)
			if actions.size() == 1:
				answer(actions[0])
				return true
			elif actions.size() > 1:
				var names: Array = actions.map(func(option: Dictionary): return option["action"])
				names.append("Cancel")
				ui.show_options("%s: which ability?" % card.data.name, names, func(choice: String):
					for option: Dictionary in actions:
						if option["action"] == choice:
							answer(option))
				return true
	return false

func card_dropped_to_play(card: Card) -> bool:
	if _decision == null or _decision.type != Decision.Type.ACTION_WINDOW:
		_refuse("Cards are played when you may take an action: answer the question first")
		return false
	var option := {"type": "play", "card": card.card_id}
	if option in _decision.options:
		var payment := _payment_for(card)
		var spent := _coins_for(payment)
		if not payment.is_empty():
			option["payment"] = payment
		for coin in spent:
			coin.spending = true
		if answer(option):
			return true
		for coin in spent:
			coin.spending = false
		return false
	var why := engine.play_blocker(_decision.player, engine.state.card(card.card_id))
	_refuse(why if why != "" else "%s can't be played now" % card.data.name)
	return false

func _refuse(why: String):
	ui.warn_action(why)
	scenario.coach.correct(why)

# `auto` marks an answer the table gave by itself, which undo skips
# `player` answers for another seat at this table (tools/table_audit.gd)
func answer(value: Variant, auto: bool = false, player: int = Scenario.local_player) -> bool:
	# In the tutorial only the answer being taught is taken
	if not auto and player == Scenario.local_player and not scenario.coach.lets_answer(value):
		# Its panel closed with the click: open it again
		if _decision != null and not ui.action_panel.visible:
			show_decision(_decision)
		return false
	# Answers the table gives by itself don't count: the player hasn't acted yet
	if not auto:
		scenario.view.release_peek()
	clear_prompt()
	var error := scenario.submit(player, value, auto)
	if error != "":
		push_warning(error)
		ui.add_log("[color=#e66]%s[/color]" % error)
		show_current()
		return false
	scenario.save_game()
	return true

# Other players are deciding: say who and what, with no button
func _show_waiting(open: Array):
	clear_prompt()
	var names := scenario.player_names()
	var who: Array = open.map(func(decision: Decision):
		return names[decision.player] if decision.player < names.size() else "Player %d" % (decision.player + 1))
	var text := "Waiting for %s: %s" % [who[0], open[0].prompt] if open.size() == 1 else "Waiting for %s" % " and ".join(who)
	ui.show_action(text, open[0].kind, "")
	ui.action_tag.text = "WAITING"

# The outline only ever shows the decision being answered, so it all goes with it
func clear_prompt():
	scenario.coach.decision_closed()
	for card_id in _selectable:
		cards[card_id].set_selectable(false)
	_selectable.clear()
	for card_id in _selected:
		if cards.has(card_id):
			cards[card_id].set_selected(false)
	_selected.clear()
	_decision = null
	_shown_version = -1
	_leave_fight()
	ui.offer_cancel(false)
	ui.hide_options()
	ui.hide_picker()
	scenario.view.refresh_seat_tabs()
	_picked.clear()
	_payments.clear()
	_paying_card = null
	_show_coins()
	ui.hide_action()

# ---------------------------------------------------------------- Combat

# While the player decides something about an attack, the enemy in it steps forward and
# the banner says how it would end: with the defender under the mouse, or with the
# attackers picked so far
var _hovered := -1
var _fighting: Card

func card_hovered(card: Card, on: bool):
	if on:
		_hovered = card.card_id
	elif _hovered == card.card_id:
		_hovered = -1
	_show_outcome()

func _show_fight(decision: Decision):
	var enemy: Card = cards.get(decision.context.get("enemy", -1))
	if enemy == null:
		return
	_fighting = enemy
	enemy.set_fighting(true)
	_show_outcome()

func _leave_fight():
	if _fighting != null and is_instance_valid(_fighting):
		_fighting.set_fighting(false)
	_fighting = null
	ui.show_outcome("")

func _show_outcome():
	if _fighting == null or _decision == null:
		return
	var enemy := engine.state.card(_fighting.card_id)
	var hovered: Array = [engine.state.card(_hovered)] if _hovered in _decision.options else []
	var picked: Array = _selected.map(func(card_id: int): return engine.state.card(card_id))
	match _decision.kind:
		&"defend":
			var defenders := picked if not picked.is_empty() else hovered
			var shadowed := not engine.state.shadow_cards(enemy.id).is_empty()
			ui.show_outcome(defense_text(engine.combat.preview_defense(enemy, defenders), defenders, shadowed))
		&"attackers":
			ui.show_outcome(attack_text(engine.combat.preview_attack(enemy, picked)))
		&"undefended_damage", &"defender_damage":
			if hovered.is_empty():
				ui.show_outcome("")
				return
			var left: int = engine.stat(hovered[0], &"hit_points") - hovered[0].damage
			var damage: int = _decision.context["damage"]
			ui.show_outcome(_taken(damage, left))

const GOOD := "#8fd88a"
const BAD := "#ff8a7a"
const EVEN := "#e8c26a"

static func defense_text(outcome: Dictionary, defenders: Array, shadowed: bool) -> String:
	var shadow := " + shadow" if shadowed else ""
	if defenders.is_empty():
		return "Undefended: [color=%s]%d%s[/color]" % [BAD, outcome["damage"], shadow]
	var text := "%d%s vs defense %d\n" % [outcome["attack"], shadow, outcome["defense"]]
	if outcome.has("left"):
		return text + _taken(outcome["damage"], outcome["left"])
	return text + "[color=%s]%d to one defender[/color]" % [BAD if outcome["damage"] > 0 else GOOD, outcome["damage"]]

static func attack_text(outcome: Dictionary) -> String:
	if outcome["attack"] == 0:
		return "%d attack destroys it" % (outcome["defense"] + outcome["left"])
	var color := GOOD if outcome["destroyed"] else (BAD if outcome["damage"] == 0 else EVEN)
	var end := "Destroyed" if outcome["destroyed"] else "%d of %d damage" % [outcome["damage"], outcome["left"]]
	return "%d vs defense %d\n[color=%s]%s[/color]" % [outcome["attack"], outcome["defense"], color, end]

static func _taken(damage: int, left: int) -> String:
	if damage <= 0:
		return "[color=%s]No damage[/color]" % GOOD
	if damage >= left:
		return "[color=%s]Takes %d, destroyed[/color]" % [BAD, damage]
	return "[color=%s]Takes %d, %d left[/color]" % [EVEN, damage, left - damage]

# ---------------------------------------------------------------- Paying

# While a card is dragged over the table, the coins its payment would spend rise with an
# outline, the best payment first; a right click shows the next. Coins the player clicked
# beforehand are picked: every payment spends them. As in digital card games, picking
# is how to pay exactly the way one wants
var _picked: Array = []
var _payments: Array[Dictionary] = []
var _payment_index := 0
var _paying_card: Card
const PICKED_COLOR := Color(0.5, 1.0, 1.0)
const PAYING_COLOR := Color(1.0, 1.0, 1.0)

func coin_clicked(coin: ResourceToken) -> bool:
	if _decision == null or _decision.type != Decision.Type.ACTION_WINDOW:
		return false
	var hero := coin.get_parent().get_parent() as Card
	if hero == null or engine.state.card(hero.card_id).controller != _decision.player:
		return false
	if coin in _picked:
		_picked.erase(coin)
	else:
		_picked.append(coin)
	_show_coins()
	return true

# The dragged card came over the table (`over` true) or left it, or was let go
func drag_over_play(card: Card, over: bool):
	_paying_card = null
	_payments.clear()
	_payment_index = 0
	if over and _decision != null and _decision.type == Decision.Type.ACTION_WINDOW \
			and {"type": "play", "card": card.card_id} in _decision.options:
		_paying_card = card
		_payments = engine.payment_options(_decision.player, engine.state.card(card.card_id), _picked_amounts())
	_show_coins()

func cycle_payment():
	if _payments.size() > 1:
		_payment_index = (_payment_index + 1) % _payments.size()
		_show_coins()

func _payment_for(card: Card) -> Dictionary:
	if card != _paying_card or _payments.is_empty():
		return {}
	return _payments[_payment_index]

func _picked_amounts() -> Dictionary:
	_picked = _picked.filter(is_instance_valid)
	var amounts := {}
	for coin: ResourceToken in _picked:
		var hero_id: int = (coin.get_parent().get_parent() as Card).card_id
		amounts[hero_id] = int(amounts.get(hero_id, 0)) + 1
	return amounts

func _coins_for(payment: Dictionary) -> Array:
	var coins := []
	for hero_id in payment:
		if cards.has(hero_id):
			var holder: ResourceComponent = cards[hero_id].get_node("ResourceComponent")
			coins.append_array(holder.tokens_to_spend(payment[hero_id], _picked.filter(func(coin): return coin.get_parent() == holder)))
	return coins

func _show_coins():
	_picked = _picked.filter(is_instance_valid)
	var paying := _coins_for(_payment_for(_paying_card)) if _paying_card != null else []
	for hero in engine.state.heroes(Scenario.local_player):
		if not cards.has(hero.id):
			continue
		for coin: ResourceToken in cards[hero.id].get_node("ResourceComponent").resource_tokens:
			if coin.spending:
				continue
			var color := Color.TRANSPARENT
			if coin in _picked:
				color = PICKED_COLOR
			elif coin in paying:
				color = PAYING_COLOR
			if coin.get_meta(&"mark", Color.TRANSPARENT) != color:
				coin.set_meta(&"mark", color)
				coin.mark(color)
	if _decision == null:
		return
	if _paying_card != null and not _payments.is_empty() and not _payments[0].is_empty():
		var hint := "Pay %s" % _describe(_payments[_payment_index])
		if _payments.size() > 1:
			hint += "\nRight click: another way (%d of %d)" % [_payment_index + 1, _payments.size()]
		ui.show_hint(hint)
	else:
		ui.restore_prompt(_decision.prompt)

func _describe(payment: Dictionary) -> String:
	var parts := []
	for hero_id in payment:
		parts.append("%d from %s" % [payment[hero_id], engine.state.card(hero_id).definition.name])
	return ", ".join(parts)

# A choice of one card has nothing to confirm: only NONE, when choosing none is allowed,
# or DON'T USE when that turns down a response
static func _main_button_text(decision: Decision) -> String:
	if decision.declines_response():
		return Decision.DECLINE.to_upper()
	if decision.max_count == 1:
		return "NONE" if decision.min_count == 0 else ""
	return "CONFIRM" if decision.min_count > 0 else "NONE"

func _ask_on_table(decision: Decision, button_text: String):
	_decision = decision
	_selected.clear()
	ui.show_action(decision.prompt, decision.kind, button_text)
	var outline := Color(ScenarioUI.accent_of(decision.kind), 0.55)
	if decision.type == Decision.Type.SELECT_CARDS:
		_mark_selectable(scenario.coach.pickable(decision.options), outline)
	elif decision.kind == &"response":
		_mark_selectable(scenario.coach.pickable(responses(decision, engine.state).keys()), outline)
	else:
		var usable := {}
		for option: Dictionary in decision.options:
			if option["type"] != "pass":
				usable[option["card"]] = true
		_mark_selectable(scenario.coach.pickable(usable.keys()), outline)

# Outlines the cards that answer the decision: on the table, or in the hand
func _mark_selectable(card_ids: Array, color: Color):
	for card_id: int in card_ids:
		if _is_shown(card_id):
			cards[card_id].set_selectable(true, color)
			_selectable.append(card_id)

func _is_shown(card_id: int) -> bool:
	var card_state := engine.state.card(card_id)
	return _is_on_table(card_id) or (card_state.zone == GameState.Zone.HAND and card_state.controller == Scenario.local_player)

func _is_on_table(card_id: int) -> bool:
	var zone := engine.state.card(card_id).zone
	return zone in GameState.IN_PLAY_ZONES and zone != GameState.Zone.SHADOW

func _show_picker(decision: Decision):
	var entries := []
	for card_id: int in decision.options:
		var definition := engine.state.card(card_id).definition
		entries.append({"id": card_id, "texture": Card.get_card_art_texture(definition), "name": definition.name})
	ui.show_picker(decision.prompt, entries, decision.min_count, decision.max_count, func(selected: Array): answer(selected), decision.kind,
		Decision.DECLINE if decision.declines_response() else "Choose none")
