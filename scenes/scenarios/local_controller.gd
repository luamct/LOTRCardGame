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

var _decision: Decision
var _selected: Array[int] = []
var _selectable: Array[int] = []

func _init(owner: Scenario) -> void:
	scenario = owner

func show_decision(decision: Decision):
	if decision == null or engine.state.game_over:
		return
	if decision.player != Scenario.local_player:
		_show_waiting(decision)
		return
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			# Nothing to do but pass: answer right away
			if decision.options.size() == 1:
				answer({"type": "pass"}, true)
				return
			_ask_on_table(decision, "PASS")
		Decision.Type.SELECT_CARDS:
			# Cards on the table or in the hand are chosen where they are; the picker is
			# for those that are not shown (deck, discard pile, encounter deck)
			if decision.options.all(_is_shown):
				_ask_on_table(decision, _main_button_text(decision))
				if decision.kind == &"commit":
					ui.set_questing_threat(engine.staging_threat())
					ui.set_willpower(engine.committed_willpower())
			else:
				_show_picker(decision)
		Decision.Type.CHOOSE_OPTION:
			ui.show_options(decision.prompt, decision.options, func(option: String): answer(option), decision.kind)
		Decision.Type.CHOOSE_PLAYER:
			answer(decision.options[0], true)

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

# Whether a click on this card answers the decision, instead of starting a drag
func takes_click(card: Card) -> bool:
	return _decision != null and _decision.type == Decision.Type.SELECT_CARDS and card.card_id in _decision.options

func card_clicked(card: Card):
	if _decision == null:
		return
	match _decision.type:
		Decision.Type.SELECT_CARDS:
			if card.card_id not in _decision.options:
				return
			# A choice of one card is answered by the click: undo takes back a wrong one.
			# Only choices of several cards wait for CONFIRM
			if _decision.max_count == 1:
				answer([card.card_id])
				return
			if card.card_id in _selected:
				_selected.erase(card.card_id)
			else:
				_selected.append(card.card_id)
			card.set_selected(card.card_id in _selected)
			scenario.interaction_button.text = "CONFIRM" if not _selected.is_empty() or _decision.min_count > 0 else "NONE"
			if _decision.kind == &"commit":
				var willpower := engine.committed_willpower()
				for card_id in _selected:
					willpower += engine.stat(engine.state.card(card_id), &"willpower")
				ui.set_willpower(willpower)
		Decision.Type.ACTION_WINDOW:
			var actions := _decision.options.filter(func(option: Dictionary):
				return option["type"] == "activate" and option["card"] == card.card_id)
			if actions.size() == 1:
				answer(actions[0])
			elif actions.size() > 1:
				var names: Array = actions.map(func(option: Dictionary): return option["action"])
				names.append("Cancel")
				ui.show_options("%s: which ability?" % card.data.name, names, func(choice: String):
					for option: Dictionary in actions:
						if option["action"] == choice:
							answer(option))

func card_dropped_to_play(card: Card) -> bool:
	if _decision == null or _decision.type != Decision.Type.ACTION_WINDOW:
		ui.warn_action("Cards are played when you may take an action: answer the question first")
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
	ui.warn_action(why if why != "" else "%s can't be played now" % card.data.name)
	return false

# `auto` marks an answer the table gave by itself, which undo skips
func answer(value: Variant, auto: bool = false) -> bool:
	var decision := engine.pending
	# Answers the table gives by itself don't count: the player hasn't acted yet
	if not auto:
		scenario.view.release_peek()
	clear_prompt()
	var error := scenario.submit(decision.player, value, auto)
	if error != "":
		push_warning(error)
		ui.add_log("[color=#e66]%s[/color]" % error)
		show_decision(engine.pending)
		return false
	scenario.save_game()
	return true

# Another player is deciding: say who and what, with no button
func _show_waiting(decision: Decision):
	clear_prompt()
	var names := scenario.player_names()
	var who: String = names[decision.player] if decision.player < names.size() else "Player %d" % (decision.player + 1)
	ui.show_action("Waiting for %s: %s" % [who, decision.prompt], decision.kind, "")
	ui.action_tag.text = "WAITING"

# The outline only ever shows the decision being answered, so it all goes with it
func clear_prompt():
	for card_id in _selectable:
		cards[card_id].set_selectable(false)
	_selectable.clear()
	for card_id in _selected:
		if cards.has(card_id):
			cards[card_id].set_selected(false)
	_selected.clear()
	_decision = null
	_picked.clear()
	_payments.clear()
	_paying_card = null
	_show_coins()
	ui.hide_action()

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

# A choice of one card has nothing to confirm: only NONE, when choosing none is allowed
static func _main_button_text(decision: Decision) -> String:
	if decision.max_count == 1:
		return "NONE" if decision.min_count == 0 else ""
	return "CONFIRM" if decision.min_count > 0 else "NONE"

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
	ui.show_picker(decision.prompt, entries, decision.min_count, decision.max_count, func(selected: Array): answer(selected), decision.kind)
