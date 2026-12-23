class_name TableCamera
extends Node

# Where the table is looked at from. Each player's board fills the screen
# (SeatBoard); the camera slides from one to the next (← →, the tabs at the screen
# edges, a name in the players panel) or rises to see every board at once (↑, Tab or
# scrolling down, the overview; a click on a board there, or scrolling up over it, goes
# to it). ↓ comes back to the local board.
#
# The camera rig is the Player's View node: moving it moves the camera together with
# the hand, the dragging surface and the reading copy, which all live under it. What
# belongs to no player (staging area, active location, quest, encounter deck and
# discard, the spot where a card resolves) hangs from `band`, which follows the camera
# sideways, so it is always in front of whoever looks.

const SLIDE_DURATION := 0.35
# A trackpad scrolls in many small steps that go on after the fingers leave it: this
# much moves the camera, once, until the steps turn around or stop for PAN_PAUSE_MS.
# A new swipe often starts before the last one's momentum ends, with no pause between
const PAN_THRESHOLD := 1.5
const PAN_PAUSE_MS := 150
# How far the hand sinks below the screen's edge in the overview, in the rig's units:
# far enough for its shadow on the table to leave the screen too
const HAND_DROP := 80.0
# In the overview the encounter band moves up to the empty top of the boards, clear of
# the engaged enemies. Its cards lie mostly right of its origin, so it also moves left,
# to the middle of the row: between two boards, not on one player's
const OVERVIEW_BAND_SHIFT := Vector2(-11, -14)
# The part of the table the overview shows (z, the boards from top to bottom), and the
# room around the row of boards
const OVERVIEW_DEPTH := Vector2(-36, 36)
const OVERVIEW_MARGIN := 1.04

var scenario: Scenario
var band: Node3D
var focus := 0
var overview := false

var _view: Node3D
var _view_base: Vector3
var _view_rotation: Vector3
# Where the camera sits in the rig
var _camera_in_view: Vector3
# Where the band is, in x and z, from its place in front of the camera
var _band_shift := Vector2.ZERO
var _hand_base: Vector3
var _tween: Tween
var _panned := 0.0
var _pan_spent := false
var _last_pan_ms := 0

var seat_count: int:
	get: return scenario.engine.state.players.size() if scenario.engine != null and scenario.engine.state != null else 1

func _init(owner: Scenario) -> void:
	scenario = owner
	name = "TableCamera"

func setup(encounter_band: Node3D):
	band = encounter_band
	_view = scenario.player.get_node("View")
	_view_base = _view.position
	_view_rotation = _view.rotation
	_hand_base = scenario.player.cards_container.position
	_camera_in_view = scenario.player.camera.position
	focus = Scenario.local_player

func _process(_delta):
	if band != null and _view != null:
		band.position = Vector3(_view.position.x - _view_base.x + _band_shift.x, 0, _band_shift.y)

# ---------------------------------------------------------------- Moving

func go_to(seat: int):
	seat = clampi(seat, 0, seat_count - 1)
	if seat == focus and not overview:
		return
	focus = seat
	overview = false
	_slide(_view_base + Vector3(SeatBoard.offset_of(seat), 0, 0), _view_rotation, _hand_base)

func go_home():
	go_to(Scenario.local_player)

func step(direction: int):
	if overview:
		go_to(focus)
	else:
		go_to(focus + direction)

func toggle_overview():
	if overview:
		go_to(focus)
	else:
		show_overview()

# Every board at once, seen from straight above, high enough for the row of boards
# to fit the screen. The hand sinks out of the way
func show_overview():
	if seat_count < 2 or overview:
		return
	overview = true
	var first := SeatBoard.offset_of(0) - SeatBoard.SEAT_SPACING * 0.5
	var last := SeatBoard.offset_of(seat_count - 1) + SeatBoard.SEAT_SPACING * 0.5
	var camera := scenario.player.camera
	var size := scenario.get_viewport().get_visible_rect().size
	var half_height := tan(deg_to_rad(camera.fov * 0.5))
	var half_width := half_height * size.x / size.y
	var height := maxf((last - first) * 0.5 / half_width, (OVERVIEW_DEPTH.y - OVERVIEW_DEPTH.x) * 0.5 / half_height) * OVERVIEW_MARGIN
	var over := Vector3((first + last) * 0.5, height, (OVERVIEW_DEPTH.x + OVERVIEW_DEPTH.y) * 0.5)
	# With the rig level, the camera looks straight down from its place in the rig
	_slide(over - _camera_in_view, Vector3.ZERO, _hand_base + Vector3(0, 0, HAND_DROP), OVERVIEW_BAND_SHIFT)

func _slide(to: Vector3, rotation: Vector3, hand_to: Vector3, band_shift := Vector2.ZERO):
	if _tween:
		_tween.kill()
	if Card.instant_moves:
		_view.position = to
		_view.rotation = rotation
		scenario.player.cards_container.position = hand_to
		_band_shift = band_shift
	else:
		_tween = create_tween().set_parallel().set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_tween.tween_property(_view, "position", to, SLIDE_DURATION)
		_tween.tween_property(_view, "rotation", rotation, SLIDE_DURATION)
		_tween.tween_property(scenario.player.cards_container, "position", hand_to, SLIDE_DURATION)
		_tween.tween_property(self, "_band_shift", band_shift, SLIDE_DURATION)
	scenario.view.refresh_seat_tabs()

# A decision of the local player opened: show it, unless the cards it asks about are on
# the board in view already (the encounter band is always in view)
func follow_decision(decision: Decision):
	if decision == null or (not overview and focus == Scenario.local_player):
		return
	if not overview and decision.type == Decision.Type.SELECT_CARDS:
		var here := decision.options.filter(func(card_id: int): return scenario.view.seat_of(card_id) in [focus, -1])
		if not here.is_empty():
			return
	go_home()

# ---------------------------------------------------------------- Input

func _unhandled_key_input(event: InputEvent):
	var key := event as InputEventKey
	if not key.pressed or key.echo or ScenarioUI.viewing_pile or key.is_command_or_control_pressed():
		return
	match key.keycode:
		KEY_LEFT:
			step(-1)
		KEY_RIGHT:
			step(1)
		KEY_UP:
			show_overview()
		KEY_TAB:
			toggle_overview()
		KEY_DOWN:
			go_home()
		_:
			return
	get_viewport().set_input_as_handled()

func _unhandled_input(event: InputEvent):
	if ScenarioUI.viewing_pile or scenario.ui.picker_panel.visible:
		return
	var pan := event as InputEventPanGesture
	if pan != null:
		_pan(pan)
		return
	var click := event as InputEventMouseButton
	if click == null or not click.pressed:
		return
	match click.button_index:
		MOUSE_BUTTON_WHEEL_DOWN:
			_scroll(1, click.position)
		MOUSE_BUTTON_WHEEL_UP:
			_scroll(-1, click.position)
		MOUSE_BUTTON_LEFT:
			# In the overview, a click on the table (a card's click is the card's)
			if overview and not _card_at(click.position):
				_go_to_board_at(click.position)
				get_viewport().set_input_as_handled()

# Down rises to the overview, up comes down to the board under the mouse
func _scroll(direction: int, screen_position: Vector2):
	if direction > 0:
		show_overview()
	elif overview:
		_go_to_board_at(screen_position)

func _pan(pan: InputEventPanGesture):
	var now := Time.get_ticks_msec()
	if now - _last_pan_ms > PAN_PAUSE_MS or pan.delta.y * _panned < 0.0:
		_panned = 0.0
		_pan_spent = false
	_last_pan_ms = now
	_panned += pan.delta.y
	if not _pan_spent and absf(_panned) >= PAN_THRESHOLD:
		_pan_spent = true
		_scroll(1 if _panned > 0.0 else -1, pan.position)

func _card_at(screen_position: Vector2) -> bool:
	var camera := scenario.player.camera
	var from := camera.project_ray_origin(screen_position)
	var query := PhysicsRayQueryParameters3D.create(from, from + camera.project_ray_normal(screen_position) * 1000.0, Player.CARDS_LAYER)
	query.collide_with_areas = true
	query.collide_with_bodies = false
	return not camera.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func _go_to_board_at(screen_position: Vector2):
	var camera := scenario.player.camera
	var from := camera.project_ray_origin(screen_position)
	var direction := camera.project_ray_normal(screen_position)
	if direction.y >= 0:
		return
	var on_table := from + direction * (-from.y / direction.y)
	go_to(Scenario.local_player + roundi(on_table.x / SeatBoard.SEAT_SPACING))
