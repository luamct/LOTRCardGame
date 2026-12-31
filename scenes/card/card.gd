class_name Card
extends Node3D

# The 3D view of one CardState. It never applies rules: hovering, dragging and
# clicks are reported to the Scenario, and changes arrive from engine events.

static var card_scene_path: String = "res://scenes/card/card.tscn"

const TWEEN_DURATION = 0.1

@export var highlight_height_boost: float
@export var highlight_scale_boost: float
@export var default_card_z: float = 1
@export_flags_3d_physics var dragging_surface_layer: int

@onready var mesh: MeshInstance3D = $Mesh
@onready var width: float = 5
@onready var height: float = 7

@onready var highlight_mesh: MeshInstance3D = $HighlightMesh
@onready var reading_viewport: ReadingViewport = get_tree().get_first_node_in_group("reading_viewport")
@onready var scenario: Scenario = get_tree().get_first_node_in_group("scenario")

var card_id: int
var data: CardData
var player: Player
var camera: Camera3D
var front_material: StandardMaterial3D
var back_material: StandardMaterial3D

var base_scale: Vector3
var base_rotation: Vector3
var base_position: Vector3
var transform_at_hand: Transform3D
var rotation_at_rest: int = 0

# Cards tucked under this one: attachments stick out at the top, shadow cards at the bottom
var attachments: Array[Card] = []
var shadows: Array[Card] = []
var host: Card

var _tokens: Dictionary = {}

var dragging_offset: Vector3
var inside_drop_area: bool = false
var is_mouse_hovering: bool = false
var exhausted: bool = false
# Committed to the quest: shown by pushing the card forward in its row, never by the
# outline, which belongs to the decision being answered
var committed: bool = false
# The enemy in the attack being decided stands out of its row, toward the heroes
var fighting: bool = false
var face_down: bool = false
# A second node of a card shown elsewhere, held up while its effect resolves or while the
# player looks at it: it can be read, but clicks belong to the card itself
var is_copy: bool = false
# Held up on the stack while it resolves
var held_up: bool = false:
	set(value):
		held_up = value
		_update_shadow()

# Interaction state of the node
enum State {
	REST,
	HIGHLIGHT,
	DRAGGING,
}
var state: State = State.REST

# Where the node is shown; decides how it reacts to the mouse
enum Zone {
	DECK = 0,
	HAND = 1,
	BATTLEFIELD = 2,
	DISCARD = 3
}
var zone: Zone = Zone.DECK:
	set(value):
		zone = value
		_update_shadow()

static func create(_card_id: int, _data: CardData, _player: Player = null) -> Card:
	var card: Card = load(card_scene_path).instantiate()
	card.card_id = _card_id
	card.data = _data
	card.player = _player

	var side = "A" if _data.type == "Quest" else ""
	card.front_material = StandardMaterial3D.new()
	card.front_material.albedo_texture = _portrait(get_card_art_texture(_data, side))
	var _mesh = card.get_node("Mesh")
	_mesh.set_surface_override_material(2, card.front_material)

	# The scene's back is the player back; encounter cards dealt face down (shadows) show theirs
	if is_encounter_card(_data) and _data.type != "Quest":
		# A copy of the mesh's own back material: the back faces only render with its culling off
		var back: StandardMaterial3D = _mesh.mesh.surface_get_material(1).duplicate()
		back.albedo_texture = ENCOUNTER_BACK
		_mesh.set_surface_override_material(1, back)

	# Set back art only if its a quest card
	if _data.type == "Quest":
		card.back_material = StandardMaterial3D.new()
		card.back_material.albedo_texture = _portrait(get_card_art_texture(_data, "B"))
		card.rotation_at_rest = -90
		_mesh.set_surface_override_material(1, card.back_material)
		card.rotation_degrees.y = card.rotation_at_rest

	return card

const PLAYER_BACK := preload("res://assets/cards/player_back.webp")
const ENCOUNTER_BACK := preload("res://assets/cards/encounter_back.webp")

static func is_encounter_card(card: CardData) -> bool:
	return card.encounter_set != ""

static func get_card_art_texture(card: CardData, side: String = ""):
	return load("res://assets/cards/%s/%d%s.webp" % [card.set_, card.id, side])

static var _portrait_cache: Dictionary = {}
static var _landscape_cache: Dictionary = {}

# A side of a quest card as it reads on a flat screen: landscape. The one scan that came
# already turned (1A) is portrait, its text running upward: a quarter right levels it
static func quest_art_texture(card: CardData, side: String) -> Texture2D:
	var texture: Texture2D = get_card_art_texture(card, side)
	if texture == null or texture.get_width() >= texture.get_height():
		return texture
	if not _landscape_cache.has(texture.resource_path):
		var image := texture.get_image()
		image.decompress()
		image.rotate_90(CLOCKWISE)
		_landscape_cache[texture.resource_path] = ImageTexture.create_from_image(image)
	return _landscape_cache[texture.resource_path]

# The card mesh maps its texture upright. Quest scans are mostly landscape (one
# side came already turned): turn those a quarter left, so the card, lying at
# -90°, reads level instead of a squeezed sideways picture
static func _portrait(texture: Texture2D) -> Texture2D:
	if texture == null or texture.get_width() <= texture.get_height():
		return texture
	if not _portrait_cache.has(texture.resource_path):
		var image := texture.get_image()
		image.decompress()
		image.rotate_90(COUNTERCLOCKWISE)
		_portrait_cache[texture.resource_path] = ImageTexture.create_from_image(image)
	return _portrait_cache[texture.resource_path]

# The card mesh is 0.02 thick, centred: the outline sits just under the front face, so it
# shows over whatever lies under the card, a hand neighbour included, and never over the card
const OUTLINE_HEIGHT := 0.008

func _ready():
	camera = get_viewport().get_camera_3d()
	highlight_mesh.position.y = OUTLINE_HEIGHT
	set_process(false)
	_update_shadow()

# The hand floats well above the table: its shadow would be a dark band over the board,
# far from the cards. A card picked up from it casts one again. So would a card held up
# while it resolves, until it goes on to the table, and a copy never gets there
func _update_shadow():
	if mesh != null:
		var in_hand := zone == Zone.HAND and state != State.DRAGGING
		var off := in_hand or held_up or is_copy or _shadowless
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if off else GeometryInstance3D.SHADOW_CASTING_SETTING_ON

func casts_shadow() -> bool:
	return mesh.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

# Hand cards overlap and a neighbour's corner can stick out over the next card, so in
# the hand the Player picks the card under the mouse by column (set_hand_focus) and the
# card's own area only records whether the mouse is on it, for when it leaves the hand
var _under_mouse := false

func _on_area_3d_mouse_entered():
	_under_mouse = true
	if zone != Zone.HAND:
		is_mouse_hovering = true

func _on_area_3d_mouse_exited():
	_under_mouse = false
	if zone == Zone.HAND:
		return
	is_mouse_hovering = false
	if state == State.HIGHLIGHT:
		leave_highlight()
		state = State.REST

func set_hand_focus(on: bool):
	is_mouse_hovering = on
	if on and state == State.REST:
		enter_highlight()
	elif not on and state == State.HIGHLIGHT:
		leave_highlight()
		state = State.REST

# Once out of the hand the card's own area decides again
func drop_hand_focus():
	set_hand_focus(false)
	is_mouse_hovering = _under_mouse

func enter_highlight():
	state = State.HIGHLIGHT
	scenario.controller.card_hovered(self, true)

	base_scale = mesh.scale
	base_position = mesh.position
	base_rotation = mesh.rotation_degrees

	# A face-down card hides who it is: no enlarged view, which would show its front
	if face_down:
		return
	# Held up while it resolves, it is as big as its enlarged view
	if scenario.view.is_readable_on_stack(self):
		return
	if zone == Zone.HAND:
		reading_viewport.highlight_hand_card(self)
	elif zone == Zone.BATTLEFIELD:
		reading_viewport.show_card(self)
	elif zone == Zone.DISCARD and visible:
		reading_viewport.show_card(_top_of_pile())

# A discard pile answers hover with its top card, whichever card of the stack the mouse hit
func _top_of_pile() -> Card:
	for i in range(get_parent().get_child_count() - 1, -1, -1):
		var other := get_parent().get_child(i) as Card
		if other != null:
			return other
	return self

func leave_highlight():
	scenario.controller.card_hovered(self, false)
	mesh.scale = base_scale
	mesh.position = base_position
	mesh.rotation_degrees = base_rotation
	reading_viewport.hide_card()

func enter_dragging(mouse_position: Vector3, _camera: Camera3D):
	camera = _camera
	state = State.DRAGGING
	_update_shadow()
	stop_motion()
	dragging_offset = mouse_position - position
	transform_at_hand = transform

	position.z += height * highlight_height_boost
	position.y += 1
	rotation_degrees.y = 0
	_drag_last = global_position
	set_process(true)

	player.dragging(true)

# A card that was played stays where it was dropped, and the move to the table flies it
# from there; any other goes to its place in the hand, the one it was dragged to
func leave_dragging(played: bool = false):
	player.dragging(false)
	inside_drop_area = false
	scenario.controller.drag_over_play(self, false)
	state = State.REST
	_update_shadow()
	set_process(false)
	if played:
		rotation_degrees = Vector3.ZERO
		# Out of the hand at once, so the hand closes up and doesn't hover it while it waits
		player.remove_from_hand(self)
	else:
		player.settle_in_hand(self)

# While dragged, the card leans into its motion, its leading edge dipping
var _drag_last: Vector3
const DRAG_TILT := 1.2
const DRAG_MAX_TILT := 16.0

func _process(delta: float):
	if delta <= 0.0:
		return
	if state == State.DRAGGING:
		var velocity := (global_position - _drag_last) / delta
		_drag_last = global_position
		var tilt := Vector3(
			clampf(velocity.z * DRAG_TILT, -DRAG_MAX_TILT, DRAG_MAX_TILT), 0,
			clampf(-velocity.x * DRAG_TILT, -DRAG_MAX_TILT, DRAG_MAX_TILT))
		rotation_degrees = rotation_degrees.lerp(tilt, 1.0 - exp(-14.0 * delta))
		return
	if not _follow:
		set_process(false)
		return
	# Small steps keep the spring stable when a frame runs long
	var steps := ceili(delta / FOLLOW_STEP)
	for i in steps:
		_spring(delta / steps)
	var done := position.distance_to(_follow_position) < 0.002 and _velocity.length() < 0.02 \
		and (rotation_degrees - _follow_rotation).length() < 0.05 and _spin.length() < 0.1 \
		and absf(scale.x - 1.0) < 0.001 and absf(_grow) < 0.01
	if done:
		position = _follow_position
		rotation_degrees = _follow_rotation
		scale = Vector3.ONE
		_follow = false
		set_process(false)

# Hand cards follow their slot with a critically damped spring. Each card that arrives
# or leaves moves every slot, and a tween restarted on each change would set off from
# rest every time, making the hand stutter; the spring just bends its course
var _follow := false
var _follow_position: Vector3
var _follow_rotation: Vector3
var _velocity := Vector3.ZERO
var _spin := Vector3.ZERO
var _grow := 0.0
const FOLLOW_STIFFNESS := 170.0
const FOLLOW_STEP := 1.0 / 120.0

func follow(target_position: Vector3, target_rotation: Vector3):
	if _motion != null and _motion.is_valid():
		_motion.kill()
	_follow_position = target_position
	_follow_rotation = target_rotation
	if instant_moves:
		position = target_position
		rotation_degrees = target_rotation
		scale = Vector3.ONE
		_follow = false
		return
	_follow = true
	set_process(true)

func _spring(step: float):
	var damping := 2.0 * sqrt(FOLLOW_STIFFNESS)
	_velocity += ((_follow_position - position) * FOLLOW_STIFFNESS - _velocity * damping) * step
	position += _velocity * step
	_spin += ((_follow_rotation - rotation_degrees) * FOLLOW_STIFFNESS - _spin * damping) * step
	rotation_degrees += _spin * step
	_grow += ((1.0 - scale.x) * FOLLOW_STIFFNESS - _grow * damping) * step
	scale = Vector3.ONE * (scale.x + _grow * step)

func is_moving() -> bool:
	return _follow or (_motion != null and _motion.is_running())

# The physics picking still reaches the card under a pile or the tutorial laid over the
# table, and would bring back the enlarged view that the click on the pile just closed
func _on_area_3d_input_event(_camera, _event, _world_position, _normal, _shape_idx):
	if state == State.REST and zone != Zone.HAND and not ScenarioUI.table_is_covered():
		enter_highlight()

func get_3d_mouse_position(screen_position: Vector2) -> Vector3:
	var ray_from = camera.project_ray_origin(screen_position)
	var ray_direction = camera.project_ray_normal(screen_position)
	var query = PhysicsRayQueryParameters3D.create(
		ray_from,
		ray_from + 100 * ray_direction,
		dragging_surface_layer
	)
	query.collide_with_areas = true
	var result = get_world_3d().direct_space_state.intersect_ray(query)
	return result.get("position", Vector3.ZERO)

func _input(event: InputEvent):
	if ScenarioUI.table_is_covered():
		return
	if not is_mouse_hovering or not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return

	if zone == Zone.DISCARD:
		if event.is_action_pressed("left_click"):
			scenario.on_pile_clicked(self)
		return

	if zone == Zone.BATTLEFIELD:
		if event.is_action_pressed("left_click") and not is_copy:
			scenario.on_card_clicked(self)
		return

	match state:
		State.DRAGGING:
			if event.is_action_released("left_click"):
				leave_dragging(inside_drop_area and scenario.on_card_dropped_to_play(self))
			elif event is InputEventMouseButton:
				if event.pressed and event.button_index == MOUSE_BUTTON_RIGHT and inside_drop_area:
					scenario.controller.cycle_payment()
			else:
				global_position = get_3d_mouse_position(event.position)
				var over: bool = global_position.z < player.drop_to_play_marker.global_position.z
				if over != inside_drop_area:
					inside_drop_area = over
					scenario.controller.drag_over_play(self, over)
				player.drag_through_hand(self, event.position, over)

		State.HIGHLIGHT:
			if event.is_action_pressed("left_click") and zone == Zone.HAND:
				# A card the current decision asks for is chosen by the click; any other is dragged
				if scenario.takes_click(self):
					scenario.on_card_clicked(self)
					return
				leave_highlight()
				enter_dragging(get_3d_mouse_position(event.position), camera)

func _notification(what):
	if what == NOTIFICATION_WM_MOUSE_EXIT and state == State.DRAGGING:
		leave_dragging()
	elif what == NOTIFICATION_TRANSFORM_CHANGED:
		_sync_under_root()

var _motion: Tween
# Set while the table is rebuilt from the state (undo): every move lands at once
static var instant_moves := false

# Tweens the card to a new spot, cancelling any move still running so an old one
# never drags the card to a stale place after it changed parent
# Cards are shown at scale 1 everywhere except the spot where a revealed treachery or a
# played event is held up while it resolves, so every move also settles the scale
# Short moves (a row making room, the hand closing up) ease out; long ones (deck to hand,
# hand to table, table to discard) fly: the card lifts off in an arc, grows a little on
# the way and settles where it lands, as cards do in digital card games
func move_to(target_position: Vector3, target_rotation: Vector3, duration: float, delay: float = 0.0, target_scale: float = 1.0) -> Tween:
	stop_motion()
	_rest_position = target_position
	if instant_moves:
		duration = 0.0
		delay = 0.0
	_motion = create_tween().set_parallel(true)
	var distance := position.distance_to(target_position)
	if duration == 0.0 or distance < FLIGHT_DISTANCE:
		_motion.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
		_motion.tween_property(self, "position", target_position, duration).set_delay(delay)
		_motion.tween_property(self, "rotation_degrees", target_rotation, duration).set_delay(delay)
		_motion.tween_property(self, "scale", Vector3.ONE * target_scale, duration).set_delay(delay)
		return _motion
	var from_position := position
	var from_rotation := rotation_degrees
	var from_scale := scale.x
	var arc := minf(distance * FLIGHT_ARC, FLIGHT_MAX_ARC)
	_motion.tween_method(func(t: float):
		var lift := sin(PI * t)
		position = from_position.lerp(target_position, t) + Vector3.UP * arc * lift
		rotation_degrees = from_rotation.lerp(target_rotation, t)
		scale = Vector3.ONE * lerpf(from_scale, target_scale, t) * (1.0 + FLIGHT_GROWTH * lift)
	, 0.0, 1.0, maxf(duration, FLIGHT_DURATION)).set_delay(delay).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN_OUT)
	return _motion

# Between the hand and the deck the card also turns over, and other cards are close by:
# the ones drawn just before it, the hand under its path, the pile. Its position, height
# and turn each keep their own pace, so that it never cuts through any of them: a drawn
# card is lifted over the hand first, turns over in the clear, and only then comes down
# on the last one drawn. `eye` is the camera, in the same space as the card: the path is
# straight on the screen, however fast the card rises toward it
func fly_to_hand(target_position: Vector3, eye: Vector3, duration: float) -> Tween:
	var tween := _fly(func(t: float, from: Transform3D, from_rotation: Vector3):
		var lift := sin(PI * t)
		var height := lerpf(from.origin.y, target_position.y, smoothstep(0.0, DRAW_RISE_END, t)) + DRAW_ARC * lift
		position = _on_screen_path(from.origin, target_position, eye, _ease_in_out(t), height)
		rotation_degrees = from_rotation.lerp(Vector3.ZERO, smoothstep(DRAW_TURN.x, DRAW_TURN.y, t))
		scale = Vector3.ONE * lerpf(from.basis.get_scale().x, 1.0, t) * (1.0 + FLIGHT_GROWTH * lift)
	, duration)
	# So high up, its shadow would sweep over the hand as a dark band
	_shadowless = true
	_update_shadow()
	tween.tween_callback(func():
		_shadowless = false
		_update_shadow()
	).set_delay(duration)
	return tween

# The way back, for a mulligan: the card slides out from under its neighbours, turns over
# and lands. `target` is a Callable because the pile grows while the card flies
func fly_to_deck(target: Callable, target_rotation: Vector3, eye: Vector3, duration: float) -> Tween:
	return _fly(func(t: float, from: Transform3D, from_rotation: Vector3):
		var landing: Vector3 = target.call()
		var along := _ease_in_out(t)
		position = _on_screen_path(from.origin, landing, eye, along, lerpf(from.origin.y, landing.y, along))
		rotation_degrees = from_rotation.lerp(target_rotation, smoothstep(RETURN_TURN.x, RETURN_TURN.y, t))
		scale = Vector3.ONE * lerpf(from.basis.get_scale().x, 1.0, t)
	, duration)

# From the discard pile beside the deck, with the whole pile, for it to be shuffled. The
# cards are one block that turns over: each keeps its `pile_height` along the block's own
# up. Turning each where it is would put them all through one another halfway, on their
# sides. The block is lifted as far as its edge hangs down, and to the deck's top before
# it is over the deck. It doesn't grow on the way: the cards would get thicker than the
# room between them
func fly_with_pile(target: Callable, pile_height: float, target_rotation: Vector3, duration: float) -> Tween:
	return _fly(func(t: float, from: Transform3D, from_rotation: Vector3):
		var base := from.origin - from.basis.y.normalized() * pile_height
		var landing: Vector3 = target.call()
		var along := _ease_in_out(t)
		var bottom := base.lerp(landing, along)
		bottom.y = lerpf(base.y, landing.y, smoothstep(0.0, PILE_RISE_END, along))
		rotation_degrees = from_rotation.lerp(target_rotation, along)
		scale = Vector3.ONE * lerpf(from.basis.get_scale().x, 1.0, t)
		var up := basis.y.normalized()
		bottom.y += sqrt(maxf(1.0 - up.y * up.y, 0.0)) * width * 0.5
		position = bottom + up * pile_height
	, duration)

var _shadowless := false

func _fly(pose: Callable, duration: float) -> Tween:
	stop_motion()
	var from := transform
	var from_rotation := rotation_degrees
	_motion = create_tween().set_parallel(true)
	_motion.tween_method(pose.bind(from, from_rotation), 0.0, 1.0, 0.0 if instant_moves else duration)
	return _motion

static func _ease_in_out(t: float) -> float:
	return 4.0 * t * t * t if t < 0.5 else 1.0 - pow(2.0 - 2.0 * t, 3.0) * 0.5

# The point `along` the straight line between two points as the eye sees them, at `height`
static func _on_screen_path(from: Vector3, to: Vector3, eye: Vector3, along: float, height: float) -> Vector3:
	var start := (from - eye) / (eye.y - from.y)
	var end := (to - eye) / (eye.y - to.y)
	var point := eye + start.lerp(end, along) * (eye.y - height)
	point.y = height
	return point

# Parts of the flight, 0 to 1: when a drawn card is above the hand, and when each one
# turns over. The arc is taller than half a card's width, which is how far the edge of a
# card standing on its side hangs down
const DRAW_RISE_END := 0.35
const DRAW_ARC := 2.8
const DRAW_TURN := Vector2(0.26, 0.68)
const PILE_RISE_END := 0.35
const RETURN_TURN := Vector2(0.25, 0.65)

const FLIGHT_DISTANCE := 4.0
const FLIGHT_DURATION := 0.42
# Height of the arc per unit flown, and its cap
const FLIGHT_ARC := 0.12
const FLIGHT_MAX_ARC := 2.5
const FLIGHT_GROWTH := 0.08

# Where the last move left the card, or is taking it
var _rest_position: Vector3

# Strikes the card at `target`: draws back, hits its edge and goes back to its place.
# Returns how long until it hits
func lunge(target: Vector3, delay: float = 0.0) -> float:
	if instant_moves:
		return 0.0
	stop_motion()
	create_tween().tween_property(self, "rotation_degrees:y", rest_rotation_y(), TWEEN_DURATION)
	var way: Vector3 = get_parent().to_local(target) - _rest_position
	way.y = 0.0
	var reach := way.normalized() * maxf(way.length() - LUNGE_CONTACT, LUNGE_MIN)
	_motion = create_tween()
	_motion.tween_interval(delay)
	_motion.tween_property(self, "position", _rest_position - way.normalized() * LUNGE_WINDUP + Vector3.UP * LUNGE_LIFT, LUNGE_DRAW) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_motion.tween_property(self, "position", _rest_position + reach + Vector3.UP * LUNGE_LIFT, LUNGE_STRIKE) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_motion.tween_property(self, "position", _rest_position, LUNGE_RETURN) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_motion.parallel().tween_property(self, "scale", Vector3.ONE, LUNGE_RETURN)
	return delay + LUNGE_DRAW + LUNGE_STRIKE

# How far from the target's center the attacker stops, and the least it moves
const LUNGE_CONTACT := 4.0
const LUNGE_MIN := 1.5
const LUNGE_WINDUP := 0.8
const LUNGE_LIFT := 1.2
const LUNGE_DRAW := 0.16
const LUNGE_STRIKE := 0.14
const LUNGE_RETURN := 0.35

# A number (or word) that rises from the card and fades. It belongs to the table, so it
# stays when the card is destroyed and leaves
func pop_text(text: String, color: Color):
	var label := Label3D.new()
	label.text = text
	label.font_size = 200
	label.outline_size = 44
	label.pixel_size = 0.012
	label.modulate = color
	label.outline_modulate = Color(0.05, 0.03, 0.02)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.no_depth_test = true
	label.render_priority = 20
	label.outline_render_priority = 19
	scenario.add_child(label)
	label.global_position = global_position + Vector3.UP * 0.8
	label.scale = Vector3.ONE * 0.4
	var tween := label.create_tween()
	tween.tween_property(label, "scale", Vector3.ONE, 0.16).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_interval(0.45)
	tween.tween_property(label, "position", label.position + Vector3(0, 0.5, -1.5), 0.4).set_trans(Tween.TRANS_SINE)
	tween.parallel().tween_property(label, "modulate:a", 0.0, 0.4)
	tween.parallel().tween_property(label, "outline_modulate:a", 0.0, 0.4)
	tween.tween_callback(label.queue_free)

# The whole card, lying face up, with its glow and whatever is written on it. Its back
# goes at once: once the card is see-through, it would show over the front
func fade_out(duration: float) -> Tween:
	var unseen := StandardMaterial3D.new()
	unseen.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	unseen.albedo_color = Color.TRANSPARENT
	unseen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mesh.set_surface_override_material(1, unseen)
	var tween := create_tween().set_parallel(true)
	for part in find_children("*", "GeometryInstance3D", true, false):
		tween.tween_property(part, "transparency", 1.0, duration)
	return tween

func stop_motion():
	if _motion != null and _motion.is_valid():
		_motion.kill()
	if _shadowless:
		# Taken out of the flight, to the table
		_shadowless = false
		_update_shadow()
	_follow = false
	_velocity = Vector3.ZERO
	_spin = Vector3.ZERO
	_grow = 0.0

func set_resources(amount: int):
	$ResourceComponent.set_resources(amount)

# The coins sit at the card's place in its row, which the row gives here
func anchor_coins(place: Vector3, duration: float):
	$ResourceComponent.anchor_to(place, duration)

func set_exhausted(on: bool):
	exhausted = on
	create_tween().tween_property(self, "rotation_degrees:y", rest_rotation_y(), TWEEN_DURATION)

func set_committed(on: bool):
	committed = on
	if get_parent() is PlayArea:
		get_parent().reposition_cards()

func set_fighting(on: bool):
	fighting = on
	if get_parent() is PlayArea:
		get_parent().reposition_cards()

func rest_rotation_y() -> float:
	return -90.0 if exhausted else float(rotation_at_rest)

const SELECTED_COLOR := Color(0.46, 0.98, 0.99, 1.0)
const SELECTABLE_COLOR := Color(1.0, 0.85, 0.35, 0.45)

var _selected := false
var _selectable := false
var _selectable_color := SELECTABLE_COLOR

# The glow (highlight.gdshader): full and steady for a chosen card, fainter and
# breathing for one that can be clicked
const SELECTED_INTENSITY := 1.0
const SELECTABLE_INTENSITY := 0.6

# Bright glow: picked in the current decision
func set_selected(on: bool):
	_selected = on
	_update_highlight()

# Faint glow: can be clicked to answer the current decision
func set_selectable(on: bool, color: Color = SELECTABLE_COLOR):
	_selectable = on
	_selectable_color = color
	_update_highlight()

func _update_highlight():
	highlight_mesh.visible = _selected or _selectable
	var color := SELECTED_COLOR if _selected else Color(_selectable_color, 1.0)
	highlight_mesh.set_instance_shader_parameter("aura_color", color)
	highlight_mesh.set_instance_shader_parameter("intensity", SELECTED_INTENSITY if _selected else SELECTABLE_INTENSITY)
	highlight_mesh.set_instance_shader_parameter("seed", fmod(card_id * 0.618, 1.0))
	if reading_viewport != null:
		reading_viewport.show_glow(self)

# Turning over lifts the card clear of what lies on it (a shadow is tucked under its
# enemy), grows it a little, flips it over its long side and lays it back down.
# Returns how long it takes
func set_face_down(on: bool) -> float:
	face_down = on
	stop_motion()
	var target_z := 180.0 if on else 0.0
	if instant_moves:
		rotation_degrees.z = target_z
		return 0.0
	var rest := position
	_motion = create_tween()
	_motion.tween_property(self, "position:y", rest.y + FLIP_LIFT, FLIP_RISE).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_motion.parallel().tween_property(self, "scale", Vector3.ONE * FLIP_GROWTH, FLIP_RISE).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	_motion.tween_property(self, "rotation_degrees:z", target_z, FLIP_TURN).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_motion.tween_property(self, "position:y", rest.y, FLIP_LAND).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_motion.parallel().tween_property(self, "scale", Vector3.ONE, FLIP_LAND).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	return FLIP_RISE + FLIP_TURN + FLIP_LAND

const FLIP_LIFT := 1.5
const FLIP_GROWTH := 1.15
const FLIP_RISE := 0.15
const FLIP_TURN := 0.3
const FLIP_LAND := 0.15

# The face the player can see: the back while the card is face down
func get_texture() -> Texture2D:
	if face_down:
		return ENCOUNTER_BACK if is_encounter_card(data) else PLAYER_BACK
	return front_material.albedo_texture

func show_side_b(instant: bool = false):
	if back_material == null:
		return
	if instant:
		front_material.albedo_texture = back_material.albedo_texture
		return
	var tween := create_tween()
	tween.tween_property(mesh, "scale:x", 0.0, 0.15)
	tween.tween_callback(func(): front_material.albedo_texture = back_material.albedo_texture)
	tween.tween_property(mesh, "scale:x", 0.5, 0.15)

# ---------------------------------------------------------------- Tokens

const TOKEN_COLORS := {
	&"damage": Color(0.75, 0.1, 0.08),
	&"progress": Color(0.85, 0.65, 0.15),
}
const TOKEN_POSITIONS := {
	&"damage": Vector3(-1.3, 0.12, -0.6),
	&"progress": Vector3(1.3, 0.12, -0.6),
}

func set_damage(amount: int):
	_set_token(&"damage", amount)

func set_progress(amount: int):
	_set_token(&"progress", amount)

# The number a token shows, 0 when hidden (read by the table audit)
func token_value(kind: StringName) -> int:
	var token: Node3D = _tokens.get(kind)
	return int(token.get_node("Label").text) if token != null and token.visible else 0

func resource_count() -> int:
	return $ResourceComponent.resource_tokens.size()

# ---------------------------------------------------------------- Modified stats

# Where each printed stat sits on the art, measured on several scans (they shift by
# about 1% from card to card): center as a fraction of the art's width and height,
# the size of the patch that covers the printed number (in card units), and the
# background behind it (light scroll or dark medallion)
const LIGHT := 0
const DARK := 1
const CHARACTER_STATS := {
	&"willpower": [Vector2(0.161, 0.209), Vector2(0.24, 0.33), LIGHT],
	&"attack": [Vector2(0.163, 0.286), Vector2(0.24, 0.33), LIGHT],
	&"defense": [Vector2(0.163, 0.364), Vector2(0.24, 0.33), LIGHT],
	&"hit_points": [Vector2(0.193, 0.526), Vector2(0.44, 0.52), DARK],
}
const STAT_SPOTS := {
	"Hero": CHARACTER_STATS,
	"Ally": CHARACTER_STATS,
	"Enemy": {
		&"engagement_cost": [Vector2(0.184, 0.084), Vector2(0.5, 0.36), DARK],
		&"threat": [Vector2(0.152, 0.206), Vector2(0.24, 0.33), LIGHT],
		&"attack": [Vector2(0.152, 0.284), Vector2(0.24, 0.33), LIGHT],
		&"defense": [Vector2(0.154, 0.361), Vector2(0.24, 0.33), LIGHT],
		&"hit_points": [Vector2(0.187, 0.518), Vector2(0.44, 0.52), DARK],
	},
	"Location": {
		&"threat": [Vector2(0.134, 0.149), Vector2(0.24, 0.33), LIGHT],
		&"quest_points": [Vector2(0.142, 0.527), Vector2(0.36, 0.42), DARK],
	},
}
# The color behind a printed number is sampled from the art around it. These are
# for when the art can't be read (headless runs)
const BACKGROUNDS := {
	"Hero": Color(0.87, 0.81, 0.66), "Ally": Color(0.87, 0.81, 0.66),
	"Enemy": Color(0.81, 0.8, 0.77), "Location": Color(0.84, 0.84, 0.82),
}
const MEDALLION := Color(0.13, 0.11, 0.1)
# The number's color: [higher, lower], for a light and a dark background
const STAT_COLORS := [
	[Color(0.0, 0.6, 0.12), Color(0.88, 0.04, 0.02)],
	[Color(0.35, 0.95, 0.3), Color(1.0, 0.3, 0.22)],
]
# On the table the printed numbers are too small to read: the new ones are drawn
# this much bigger there, and at the printed size on the enlarged copy
const TABLE_DIGIT_SCALE := 1.45
const STAT_FONT := preload("res://assets/fonts/EBGaramond-VariableFont_wght.ttf")

static var _stat_font: FontVariation
static var _soft_disc: GradientTexture2D
static var _background_cache: Dictionary = {}

var _stat_badges: Dictionary = {}

# The stats a card of this type shows on its art
static func shown_stats(type: String) -> Array:
	return STAT_SPOTS.get(type, {}).keys()

# Shows each stat whose value differs from the printed one over the printed number:
# green when higher, red when lower. `values` has the current value of every shown stat
func set_stats(values: Dictionary):
	var modified := {}
	for stat_name in shown_stats(data.type):
		if values.has(stat_name) and values[stat_name] != data.get(stat_name):
			modified[stat_name] = values[stat_name]
	draw_stat_badges(self, _stat_badges, data, modified, Vector2(width, height), front_material, TABLE_DIGIT_SCALE)

# Draws badges for the `modified` stats of a card with `data` under `holder`, which is
# laid out like a card of `size` centered on it. `badges` keeps them between calls.
# The patches take the shine of `art`, the material the art is drawn with, so they
# catch the light like the paper around them. Shared by the card and its enlarged
# copy (ReadingViewport). `digit_scale` sizes the numbers against the printed ones
static func draw_stat_badges(holder: Node3D, badges: Dictionary, data: CardData, modified: Dictionary, size: Vector2, art: StandardMaterial3D, digit_scale: float = 1.0):
	var spots: Dictionary = STAT_SPOTS.get(data.type, {})
	for stat_name in badges:
		badges[stat_name].visible = false
	for stat_name in modified:
		if not spots.has(stat_name):
			continue
		var spot: Array = spots[stat_name]
		var badge: Node3D = badges.get(stat_name)
		if badge == null:
			badge = _make_stat_badge(art)
			holder.add_child(badge)
			badges[stat_name] = badge
		# The enlarged copy reuses its badges from card to card: fit each one again
		var patch: MeshInstance3D = badge.get_child(0)
		var patch_size: Vector2 = spot[1] * lerpf(1.0, digit_scale, 0.6)
		patch.mesh.size = patch_size
		patch.mesh.material.albedo_color = _background_at(data, spot, size)
		var center: Vector2 = spot[0]
		badge.position = Vector3((center.x - 0.5) * size.x, 0.0, (center.y - 0.5) * size.y)
		badge.visible = true
		var value: int = modified[stat_name]
		var label: Label3D = badge.get_node("Label")
		label.text = str(value)
		label.font_size = int(spot[1].y * 205 * digit_scale)
		# The line box has room for descenders below the digits: lift them to the center
		label.position.z = -patch_size.y * 0.04
		label.modulate = STAT_COLORS[spot[2]][0 if value > int(data.get(stat_name)) else 1]

# The art's color around a printed number: points on a ring just outside it, skipping
# the right side where the stat's icon is. The median per channel, so a point that
# lands on ink or on the scroll's edge doesn't tint the patch
static func _background_at(data: CardData, spot: Array, card_size: Vector2) -> Color:
	var key := "%s/%d %s" % [data.set_, data.id, spot[0]]
	if _background_cache.has(key):
		return _background_cache[key]
	var color: Color = MEDALLION if spot[2] == DARK else BACKGROUNDS[data.type]
	var texture: Texture2D = get_card_art_texture(data)
	var image := texture.get_image() if texture != null else null
	if image != null and not image.is_empty():
		if image.is_compressed():
			image.decompress()
		var center := Vector2(spot[0]) * Vector2(image.get_size())
		var reach := Vector2(spot[1]) / card_size * Vector2(image.get_size()) * 0.48
		var channels := [[], [], []]
		for step in 16:
			var direction := Vector2.from_angle(TAU * step / 16.0)
			if direction.x > 0.4:
				continue
			var pixel := Vector2i(center + direction * reach)
			if Rect2i(Vector2i.ZERO, image.get_size()).has_point(pixel):
				var sample := image.get_pixelv(pixel)
				channels[0].append(sample.r)
				channels[1].append(sample.g)
				channels[2].append(sample.b)
		if not channels[0].is_empty():
			for channel in channels:
				channel.sort()
			var middle: int = channels[0].size() / 2
			color = Color(channels[0][middle], channels[1][middle], channels[2][middle])
	_background_cache[key] = color
	return color

# A patch with soft edges that paints over the printed number in the color around it,
# and the new number on it, about the printed size. draw_stat_badges fits both
static func _make_stat_badge(art: StandardMaterial3D) -> Node3D:
	if _soft_disc == null:
		var gradient := Gradient.new()
		gradient.offsets = PackedFloat32Array([0.0, 0.72, 1.0])
		gradient.colors = PackedColorArray([Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)])
		_soft_disc = GradientTexture2D.new()
		_soft_disc.gradient = gradient
		_soft_disc.fill = GradientTexture2D.FILL_RADIAL
		_soft_disc.fill_from = Vector2(0.5, 0.5)
		_soft_disc.fill_to = Vector2(1.0, 0.5)
		_soft_disc.width = 128
		_soft_disc.height = 128
		_stat_font = FontVariation.new()
		_stat_font.base_font = STAT_FONT
		var text_server := TextServerManager.get_primary_interface()
		_stat_font.variation_opentype = {text_server.name_to_tag("wght"): 700}
		# Lining figures, like the printed ones: Garamond's default old-style 3, 4, 5, 7
		# and 9 drop below the line
		_stat_font.opentype_features = {text_server.name_to_tag("lnum"): 1}
	var badge := Node3D.new()
	var patch := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	var material := StandardMaterial3D.new()
	material.albedo_texture = _soft_disc
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if art != null:
		material.roughness = art.roughness
		material.metallic_specular = art.metallic_specular
	plane.material = material
	patch.mesh = plane
	patch.position.y = 0.02
	badge.add_child(patch)
	var label := Label3D.new()
	label.name = "Label"
	label.font = _stat_font
	label.pixel_size = 0.004
	label.outline_size = 0
	label.rotation_degrees.x = -90
	label.position.y = 0.025
	# Both are transparent, drawn by distance: seen at a slant the patch could come last
	label.render_priority = 1
	badge.add_child(label)
	return badge

# The stats shown as modified, by name (read by the table audit)
func shown_modified_stats() -> Dictionary:
	var shown := {}
	for stat_name in _stat_badges:
		var badge: Node3D = _stat_badges[stat_name]
		if badge.visible:
			shown[stat_name] = int(badge.get_node("Label").text)
	return shown

# Back to a plain card when it leaves play: no tokens, marks or turn
func leave_play():
	clear_tokens()
	set_stats({})
	set_selected(false)
	committed = false
	exhausted = false
	face_down = false

func clear_tokens():
	for kind in _tokens.keys():
		_set_token(kind, 0)
	set_resources(0)

# A flat disc with a number, counter-rotated so it reads upright on quest cards
func _set_token(kind: StringName, amount: int):
	var token: Node3D = _tokens.get(kind)
	if amount <= 0:
		if token != null:
			token.visible = false
		return
	if token == null:
		token = _make_token(TOKEN_COLORS[kind])
		token.position = TOKEN_POSITIONS[kind]
		if rotation_at_rest != 0:
			token.position = token.position.rotated(Vector3.UP, deg_to_rad(-rotation_at_rest))
			token.rotation_degrees.y = -rotation_at_rest
		add_child(token)
		_tokens[kind] = token
	token.visible = true
	token.get_node("Label").text = str(amount)

static func _make_token(color: Color) -> Node3D:
	var token := Node3D.new()
	var disc := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = 0.75
	cylinder.bottom_radius = 0.75
	cylinder.height = 0.08
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	cylinder.material = material
	disc.mesh = cylinder
	token.add_child(disc)
	var label := Label3D.new()
	label.name = "Label"
	label.font_size = 96
	label.pixel_size = 0.01
	label.outline_size = 18
	label.modulate = Color.WHITE
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.rotation_degrees.x = -90
	label.position.y = 0.06
	token.add_child(label)
	return token

# ---------------------------------------------------------------- Cards under this one

# Each attachment peeks out as far up as to the right of the one above it: the top of
# its title bar and a sliver of its right edge show
const ATTACHMENT_OFFSET := Vector3(0.55, 0, -0.55)
# Shadows lie sideways, flush with the enemy's left edge and showing on its right.
# Sticking out at the bottom they would cover the hero attachments that peek up
# from the row below
const SHADOW_OFFSET := Vector3(1.0, 0, 0)
const SHADOW_STAGGER := Vector3(0, 0, 0.6)
const UNDER_DEPTH := 0.03

func add_attachment(card: Card):
	card.host = self
	attachments.append(card)
	_tuck(card)
	_layout_under()

func add_shadow(card: Card):
	card.host = self
	shadows.append(card)
	_tuck(card)
	_layout_under()

func remove_from_host():
	if host == null:
		return
	host.attachments.erase(self)
	host.shadows.erase(self)
	host._layout_under()
	host = null

func _tuck(card: Card):
	var root := _under()
	if card.get_parent():
		card.reparent(root, true)
	else:
		root.add_child(card)
	card.zone = Zone.BATTLEFIELD
	card.state = State.REST

# Attachments and shadows hang from a node that follows the host's position and size but
# not its turn: an exhausted host turns alone, and what is under it, which has its own
# exhaust, stays upright and in place, with nothing to undo while the host turns
var _under_root: Node3D

func _under() -> Node3D:
	if _under_root == null:
		_under_root = Node3D.new()
		_under_root.name = "Under"
		_under_root.top_level = true
		add_child(_under_root)
		set_notify_transform(true)
		_sync_under_root()
	return _under_root

func _sync_under_root():
	if _under_root == null or not is_inside_tree():
		return
	var parent := get_parent() as Node3D
	var frame := parent.global_basis if parent != null else Basis.IDENTITY
	_under_root.global_transform = Transform3D(frame * Basis.from_scale(scale), global_position)

func _layout_under(duration: float = 0.3):
	for i in attachments.size():
		var card := attachments[i]
		var offset := ATTACHMENT_OFFSET * (i + 1) + Vector3(0, -UNDER_DEPTH * (i + 1), 0)
		card.move_to(offset, Vector3(0, card.rest_rotation_y(), 0), duration)
	for i in shadows.size():
		var card := shadows[i]
		var offset := SHADOW_OFFSET + SHADOW_STAGGER * i + Vector3(0, -UNDER_DEPTH * (i + 1), 0)
		card.move_to(offset, Vector3(0, 90, 180 if card.face_down else 0), duration)
