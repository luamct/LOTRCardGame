class_name BotPlayer
extends RefCounted

# Answers decisions with simple heuristics, so games can be played headless from
# start to end. With `randomness` > 0 that share of answers is random (but legal),
# which explores situations a careful player would avoid.

const MAX_ACTIONS_PER_WINDOW := 6
const _SON_OF_ARNOR := preload("res://cards/scripts/son_of_arnor.gd")

var engine: GameEngine
var player: int
var randomness: float
var rng := RandomNumberGenerator.new()

var _actions_in_window := 0

func _init(game_engine: GameEngine, player_index: int, random_share: float = 0.0, seed: int = 0) -> void:
	engine = game_engine
	player = player_index
	randomness = random_share
	rng.seed = seed

var state: GameState:
	get: return engine.state

func answer(decision: Decision) -> Variant:
	if randomness > 0.0 and rng.randf() < randomness:
		return random_answer(decision)
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			return _action(decision)
		Decision.Type.SELECT_CARDS:
			return _select(decision)
		Decision.Type.CHOOSE_OPTION:
			return _option(decision)
		Decision.Type.CHOOSE_PLAYER:
			return player if player in decision.options else decision.options[0]
	return null

func random_answer(decision: Decision) -> Variant:
	match decision.type:
		Decision.Type.ACTION_WINDOW:
			if rng.randf() < 0.6 or _actions_in_window >= MAX_ACTIONS_PER_WINDOW:
				_actions_in_window = 0
				return {"type": "pass"}
			_actions_in_window += 1
			return decision.options[rng.randi_range(0, decision.options.size() - 1)]
		Decision.Type.SELECT_CARDS:
			var ids := decision.options.duplicate()
			_shuffle(ids)
			return ids.slice(0, rng.randi_range(decision.min_count, decision.max_count))
		_:
			return decision.options[rng.randi_range(0, decision.options.size() - 1)]

# ---------------------------------------------------------------- Action windows

func _action(decision: Decision) -> Dictionary:
	if _actions_in_window < MAX_ACTIONS_PER_WINDOW:
		for option: Dictionary in decision.options:
			if option["type"] != "pass" and _wants(option):
				_actions_in_window += 1
				return option
	_actions_in_window = 0
	return {"type": "pass"}

func _wants(option: Dictionary) -> bool:
	var card := state.card(option["card"])
	var phase := state.phase
	if option["type"] == "play":
		match card.definition.name:
			"The Galadhrim's Greeting":
				return state.players[player].threat >= 38
			"Will of the West":
				return state.zone(GameState.Zone.DECK, player).size() < 8
			"Sneak Attack":
				return phase == GameState.Phase.PLANNING and engine.find_in_zone("Gandalf", GameState.Zone.HAND, player) != null
			"Forest Snare":
				return true
		return true

	var committed := card.committed or (card.attached_to >= 0 and state.card(card.attached_to).committed)
	match option["action"]:
		"draw":
			return phase == GameState.Phase.COMBAT and engine.combat.step == &"done"
		"inspire":
			return phase == GameState.Phase.QUEST and engine.committed_willpower() > 0 and not _quest_resolved()
		"discard":
			return phase == GameState.Phase.QUEST and card.committed and not _quest_resolved() \
				and state.zone(GameState.Zone.HAND, player).size() > 3
		"willpower":
			return phase == GameState.Phase.QUEST and committed and not _quest_resolved() \
				and state.zone(GameState.Zone.HAND, player).size() > 4
		"resources":
			return phase == GameState.Phase.PLANNING
		"ready":
			return phase == GameState.Phase.QUEST and committed
		"heal":
			return state.all_heroes().any(func(c: CardState): return c.damage >= 2)
		"rage":
			return phase == GameState.Phase.COMBAT and engine.combat.step == &"player_attacks" \
				and not card.exhausted and not state.engaged(player).is_empty()
	return false

func _quest_resolved() -> bool:
	return engine.quest.committed_characters().is_empty()

# ---------------------------------------------------------------- Card selections

func _select(decision: Decision) -> Array:
	var cards: Array[CardState] = []
	for card_id in decision.options:
		cards.append(state.card(card_id))
	var chosen: Array[CardState] = []
	match decision.kind:
		&"commit":
			chosen = _commit(cards)
		&"travel":
			chosen = _best(cards, func(c: CardState): return engine.stat(c, &"threat"))
		&"optional_engage":
			chosen = []
		&"engage":
			chosen = _best(cards, func(c: CardState): return -engine.stat(c, &"attack") + (100 if _can_face(c) else 0))
		&"discard_condition":
			chosen = _best(cards, func(c: CardState): return 1 if c.owner < 0 else 0)
		&"engage_tie":
			chosen = _best(cards, func(c: CardState): return -engine.stat(c, &"attack"))
		&"defend":
			chosen = _defender(cards, state.card(decision.context["enemy"]))
		&"attack_target":
			chosen = _attack_target(cards)
		&"attackers":
			chosen = _attackers(cards, state.card(decision.context["enemy"]))
		&"attach_target":
			chosen = _attach_target(cards, decision.context.get("card", -1))
		&"undefended_damage", &"damage_hero", &"damage_character", &"theodred":
			chosen = _best(cards, func(c: CardState): return engine.stat(c, &"hit_points") - c.damage)
		&"exhaust", &"remove_from_quest", &"discard_attachment":
			chosen = _best(cards, func(c: CardState): return -_value(c))
		&"discard":
			chosen = _best(cards, func(c: CardState): return -_value(c))
		&"search_encounter":
			chosen = _best(cards, func(c: CardState): return 100 if c.definition.name == "Ungoliant's Spawn" else 0)
		&"search_deck", &"return_to_hand", &"sneak_attack", &"stand_and_fight":
			chosen = _best(cards, _value)
		&"heal":
			chosen = _best(cards, func(c: CardState): return c.damage)
		&"damage_enemy":
			chosen = _best(cards, func(c: CardState):
				var left := engine.stat(c, &"hit_points") - c.damage
				return 100 - left if left <= 4 else engine.stat(c, &"attack"))
		&"progress_location", &"ready_character":
			chosen = _best(cards, func(c: CardState): return engine.stat(c, &"willpower") + engine.stat(c, &"threat"))
		_:
			chosen = cards.slice(0, decision.min_count)
	if chosen.size() < decision.min_count:
		for card in cards:
			if chosen.size() >= decision.min_count:
				break
			if card not in chosen:
				chosen.append(card)
	return chosen.slice(0, decision.max_count).map(func(c: CardState): return c.id)

func _commit(cards: Array[CardState]) -> Array[CardState]:
	var threat := engine.staging_threat() + 2 * state.turn_order().size() + 1
	var candidates := cards.filter(func(c: CardState): return engine.stat(c, &"willpower") > 0)
	# Keep one ready defender for each enemy expected to attack this round
	var guards_needed := mini(_expected_attackers().size(), cards.size() - 1)
	var by_defense := cards.duplicate()
	by_defense.sort_custom(func(a: CardState, b: CardState):
		return engine.stat(a, &"defense") * 10 - engine.stat(a, &"willpower") > engine.stat(b, &"defense") * 10 - engine.stat(b, &"willpower"))
	for guard: CardState in by_defense.slice(0, guards_needed):
		candidates.erase(guard)
	candidates.sort_custom(func(a: CardState, b: CardState): return engine.stat(a, &"willpower") > engine.stat(b, &"willpower"))
	var chosen: Array[CardState] = []
	var total := 0
	for card: CardState in candidates:
		if total >= threat:
			break
		chosen.append(card)
		total += engine.stat(card, &"willpower")
	return chosen

# Enemies engaged with this player, plus those in the staging area cheap enough to engage
func _expected_attackers() -> Array[CardState]:
	var threat := state.players[player].threat
	var enemies: Array[CardState] = state.engaged(player)
	for card in state.zone_cards(GameState.Zone.STAGING_AREA):
		if card.is_type("Enemy") and engine.stat(card, &"engagement_cost") <= threat + 2:
			enemies.append(card)
	return enemies

# Assumes a shadow card may add 1 attack
func _defender(cards: Array[CardState], enemy: CardState) -> Array[CardState]:
	var power := engine.stat(enemy, &"attack") + 1
	var left := func(c: CardState) -> int: return engine.stat(c, &"hit_points") - c.damage
	var taken := func(c: CardState) -> int: return maxi(power - engine.stat(c, &"defense"), 0)
	# Best: someone who takes no damage, or survives it; allies take the hit before heroes
	var survivors := cards.filter(func(c: CardState): return left.call(c) > taken.call(c))
	if not survivors.is_empty():
		return _best(survivors, func(c: CardState):
			return -taken.call(c) * 10 + (3 if c.is_type("Ally") else 0) + left.call(c))
	# Otherwise give up the cheapest ally rather than wound a hero
	var allies := cards.filter(func(c: CardState): return c.is_type("Ally"))
	if not allies.is_empty():
		return _best(allies, func(c: CardState): return -c.definition.cost)
	# Undefended only when a hero can soak the whole attack
	var heroes_survive := state.heroes(player).any(func(c: CardState): return left.call(c) > power)
	if heroes_survive:
		return []
	return _best(cards, func(c: CardState): return left.call(c) - taken.call(c))

func _attack_target(cards: Array[CardState]) -> Array[CardState]:
	var total := 0
	for card in engine.ready_characters(player):
		total += engine.stat(card, &"attack")
	var hittable := cards.filter(func(c: CardState): return total > engine.stat(c, &"defense"))
	return _best(hittable, func(c: CardState): return -(engine.stat(c, &"hit_points") - c.damage + engine.stat(c, &"defense")))

func _attackers(cards: Array[CardState], enemy: CardState) -> Array[CardState]:
	var needed := engine.stat(enemy, &"hit_points") - enemy.damage + engine.stat(enemy, &"defense")
	var sorted := cards.duplicate()
	sorted.sort_custom(func(a: CardState, b: CardState): return engine.stat(a, &"attack") > engine.stat(b, &"attack"))
	var chosen: Array[CardState] = []
	var total := 0
	for card: CardState in sorted:
		if total >= needed:
			break
		chosen.append(card)
		total += engine.stat(card, &"attack")
	return chosen

func _attach_target(targets: Array[CardState], card_id: int) -> Array[CardState]:
	# Heroes of others only when none of its own can take the card: the attachment
	# stays with the bot, so its abilities would spend its own cards on someone else
	var cards := targets.filter(func(c: CardState): return c.controller == player)
	if cards.is_empty():
		cards = targets
	var card_name := state.card(card_id).definition.name if card_id >= 0 else ""
	match card_name:
		"Steward of Gondor":
			return _best(cards, func(c: CardState): return 10 if c.definition.sphere == "Leadership" else c.definition.willpower)
		"Forest Snare":
			return _best(cards, func(c: CardState): return engine.stat(c, &"attack"))
		"Protector of Lórien":
			return _best(cards, func(c: CardState): return engine.stat(c, &"defense") + engine.stat(c, &"willpower"))
	return _best(cards, func(c: CardState): return engine.stat(c, &"willpower") * 2 + engine.stat(c, &"defense"))

# How much a card is worth keeping, roughly
func _value(card: CardState) -> int:
	if card.definition.name == "Gandalf":
		return 50
	if card.is_character():
		return engine.stat(card, &"willpower") + engine.stat(card, &"attack") + engine.stat(card, &"defense") + card.definition.cost
	return maxi(card.definition.cost, 0)

# The card with the highest score, as a one-element array (empty when there is none)
func _best(cards: Array, score: Callable) -> Array[CardState]:
	var best: CardState = null
	var best_score := -INF
	for card: CardState in cards:
		var value: float = score.call(card)
		if best == null or value > best_score:
			best = card
			best_score = value
	var result: Array[CardState] = []
	if best != null:
		result.append(best)
	return result

# ---------------------------------------------------------------- Options

func _option(decision: Decision) -> String:
	match decision.kind:
		&"mulligan":
			return "Keep"
		&"gandalf":
			if state.players[player].threat >= 35 and "Reduce your threat by 5" in decision.options:
				return "Reduce your threat by 5"
			var killable := state.enemies_in_play().any(func(c: CardState): return engine.stat(c, &"hit_points") - c.damage <= 4)
			if killable and "Deal 4 damage to 1 enemy in play" in decision.options:
				return "Deal 4 damage to 1 enemy in play"
			return "Draw 3 cards"
		&"response":
			return _response(decision)
	return decision.options[0]

# The first response worth taking; the options after "Pass" follow the order of
# "responders" (questions with no card behind them are always accepted)
func _response(decision: Decision) -> String:
	var responders: Array = decision.context.get("responders", [])
	if responders.is_empty():
		return decision.options[1]
	for i in responders.size():
		if _wants_response(state.card(responders[i])):
			return decision.options[i + 1]
	return "Pass"

func _wants_response(card: CardState) -> bool:
	match card.definition.name:
		"Son of Arnor":
			return _SON_OF_ARNOR.targets(engine, card).any(_can_face)
		"Miner of the Iron Hills":
			# The players' own Conditions help them: only the encounter deck's are worth it
			return state.zone_cards(GameState.Zone.ATTACHED).any(func(c: CardState): return c.owner < 0)
	return true

# Whether taking on this enemy now is safe: nothing else is engaged, and someone ready
# would survive defending against it
func _can_face(enemy: CardState) -> bool:
	if not state.engaged(player).is_empty():
		return false
	var power := engine.stat(enemy, &"attack") + 1
	return engine.ready_characters(player).any(func(c: CardState):
		return engine.stat(c, &"hit_points") - c.damage > maxi(power - engine.stat(c, &"defense"), 0))

func _shuffle(values: Array) -> void:
	for i in range(values.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp: Variant = values[i]
		values[i] = values[j]
		values[j] = tmp
