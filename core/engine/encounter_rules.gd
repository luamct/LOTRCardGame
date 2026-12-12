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

func optional_engagement() -> void:
	for player in state.turn_order():
		engine.later(_ask_optional_engagement.bind(player))

func _ask_optional_engagement(player: int) -> void:
	var e := engine
	e.select_cards(player, &"optional_engage", "You may engage 1 enemy in the staging area", staging_enemies(), 0, 1, func(chosen: Array):
		if not chosen.is_empty():
			engage(chosen[0], player)
	)

# Each player in turn engages the enemy with the highest engagement cost at or
# below their threat; repeats until a full pass engages nothing.
func engagement_checks() -> void:
	var engaged_any := false
	for player in state.turn_order():
		var enemy := _engagement_candidate(player)
		if enemy != null:
			engage(enemy, player)
			engaged_any = true
	if engaged_any and not staging_enemies().is_empty():
		engine.later(engagement_checks)

func engage(enemy: CardState, player: int) -> void:
	var e := engine
	e.move_card(enemy, GameState.Zone.ENGAGED, false, player)
	e.emit(&"enemy_engaged", {"card": enemy.id, "player": player})
	var script := e.script_of(enemy)
	if script != null:
		e.later(script.after_engaged.bind(e, enemy, player))

func _engagement_candidate(player: int) -> CardState:
	var e := engine
	var threat := state.players[player].threat
	var best: CardState = null
	var best_cost := -1
	for enemy in staging_enemies():
		var cost := e.stat(enemy, &"engagement_cost")
		if cost <= threat and cost > best_cost:
			best = enemy
			best_cost = cost
	return best
