class_name Coach
extends Node

# Explains the game on the real table: the tutorial's lessons (TutorialLessons), in the
# guided game, and the first-time tips (FirstTips), in any solo game. It watches what the
# table shows and the decisions that open, holds the table while it talks (TableView
# stops playing events), and in the tutorial takes only the answer being taught
# (LocalController asks it). It never plays: the rules don't know it exists.
#
# What was already said is static, so undo, which reloads the scene, doesn't repeat it.
# Tasks are worked out from the decision, so they do come back.

const OPENING := "res://assets/resources/openings/tutorial.tres"
const DECK := "res://assets/resources/decks/solo_revised_core.tres"
# After the guided rounds this game is one a new player can win: a bot does, every time
const SEED := 24
const CARD_HALF := Vector2(2.5, 3.5)

# While it talks the table under it takes no mouse (ScenarioUI.table_is_covered)
static var covering := false
# Headless there is no one to read: bots and tests play the same scene
static var silent := DisplayServer.get_name() == "headless"

static var _requested := false
static var _told := {}
static var _skipped := false
# The tutorial's pages already read, to go back to, and the one on screen among them
static var _read_pages: Array[Dictionary] = []
var _at := -1

var scenario: Scenario
var bubble := CoachBubble.new()

var _lessons := TutorialLessons.all()
var _tips := FirstTips.all()
# Pages waiting to be shown, each with the "lesson" it belongs to and the "event" it is about
var _queue: Array[Dictionary] = []
var _page: Dictionary = {}
var _task: Dictionary = {}
var _decision: Decision
# What the table shows, which the engine's state may be ahead of
var _round := 0
var _phase := -1

func _init(owner: Scenario) -> void:
	scenario = owner
	name = "Coach"

func _ready() -> void:
	covering = false
	add_child(bubble)
	bubble.next_pressed.connect(next)
	bubble.back_pressed.connect(back)
	bubble.quiet_pressed.connect(_stop)

func _exit_tree() -> void:
	covering = false

# ---------------------------------------------------------------- Starting

# The next table that opens is the tutorial
static func request() -> void:
	start_over()
	_requested = true

static func start_over() -> void:
	_requested = false
	_told = {}
	_skipped = false
	_read_pages = []

# The opening of a tutorial asked for from the menu, or null
static func take_request() -> OpeningData:
	var asked := _requested
	_requested = false
	return load(OPENING) if asked else null

# The table was rebuilt from the state, with no events to follow
func catch_up() -> void:
	_round = scenario.engine.state.round_number
	_phase = scenario.engine.state.phase

func in_tutorial() -> bool:
	var setup := scenario.engine.setup
	return setup != null and setup.opening != null and not _skipped and _round <= TutorialLessons.GUIDED_ROUNDS

func _gives_tips() -> bool:
	return FirstTips.enabled and scenario.net == null and scenario.engine.state.players.size() == 1 and not in_tutorial()

func _in_use() -> Array[Lesson]:
	if silent:
		return []
	if in_tutorial():
		return _lessons
	return _tips if _gives_tips() else [] as Array[Lesson]

# ---------------------------------------------------------------- What the table tells it

# The table has just shown this event
func event_shown(event: Dictionary) -> void:
	match event["type"]:
		&"round_started":
			_round = event["round"]
		&"phase_started":
			_phase = event["phase"]
	for lesson in _in_use():
		if lesson.on.get("event", &"") == event["type"] and not _was_told(lesson) and _matches(lesson, event, event):
			_tell(lesson, event)

# The local player's decision is about to be shown
func decision_opened(decision: Decision) -> void:
	_decision = decision
	_task = {}
	for lesson in _in_use():
		if lesson.on.get("decision", &"") != decision.kind or not _matches(lesson, decision.context, decision):
			continue
		if not _was_told(lesson):
			_tell(lesson, {})
		if not lesson.task.is_empty() and (not lesson.task.has("allow") or _is_possible(lesson.task["allow"])):
			_task = lesson.task
		# The first lesson that fits is the one for this moment
		break

func decision_closed() -> void:
	_decision = null
	_task = {}
	if _page.is_empty():
		bubble.close()

func _matches(lesson: Lesson, facts: Dictionary, moment: Variant) -> bool:
	for key: String in lesson.on:
		var wanted: Variant = lesson.on[key]
		match key:
			"event", "decision":
				continue
			"round":
				if _round != wanted:
					return false
			"phase":
				if _phase != wanted:
					return false
			"card":
				if scenario.engine.state.card(facts["card"]).definition.name != wanted:
					return false
			_:
				if facts.get(key) != wanted:
					return false
	return not lesson.when.is_valid() or lesson.when.call(scenario.engine, moment)

func _was_told(lesson: Lesson) -> bool:
	return _told.has(lesson.id) if in_tutorial() else FirstTips.was_seen(lesson.id)

func _tell(lesson: Lesson, event: Dictionary) -> void:
	if in_tutorial():
		_told[lesson.id] = true
	else:
		FirstTips.mark_seen(lesson.id)
	for tip: StringName in lesson.teaches:
		FirstTips.mark_seen(tip)
	for page: Dictionary in lesson.pages:
		var said := page.duplicate()
		said["event"] = event
		_queue.append(said)

# ---------------------------------------------------------------- Talking

# Whether it has something to say first: the table waits for it
func is_talking() -> bool:
	return not _page.is_empty() or not _queue.is_empty()

# The page on screen, or {} (read by tools/tutorial_run.gd)
func page() -> Dictionary:
	return _page

func task() -> Dictionary:
	return _task

func _process(_delta: float) -> void:
	if not is_talking() and _task.is_empty():
		return
	if not _table_is_still():
		# A task's note stays where it is while cards move
		return
	if is_talking():
		if _page.is_empty():
			var page: Dictionary = _queue.pop_front()
			_at = -1
			if in_tutorial():
				_at = _read_pages.size()
				_read_pages.append(page)
			_show(page)
	elif not bubble.is_open():
		bubble.ask(_task, in_tutorial(), _can_go_back())
	var showing := _page if not _page.is_empty() else _task
	bubble.point_at(outlines_of(showing.get("targets", []), showing.get("event", {})), _obstacles(), _is_reading())

func _show(page: Dictionary) -> void:
	_page = page
	covering = true
	bubble.talk(page, _read_pages.size() - 1 - _at + _queue.size() if _at >= 0 else _queue.size(), in_tutorial(), _can_go_back())

# Next page, or back to the game after the last one
func next() -> void:
	if _page.is_empty():
		return
	if _at >= 0 and _at < _read_pages.size() - 1:
		_at += 1
		_show(_read_pages[_at])
		return
	_page = {}
	if _queue.is_empty():
		covering = false
		bubble.close()

# The page before this one or, while a task waits, the last one read. Only the reading
# goes back: the game stays where it is, and undo is what takes a play back
func back() -> void:
	if not bubble.is_open() or not _can_go_back() or _is_dragging():
		return
	_at = (_read_pages.size() if _page.is_empty() else _at) - 1
	_show(_read_pages[_at])

func _can_go_back() -> bool:
	return in_tutorial() and (_read_pages.size() > 0 if _page.is_empty() else _at > 0)

func _table_is_still() -> bool:
	return not _page.is_empty() or (scenario.view.is_still() and not _is_dragging())

func _is_dragging() -> bool:
	return scenario.player.hand_cards.any(func(card: Card): return card.state == Card.State.DRAGGING)

func _reading_viewport() -> ReadingViewport:
	return get_tree().get_first_node_in_group("reading_viewport")

# The player is reading a card or carrying one: the note gets out of the way
func _is_reading() -> bool:
	return _is_dragging() or _reading_viewport().mesh.visible

# The quiet link under the text: leave the tutorial, or no more tips
func _stop() -> void:
	if in_tutorial():
		_skipped = true
	else:
		_set_tips(false)
	_queue.clear()
	_page = {}
	_task = {}
	covering = false
	bubble.close()
	if _decision != null:
		scenario.controller.show_again()

func _set_tips(on: bool) -> void:
	FirstTips.set_enabled(on)
	scenario.ui.add_log("[color=#fc6]First-time tips %s[/color]" % ("on" if on else "off"))

# While it talks, keys only turn the page. ESC and Shift+ESC still leave, and M still mutes
func _input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key == null or key.keycode in [KEY_ESCAPE, KEY_M]:
		return
	if key.keycode == KEY_LEFT and bubble.is_open() and in_tutorial():
		get_viewport().set_input_as_handled()
		if key.pressed and not key.echo:
			back()
		return
	if not covering:
		return
	get_viewport().set_input_as_handled()
	if key.pressed and not key.echo and key.keycode in [KEY_SPACE, KEY_ENTER, KEY_KP_ENTER, KEY_RIGHT]:
		next()

func _unhandled_key_input(event: InputEvent) -> void:
	var key := event as InputEventKey
	if key.pressed and not key.echo and key.keycode == KEY_T and not key.is_command_or_control_pressed():
		_set_tips(not FirstTips.enabled)
		get_viewport().set_input_as_handled()

# ---------------------------------------------------------------- Taking only one answer

# Whether each step has one answer, the one being taught
func is_leading() -> bool:
	return not silent and in_tutorial()

# Whether it teaches something at this decision: while it leads, the table stops only there
func asks_about(decision: Decision) -> bool:
	return _in_use().any(func(lesson: Lesson):
		return lesson.on.get("decision", &"") == decision.kind and not lesson.task.is_empty() and _matches(lesson, decision.context, decision))

# The answer to a decision it leaves for later, or null
func skipped_answer(decision: Decision) -> Variant:
	if not is_leading():
		return null
	for lesson in _lessons:
		if lesson.task.has("skip") and lesson.on["decision"] == decision.kind and _matches(lesson, decision.context, decision):
			return lesson.task["skip"]
	return null

# Whether a tutorial leaves this kind of decision for later at some point
static func ever_skips(kind: StringName) -> bool:
	return TutorialLessons.all().any(func(lesson: Lesson): return lesson.task.has("skip") and lesson.on["decision"] == kind)

# Whether the player may answer this now. If not, it says why
func lets_answer(value: Variant) -> bool:
	if is_talking():
		return false
	if not _task.has("allow") or _is_answer(_task["allow"], value):
		return true
	correct(_task["why"])
	return false

# The same for one card of a choice of several
func lets_pick(card_id: int) -> bool:
	if is_talking():
		return false
	if pickable([card_id]).is_empty():
		correct(_task["why"])
		return false
	return true

# The cards, among these, that lead to the answer being taught
func pickable(card_ids: Array) -> Array:
	if not _task.has("allow"):
		return card_ids
	var allow: Dictionary = _task["allow"]
	var names: Array = allow.get("cards", [allow.get("play", allow.get("activate", ""))])
	return card_ids.filter(func(card_id: int): return _name_of(card_id) in names)

func correct(why: String) -> void:
	if not _task.is_empty() and _page.is_empty():
		bubble.correct(why)

func _is_answer(allow: Dictionary, value: Variant) -> bool:
	if allow.has("cards"):
		return value is Array and _sorted(value.map(_name_of)) == _sorted(allow["cards"])
	if allow.has("respond"):
		return value is String and allow["respond"] in value
	if not value is Dictionary:
		return false
	for kind: String in ["play", "activate"]:
		if allow.has(kind):
			return value["type"] == kind and _name_of(int(value["card"])) == allow[kind]
	return value["type"] == "pass"

# A lesson that asks for what the rules don't offer would leave the player stuck
func _is_possible(allow: Dictionary) -> bool:
	if allow.has("cards"):
		if _decision.type != Decision.Type.SELECT_CARDS:
			return false
		var offered: Array = _decision.options.map(_name_of)
		var wanted: Array = allow["cards"]
		return wanted.size() >= _decision.min_count and wanted.size() <= _decision.max_count \
			and wanted.all(func(card_name: String): return card_name in offered)
	if allow.has("respond"):
		return _decision.type == Decision.Type.CHOOSE_OPTION and _decision.options.any(func(option: String): return _is_answer(allow, option))
	if _decision.type != Decision.Type.ACTION_WINDOW:
		return false
	return allow.has("pass") or _decision.options.any(func(option: Dictionary): return _is_answer(allow, option))

func _name_of(card_id: int) -> String:
	return scenario.engine.state.card(card_id).definition.name

static func _sorted(names: Array) -> Array:
	var sorted := names.duplicate()
	sorted.sort()
	return sorted

# ---------------------------------------------------------------- Where things are on screen

# What the note should not cover: where the player answers
func _obstacles() -> Array[Rect2]:
	var rects: Array[Rect2] = []
	for panel: Control in [scenario.ui.action_panel, scenario.ui.prompt_panel, scenario.ui.picker_panel]:
		if panel.visible:
			rects.append(panel.get_global_rect())
	if not is_talking():
		for card_id in scenario.controller.selectable_cards():
			if scenario.view.cards.has(card_id):
				rects.append(CoachBubble.bounds(_card_outline(scenario.view.cards[card_id])))
	return rects

# The outlines on screen of a page's targets. A target that isn't on the table is left out
func outlines_of(targets: Array, event: Dictionary = {}) -> Array[PackedVector2Array]:
	var outlines: Array[PackedVector2Array] = []
	var view := scenario.view
	for target: String in targets:
		match target:
			"threat":
				outlines.append(CoachBubble.corners(scenario.player.threat_dial.outline()))
			"track":
				outlines.append(CoachBubble.corners(scenario.ui.phase_track.get_global_rect()))
			"action":
				if scenario.ui.action_panel.visible:
					outlines.append(CoachBubble.corners(scenario.ui.action_panel.get_global_rect()))
			"button":
				if scenario.ui.action_button.is_visible_in_tree():
					outlines.append(CoachBubble.corners(scenario.ui.action_button.get_global_rect()))
			"last_option":
				if scenario.ui.prompt_panel.is_visible_in_tree():
					outlines.append(CoachBubble.corners(scenario.ui.options_box.get_children().back().get_global_rect()))
			"encounter_deck":
				outlines.append(_pile_outline(scenario.encounter_deck))
			"deck":
				outlines.append(_pile_outline(scenario.player.deck))
			"quest":
				for node in scenario.quests_area.get_children():
					if node is Card and node.visible:
						outlines.append(_card_outline(node))
			"heroes":
				outlines.append_array(_row_outlines(scenario.player.heroes_area))
			"allies":
				outlines.append_array(_row_outlines(scenario.player.allies_area))
			"active_location":
				outlines.append_array(_row_outlines(scenario.active_location_area))
			"staging":
				outlines.append_array(_row_outlines(scenario.staging_area))
			"stack":
				var top := view.top_of_stack()
				if top != null:
					outlines.append(_card_outline(top))
			"coins":
				for hero in scenario.player.heroes_area.cards:
					outlines.append_array(_coin_outlines(hero))
			"shadows":
				for enemy in scenario.engine.state.engaged(0):
					for shadow in scenario.engine.state.shadow_cards(enemy.id):
						if view.cards.has(shadow.id):
							outlines.append(_card_outline(view.cards[shadow.id]))
			"event_card":
				if view.cards.has(event.get("card", -1)) and view.cards[event["card"]].visible:
					outlines.append(_card_outline(view.cards[event["card"]]))
			_:
				for card in _cards_named(target.trim_prefix("card:")):
					outlines.append(_card_outline(card))
	var screen := scenario.get_viewport().get_visible_rect()
	return outlines.filter(func(outline: PackedVector2Array): return CoachBubble.bounds(outline).intersects(screen))

# The cards with this name that are in play or in the hand, not those in a pile
func _cards_named(card_name: String) -> Array:
	return scenario.view.cards.values().filter(func(card: Card):
		return card.data.name == card_name and card.visible and card.zone in [Card.Zone.BATTLEFIELD, Card.Zone.HAND])

func _row_outlines(area: PlayArea) -> Array[PackedVector2Array]:
	var outlines: Array[PackedVector2Array] = []
	for card in area.cards:
		outlines.append(_card_outline(card))
	return outlines

# The part of a card that shows: the card over it, if there is one, cuts its outline
func _card_outline(card: Card) -> PackedVector2Array:
	var outline := _flat_outline(card.global_transform, CARD_HALF)
	var over := _card_over(card)
	if over == null:
		return outline
	var showing := outline
	var largest := 0.0
	for piece in Geometry2D.clip_polygons(outline, _flat_outline(over.global_transform, CARD_HALF)):
		var area := CoachBubble.bounds(piece).get_area()
		if piece.size() <= CoachBubble.MAX_POINTS and area > largest:
			largest = area
			showing = piece
	return showing

# An attachment or a shadow card is under its host, and a card of the hand under the next
func _card_over(card: Card) -> Card:
	if card.zone == Card.Zone.HAND:
		var hand := scenario.player.hand_cards
		var next := hand.find(card) + 1
		return hand[next] if next > 0 and next < hand.size() else null
	return scenario.view.cards.get(scenario.engine.state.card(card.card_id).attached_to)

# A hero's coins, as a strip of the table
func _coin_outlines(hero: Card) -> Array[PackedVector2Array]:
	var strip := AABB()
	for coin: ResourceToken in hero.get_node("ResourceComponent").resource_tokens:
		var around := AABB(coin.global_position, Vector3.ZERO).grow(ResourceToken.RADIUS)
		strip = around if strip.size == Vector3.ZERO else strip.merge(around)
	if strip.size == Vector3.ZERO:
		return []
	return [_flat_outline(Transform3D(Basis.IDENTITY, strip.get_center()), Vector2(strip.size.x, strip.size.z) * 0.5)]

# A deck, sides included
func _pile_outline(deck: Deck) -> PackedVector2Array:
	var base := _flat_outline(deck.global_transform, CARD_HALF)
	var top := _flat_outline(deck.global_transform.translated_local(Vector3(0, deck.height(), 0)), CARD_HALF)
	var around := Geometry2D.convex_hull(base + top)
	# It comes closed, with the first point again at the end
	return around.slice(0, -1)

# Of a rectangle lying in its own xz plane, as the camera shows it
func _flat_outline(at: Transform3D, half: Vector2) -> PackedVector2Array:
	var outline := PackedVector2Array()
	for corner: Vector2 in [Vector2(-1, -1), Vector2(1, -1), Vector2(1, 1), Vector2(-1, 1)]:
		outline.append(scenario.player.camera.unproject_position(at * Vector3(corner.x * half.x, 0, corner.y * half.y)))
	return outline
