class_name EncounterRules
extends RefCounted

# Encounter phase: optional engagement, then engagement checks.

var engine: GameEngine:
	get: return _engine.get_ref()
var state: GameState:
	get: return engine.state

var _engine: WeakRef

func _init(owner: GameEngine) -> void:
	_engine = weakref(owner)

func staging_enemies() -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(state.zone_cards(GameState.Zone.STAGING_AREA).filter(func(c: CardState): return c.is_type("Enemy")))
	return result

# Everyone at once: an enemy someone engages leaves the others' choices
func optional_engagement() -> void:
	engine.in_parallel(_ask_optional_engagement)

func _ask_optional_engagement(player: int) -> void:
	var e := engine
	e.select_cards(player, &"optional_engage", "You may engage 1 enemy in the staging area", optional_targets(), 0, 1, func(chosen: Array):
		if not chosen.is_empty() and chosen[0].zone == GameState.Zone.STAGING_AREA:
			engage(chosen[0], player)
	, {}, optional_targets)

# Enemies a player may engage by choice (Goblin Sniper refuses while others are there)
func optional_targets() -> Array[CardState]:
	var result: Array[CardState] = []
	result.assign(staging_enemies().filter(func(c: CardState): return not engine.prevents(&"optional_engage", c)))
	return result

# Each player in turn engages the enemy with the highest engagement cost at or
# below their threat, choosing among ties; repeats until a full pass engages nothing.
func engagement_checks() -> void:
	_check_player(state.turn_order(), 0, false)

func _check_player(order: Array[int], index: int, engaged_any: bool) -> void:
	var e := engine
	if index >= order.size():
		if engaged_any and not staging_enemies().is_empty():
			e.later(engagement_checks)
		return
	var player := order[index]
	var candidates := _engagement_candidates(player)
	if candidates.is_empty():
		e.later(_check_player.bind(order, index + 1, engaged_any))
		return
	e.select_cards(player, &"engage_tie", "These enemies tie for the engagement check: choose the one that engages you",
		candidates, 1, 1, func(chosen: Array):
			engage(chosen[0], player)
			e.later(_check_player.bind(order, index + 1, true)))

func engage(enemy: CardState, player: int) -> void:
	var e := engine
	e.move_card(enemy, GameState.Zone.ENGAGED, false, player)
	e.emit(&"enemy_engaged", {"card": enemy.id, "player": player})
	var script := e.script_of(enemy)
	if script != null:
		e.later(e.resolve_effect.bind(enemy, script.after_engaged.bind(e, enemy, player)))

# The enemies tied for the highest engagement cost at or below the player's threat
func _engagement_candidates(player: int) -> Array[CardState]:
	var e := engine
	var threat := state.players[player].threat
	var best: Array[CardState] = []
	var best_cost := -1
	for enemy in staging_enemies():
		var cost := e.stat(enemy, &"engagement_cost")
		if cost > threat or cost < best_cost:
			continue
		if cost > best_cost:
			best.clear()
			best_cost = cost
		best.append(enemy)
	return best
