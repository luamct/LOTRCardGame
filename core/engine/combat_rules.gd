class_name CombatRules
extends RefCounted

# Combat phase: shadow cards, enemy attacks and player attacks.
#
# An attack is a Dictionary shared with card scripts:
#   "enemy": CardState, "player": int, "defender": CardState or null, "undefended": bool

var engine: GameEngine:
	get: return _engine.get_ref()
var state: GameState:
	get: return engine.state

# Where the phase is: &"shadows", &"enemy_attacks", &"player_attacks" or &"done".
# Kept in the state, like every other fact of the game, so a snapshot sees it
var step: StringName:
	get: return state.combat_step
	set(value): state.combat_step = value

# Enemies that already attacked, or were attacked by players, carry these marks in
# used_this_phase, which the end of the phase clears
const ATTACKED := "attacked"
const ATTACKED_BY_PLAYERS := "attacked_by_players"

var _engine: WeakRef

func _init(owner: GameEngine) -> void:
	_engine = weakref(owner)

# Engaged enemies of a player, highest engagement cost first
func engaged_in_order(player: int) -> Array[CardState]:
	var e := engine
	var result: Array[CardState] = state.engaged(player)
	result.sort_custom(func(a: CardState, b: CardState):
		var cost_a := e.stat(a, &"engagement_cost")
		var cost_b := e.stat(b, &"engagement_cost")
		return cost_a > cost_b or (cost_a == cost_b and a.id < b.id))
	return result

# ---------------------------------------------------------------- Shadows

func deal_shadows() -> void:
	step = &"shadows"
	for player in state.turn_order():
		for enemy in engaged_in_order(player):
			deal_shadow(enemy)

# The top encounter card goes face down under the enemy. An empty encounter deck
# deals nothing (it is only reshuffled during staging).
func deal_shadow(enemy: CardState) -> void:
	var e := engine
	var deck := state.zone(GameState.Zone.ENCOUNTER_DECK)
	if deck.is_empty():
		return
	var card := state.card(deck[0])
	card.attached_to = enemy.id
	card.face_down = true
	e.move_card(card, GameState.Zone.SHADOW)
	e.emit(&"shadow_dealt", {"card": card.id, "enemy": enemy.id})
	e.trigger(&"shadow_dealt", {"card": card, "enemy": enemy})

func discard_shadows() -> void:
	for card in state.zone_cards(GameState.Zone.SHADOW):
		engine.discard(card)

# ---------------------------------------------------------------- Enemy attacks

func enemy_attacks() -> void:
	step = &"enemy_attacks"
	engine.in_parallel(_next_enemy_attack)

func _next_enemy_attack(player: int) -> void:
	if state.players[player].eliminated:
		return
	for enemy in engaged_in_order(player):
		if not enemy.used_this_phase.has(ATTACKED):
			enemy.used_this_phase[ATTACKED] = true
			_attack(enemy, player)
			engine.later(_next_enemy_attack.bind(player))
			return

func _attack(enemy: CardState, player: int) -> void:
	var e := engine
	if e.prevents(&"attack", enemy):
		e.emit(&"attack_prevented", {"enemy": enemy.id})
		return
	var attack := {"enemy": enemy, "player": player, "defender": null, "undefended": true}
	e.emit(&"enemy_attacks", {"enemy": enemy.id, "player": player})
	var script := e.script_of(enemy)
	if script != null:
		script.when_attacks(e, enemy, attack)

	var on_defender := func(chosen: Array):
		if chosen.is_empty():
			return
		var defender: CardState = chosen[0]
		attack["defender"] = defender
		attack["undefended"] = false
		e.exhaust(defender)
		e.emit(&"defender_declared", {"enemy": enemy.id, "defender": defender.id})
		e.trigger(&"defender_declared", {"enemy": enemy, "defender": defender, "attack": attack})
	var prompt := "%s attacks (attack %d): declare a defender, or none" % [enemy.definition.name, e.stat(enemy, &"attack")]
	e.select_cards(player, &"defend", prompt, e.ready_characters(player), 0, 1, on_defender, {"enemy": enemy.id})
	e.later(_resolve_shadows.bind(attack))
	e.later(_deal_attack_damage.bind(attack))
	if script != null:
		e.later(func():
			if enemy.zone == GameState.Zone.ENGAGED:
				script.after_attacks(e, enemy, attack))

func _resolve_shadows(attack: Dictionary) -> void:
	var enemy: CardState = attack["enemy"]
	for shadow in state.shadow_cards(enemy.id):
		engine.later(_resolve_shadow.bind(shadow, attack))

func _resolve_shadow(shadow: CardState, attack: Dictionary) -> void:
	var e := engine
	if shadow.zone != GameState.Zone.SHADOW:
		return
	shadow.face_down = false
	e._sources_dirty = true
	var enemy: CardState = attack["enemy"]
	e.emit(&"shadow_revealed", {"card": shadow.id, "enemy": enemy.id})
	var script := e.script_of(shadow)
	if script == null or shadow.definition.shadow == "":
		return
	var context := {"card": shadow, "cancelled": false, "attack": attack}
	e.trigger(&"shadow", context)
	e.later(func():
		if context["cancelled"]:
			e.log("%s: shadow effect cancelled" % shadow.definition.name)
		else:
			script.shadow(e, shadow, attack))

func _deal_attack_damage(attack: Dictionary) -> void:
	var e := engine
	var enemy: CardState = attack["enemy"]
	var player: int = attack["player"]
	if enemy.zone != GameState.Zone.ENGAGED or state.players[player].eliminated:
		return
	var power := e.stat(enemy, &"attack")
	if not attack["undefended"]:
		var defender: CardState = attack["defender"]
		if defender.zone != GameState.Zone.PLAY_AREA:
			return
		var damage := maxi(power - e.stat(defender, &"defense"), 0)
		e.emit(&"attack_resolved", {"enemy": enemy.id, "target": defender.id, "damage": damage, "undefended": false})
		e.deal_damage(defender, damage)
		return
	if power <= 0:
		return
	var on_hero := func(chosen: Array):
		var hero: CardState = chosen[0]
		e.emit(&"attack_resolved", {"enemy": enemy.id, "target": hero.id, "damage": power, "undefended": true})
		e.deal_damage(hero, power)
	e.select_cards(player, &"undefended_damage", "Undefended: choose a hero to take %d damage" % power,
		state.heroes(player), 1, 1, on_hero, {"enemy": enemy.id, "damage": power})

# ---------------------------------------------------------------- Player attacks

func player_attacks() -> void:
	step = &"player_attacks"
	engine.in_parallel(_next_player_attack)
	engine.later(func(): step = &"done")

func _next_player_attack(player: int) -> void:
	var e := engine
	if state.players[player].eliminated:
		return
	var targets: Array[CardState] = []
	targets.assign(engaged_in_order(player).filter(func(c: CardState): return not c.used_this_phase.has(ATTACKED_BY_PLAYERS)))
	if targets.is_empty() or e.ready_characters(player).is_empty():
		return
	e.select_cards(player, &"attack_target", "Choose an enemy to attack, or none to end your attacks", targets, 0, 1, func(chosen: Array):
		if chosen.is_empty():
			return
		var enemy: CardState = chosen[0]
		enemy.used_this_phase[ATTACKED_BY_PLAYERS] = true
		var on_attackers := func(attackers: Array): _player_attack(enemy, attackers)
		var available := e.ready_characters(player)
		e.select_cards(player, &"attackers", "Declare attackers against %s" % enemy.definition.name,
			available, 1, available.size(), on_attackers, {"enemy": enemy.id})
		e.later(_next_player_attack.bind(player))
	)

func _player_attack(enemy: CardState, attackers: Array) -> void:
	var e := engine
	var total := 0
	for attacker: CardState in attackers:
		e.exhaust(attacker)
		total += e.stat(attacker, &"attack")
	if enemy.zone != GameState.Zone.ENGAGED:
		return
	var damage := maxi(total - e.stat(enemy, &"defense"), 0)
	e.emit(&"player_attack", {"enemy": enemy.id, "attackers": attackers.map(func(c: CardState): return c.id), "damage": damage})
	e.deal_damage(enemy, damage)
	if enemy.zone not in GameState.IN_PLAY_ZONES:
		e.trigger(&"attack_destroyed", {"enemy": enemy, "attackers": attackers, "player": attackers[0].controller})
