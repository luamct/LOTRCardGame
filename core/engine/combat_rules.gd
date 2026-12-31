class_name CombatRules
extends RefCounted

# Combat phase: shadow cards, enemy attacks and player attacks.
#
# An attack is a Dictionary shared with card scripts:
#   "enemy": CardState, "player": int, "defender": CardState or null, "undefended": bool,
#   "defenders": every defender (more than one with Stand Together), "ignore_defense":
#   the defense doesn't count (Despair), "excess": damage beyond the hit points of the
#   character that took it (Hill Troll)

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
const ATTACKED_BY_PLAYERS := "attacked_by_player_%d"
# A player under Stand Together declares any number of defenders this phase
const STAND_TOGETHER := "stand_together"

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

# A shadow card dealt while an attack's shadows resolve (Massing at Night) resolves too
func deal_extra_shadow(attack: Dictionary) -> void:
	var enemy: CardState = attack["enemy"]
	var before := state.shadow_cards(enemy.id)
	deal_shadow(enemy)
	for shadow in state.shadow_cards(enemy.id):
		if shadow not in before:
			engine.later(_resolve_shadow.bind(shadow, attack))

# An enemy that attacks out of the usual order (Wolf Rider), with a shadow card of its own
func extra_attack(enemy: CardState, player: int) -> void:
	enemy.used_this_phase[ATTACKED] = true
	deal_shadow(enemy)
	engine.later(_attack.bind(enemy, player))

func discard_shadows() -> void:
	for card in state.zone_cards(GameState.Zone.SHADOW):
		engine.discard(card)

# ---------------------------------------------------------------- Enemy attacks

func enemy_attacks() -> void:
	step = &"enemy_attacks"
	engine.in_parallel(_next_enemy_attack)

# The player chooses which of their enemies attacks next. Those that cannot attack are
# not in the choice and come last, in case what holds them leaves play before that
func _next_enemy_attack(player: int) -> void:
	if state.players[player].eliminated:
		return
	var e := engine
	var waiting := engaged_in_order(player).filter(func(c: CardState): return not c.used_this_phase.has(ATTACKED))
	if waiting.is_empty():
		return
	var able := waiting.filter(func(c: CardState): return not e.prevents(&"attack", c))
	e.select_or_take(player, &"enemy_order", "Choose the enemy that attacks next", able if not able.is_empty() else [waiting[0]], 1, func(chosen: Array):
		var enemy: CardState = chosen[0]
		if enemy.zone == GameState.Zone.ENGAGED and enemy.controller == player:
			enemy.used_this_phase[ATTACKED] = true
			_attack(enemy, player)
		e.later(_next_enemy_attack.bind(player)))

func _attack(enemy: CardState, player: int) -> void:
	var e := engine
	if e.prevents(&"attack", enemy):
		e.emit(&"attack_prevented", {"enemy": enemy.id})
		return
	var attack := {"enemy": enemy, "player": player, "defender": null, "undefended": true, "defenders": []}
	e.emit(&"enemy_attacks", {"enemy": enemy.id, "player": player})
	var script := e.script_of(enemy)
	if script != null:
		e.resolve_effect(enemy, script.when_attacks.bind(e, enemy, attack))

	var on_defender := func(chosen: Array):
		if chosen.is_empty():
			return
		attack["defender"] = chosen[0]
		attack["defenders"] = chosen
		attack["undefended"] = false
		for defender: CardState in chosen:
			e.exhaust(defender)
			e.emit(&"defender_declared", {"enemy": enemy.id, "defender": defender.id})
			e.trigger(&"defender_declared", {"enemy": enemy, "defender": defender, "attack": attack})
	var many := state.players[player].used_this_phase.has(STAND_TOGETHER)
	var defenders := possible_defenders(player)
	var prompt := "%s attacks (attack %d): declare %s, or none" % [enemy.definition.name, e.stat(enemy, &"attack"), "any defenders" if many else "a defender"]
	e.select_cards(player, &"defend", prompt, defenders, 0, defenders.size() if many else 1, on_defender, {"enemy": enemy.id})
	e.later(_resolve_shadows.bind(attack))
	e.later(_deal_attack_damage.bind(attack))
	if script != null:
		e.later(func():
			if enemy.zone == GameState.Zone.ENGAGED:
				e.resolve_effect(enemy, script.after_attacks.bind(e, enemy, attack)))

# The player's ready characters that may defend, plus Sentinel characters of other players
func possible_defenders(player: int) -> Array[CardState]:
	var e := engine
	var result: Array[CardState] = []
	for other in state.turn_order():
		for character in e.ready_characters(other):
			if (other == player or character.definition.has_keyword("sentinel")) and not e.prevents(&"defend", character):
				result.append(character)
	return result

# Ready characters of the player that may attack `enemy` (or any enemy, when null): an
# enemy engaged with someone else needs Ranged, one in the staging area a character
# that attacks into it alone (Dúnhere)
func possible_attackers(player: int, enemy: CardState = null) -> Array[CardState]:
	var e := engine
	var result: Array[CardState] = []
	for character in e.ready_characters(player):
		if e.prevents(&"attack_with", character):
			continue
		if enemy == null or _may_attack(character, player, enemy):
			result.append(character)
	return result

func _may_attack(character: CardState, player: int, enemy: CardState) -> bool:
	if enemy.zone == GameState.Zone.STAGING_AREA:
		var script := engine.script_of(character)
		return script != null and script.attacks_into_staging(engine, character)
	if enemy.zone != GameState.Zone.ENGAGED:
		return false
	return enemy.controller == player or character.definition.has_keyword("ranged")

# Enemies the player may still attack this phase, with characters they have ready
func attack_targets(player: int) -> Array[CardState]:
	var result: Array[CardState] = []
	var candidates: Array[CardState] = state.enemies_in_play()
	for enemy in candidates:
		if enemy.used_this_phase.has(ATTACKED_BY_PLAYERS % player):
			continue
		if not possible_attackers(player, enemy).is_empty():
			result.append(enemy)
	var mine := engaged_in_order(player)
	result.sort_custom(func(a: CardState, b: CardState):
		var rank_a := mine.find(a) if a in mine else mine.size() + a.id
		var rank_b := mine.find(b) if b in mine else mine.size() + b.id
		return rank_a < rank_b)
	return result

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
	var effect := e.begin_effect(shadow)
	e.trigger(&"shadow", context)
	e.later(func():
		if context["cancelled"]:
			e.log("%s: shadow effect cancelled" % shadow.definition.name)
		else:
			script.shadow(e, shadow, attack))
	e.later(e.end_effect.bind(effect))

func _deal_attack_damage(attack: Dictionary) -> void:
	var e := engine
	var enemy: CardState = attack["enemy"]
	var player: int = attack["player"]
	if enemy.zone != GameState.Zone.ENGAGED or state.players[player].eliminated:
		return
	var power := e.stat(enemy, &"attack")
	if not attack["undefended"]:
		var standing: Array[CardState] = []
		for defender: CardState in attack["defenders"]:
			if defender.zone == GameState.Zone.PLAY_AREA:
				standing.append(defender)
		if standing.is_empty():
			return
		var defense := 0 if attack.get("ignore_defense", false) else total_defense(standing)
		var damage := maxi(power - defense, 0)
		var hit := func(target: CardState):
			attack["excess"] = maxi(damage - (e.stat(target, &"hit_points") - target.damage), 0)
			e.emit(&"attack_resolved", {"enemy": enemy.id, "target": target.id, "damage": damage, "undefended": false})
			e.deal_damage(target, damage)
		# A lone defender was chosen already; the last one standing of several was not
		if attack["defenders"].size() == 1 or damage == 0:
			hit.call(standing[0])
		else:
			e.select_cards(player, &"defender_damage", "Choose the defender that takes %d damage" % damage,
				standing, 1, 1, func(chosen: Array): hit.call(chosen[0]), {"enemy": enemy.id, "damage": damage})
		return
	if power <= 0:
		return
	var on_hero := func(chosen: Array):
		var hero: CardState = chosen[0]
		attack["excess"] = maxi(power - (e.stat(hero, &"hit_points") - hero.damage), 0)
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
	var targets := attack_targets(player)
	if targets.is_empty():
		return
	e.select_cards(player, &"attack_target", "Choose an enemy to attack, or none to end your attacks", targets, 0, 1, func(chosen: Array):
		if chosen.is_empty():
			return
		var enemy: CardState = chosen[0]
		enemy.used_this_phase[ATTACKED_BY_PLAYERS % player] = true
		var on_attackers := func(attackers: Array): player_attack(enemy, attackers)
		var available := possible_attackers(player, enemy)
		var alone := enemy.zone == GameState.Zone.STAGING_AREA
		e.select_cards(player, &"attackers", "Declare %s against %s" % ["the attacker" if alone else "attackers", enemy.definition.name],
			available, 1, 1 if alone else available.size(), on_attackers, {"enemy": enemy.id})
		e.later(_next_player_attack.bind(player))
	)

# The attack of these characters together against `enemy`, which some cards care about
# (Blade of Gondolin, Dúnhere)
func total_attack(enemy: CardState, attackers: Array) -> int:
	var total := 0
	state.attack_target = enemy.id
	for attacker: CardState in attackers:
		total += engine.stat(attacker, &"attack")
	state.attack_target = -1
	return total

func total_defense(defenders: Array) -> int:
	var total := 0
	for defender: CardState in defenders:
		total += engine.stat(defender, &"defense")
	return total

# What `attackers` would do to `enemy` as things stand, for the table to show before
# the player commits to it
func preview_attack(enemy: CardState, attackers: Array) -> Dictionary:
	var attack := total_attack(enemy, attackers)
	var defense := engine.stat(enemy, &"defense")
	return _outcome(enemy, attack, defense)

# What `enemy` would do to `defenders`, or undefended with none, before its shadow card
func preview_defense(enemy: CardState, defenders: Array) -> Dictionary:
	var attack := engine.stat(enemy, &"attack")
	if defenders.size() == 1:
		return _outcome(defenders[0], attack, total_defense(defenders))
	return {"attack": attack, "defense": total_defense(defenders), "damage": maxi(attack - total_defense(defenders), 0)}

# `left` is what the target has before the damage, `destroyed` whether it would not survive
func _outcome(target: CardState, attack: int, defense: int) -> Dictionary:
	var damage := maxi(attack - defense, 0)
	var left := engine.stat(target, &"hit_points") - target.damage
	return {"attack": attack, "defense": defense, "damage": damage, "left": left, "destroyed": damage >= left}

# Also used by Quick Strike, outside the player attacks step
func player_attack(enemy: CardState, attackers: Array) -> void:
	var e := engine
	for attacker: CardState in attackers:
		e.exhaust(attacker)
	var total := total_attack(enemy, attackers)
	if enemy.zone != GameState.Zone.ENGAGED and enemy.zone != GameState.Zone.STAGING_AREA:
		return
	var damage := maxi(total - e.stat(enemy, &"defense"), 0)
	e.emit(&"player_attack", {"enemy": enemy.id, "attackers": attackers.map(func(c: CardState): return c.id), "damage": damage})
	e.deal_damage(enemy, damage)
	if enemy.zone not in GameState.IN_PLAY_ZONES:
		e.trigger(&"attack_destroyed", {"enemy": enemy, "attackers": attackers, "player": attackers[0].controller})
