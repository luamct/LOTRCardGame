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
var face_down: bool = false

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
var zone: Zone = Zone.DECK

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

func _ready():
	camera = get_viewport().get_camera_3d()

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

	base_scale = mesh.scale
	base_position = mesh.position
	base_rotation = mesh.rotation_degrees

	# A face-down card hides who it is: no enlarged view, which would show its front
	if face_down:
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
	mesh.scale = base_scale
	mesh.position = base_position
	mesh.rotation_degrees = base_rotation
	reading_viewport.hide_card()

func enter_dragging(mouse_position: Vector3, _camera: Camera3D):
	camera = _camera
	state = State.DRAGGING
	stop_motion()
	dragging_offset = mouse_position - position
	transform_at_hand = transform

	position.z += height * highlight_height_boost
	position.y += 1
	rotation_degrees.y = 0

	player.dragging(true)

func leave_dragging():
	transform = transform_at_hand
	player.dragging(false)
	state = State.REST

func _on_area_3d_input_event(_camera, _event, _world_position, _normal, _shape_idx):
	if state == State.REST and zone != Zone.HAND:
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
	if not is_mouse_hovering or not (event is InputEventMouseMotion or event is InputEventMouseButton):
		return

	if zone == Zone.BATTLEFIELD:
		if event.is_action_pressed("left_click"):
			scenario.on_card_clicked(self)
		return

	match state:
		State.DRAGGING:
			if event.is_action_released("left_click"):
				var dropped := inside_drop_area
				leave_dragging()
				if dropped:
					scenario.on_card_dropped_to_play(self)
			else:
				global_position = get_3d_mouse_position(event.position)
				inside_drop_area = (global_position.z < player.drop_to_play_marker.global_position.z)

		State.HIGHLIGHT:
			if event.is_action_pressed("left_click") and zone == Zone.HAND:
				leave_highlight()
				enter_dragging(get_3d_mouse_position(event.position), camera)

func _notification(what):
	if what == NOTIFICATION_WM_MOUSE_EXIT and state == State.DRAGGING:
		leave_dragging()

var _motion: Tween
# Set while the table is rebuilt from the state (undo): every move lands at once
static var instant_moves := false

# Tweens the card to a new spot, cancelling any move still running so an old one
# never drags the card to a stale place after it changed parent
# Cards are shown at scale 1 everywhere except the spot where a revealed treachery or a
# played event is held up while it resolves, so every move also settles the scale
func move_to(target_position: Vector3, target_rotation: Vector3, duration: float, delay: float = 0.0, target_scale: float = 1.0) -> Tween:
	stop_motion()
	if instant_moves:
		duration = 0.0
		delay = 0.0
	_motion = create_tween().set_parallel(true)
	_motion.tween_property(self, "position", target_position, duration).set_delay(delay)
	_motion.tween_property(self, "rotation_degrees", target_rotation, duration).set_delay(delay)
	_motion.tween_property(self, "scale", Vector3.ONE * target_scale, duration).set_delay(delay)
	return _motion

func stop_motion():
	if _motion != null and _motion.is_valid():
		_motion.kill()

func set_resources(amount: int):
	$ResourceComponent.set_resources(amount)

func set_exhausted(on: bool):
	exhausted = on
	create_tween().tween_property(self, "rotation_degrees:y", rest_rotation_y() - _host_rotation_y(), TWEEN_DURATION)
	if not attachments.is_empty() or not shadows.is_empty():
		_layout_under(TWEEN_DURATION)

# Attachments and shadows hang under their host node, so their rotation is relative to
# it. They keep their own exhaust, whatever the host does: undo the host's turn
func _host_rotation_y() -> float:
	return host.rest_rotation_y() if host != null else 0.0

func set_committed(on: bool):
	committed = on
	if get_parent() is PlayArea:
		get_parent().reposition_cards()

func rest_rotation_y() -> float:
	return -90.0 if exhausted else float(rotation_at_rest)

const SELECTED_COLOR := Color(0.5, 1.0, 1.0, 1.0)
const SELECTABLE_COLOR := Color(1.0, 0.85, 0.35, 0.45)

var _selected := false
var _selectable := false
var _selectable_color := SELECTABLE_COLOR

# Bright outline: chosen (committed, or picked in the current decision)
func set_selected(on: bool):
	_selected = on
	_update_highlight()

# Faint outline: can be clicked to answer the current decision
func set_selectable(on: bool, color: Color = SELECTABLE_COLOR):
	_selectable = on
	_selectable_color = color
	_update_highlight()

func _update_highlight():
	highlight_mesh.visible = _selected or _selectable
	highlight_mesh.set_instance_shader_parameter("aura_color", SELECTED_COLOR if _selected else _selectable_color)

func set_face_down(on: bool):
	face_down = on
	create_tween().tween_property(self, "rotation_degrees:z", 180.0 if on else 0.0, 0.2)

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

# Where each printed stat sits on the art, as a fraction of its width and height
const CHARACTER_STATS := {
	&"willpower": Vector2(0.16, 0.214),
	&"attack": Vector2(0.16, 0.29),
	&"defense": Vector2(0.16, 0.366),
	&"hit_points": Vector2(0.115, 0.524),
}
const STAT_SPOTS := {
	"Hero": CHARACTER_STATS,
	"Ally": CHARACTER_STATS,
	"Enemy": {
		&"engagement_cost": Vector2(0.2, 0.09),
		&"threat": Vector2(0.16, 0.204),
		&"attack": Vector2(0.16, 0.276),
		&"defense": Vector2(0.16, 0.36),
		&"hit_points": Vector2(0.18, 0.524),
	},
	"Location": {
		&"threat": Vector2(0.11, 0.144),
		&"quest_points": Vector2(0.13, 0.524),
	},
}
const STAT_UP := Color(0.13, 0.5, 0.18)
const STAT_DOWN := Color(0.62, 0.12, 0.08)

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
	draw_stat_badges(self, _stat_badges, data, modified, Vector2(width, height))

# Draws badges for the `modified` stats of a card with `data` under `holder`, which is
# laid out like a card of `size` centered on it. `badges` keeps them between calls.
# Shared by the card and its enlarged copy (ReadingViewport)
static func draw_stat_badges(holder: Node3D, badges: Dictionary, data: CardData, modified: Dictionary, size: Vector2):
	var spots: Dictionary = STAT_SPOTS.get(data.type, {})
	for stat_name in badges:
		badges[stat_name].visible = false
	for stat_name in modified:
		if not spots.has(stat_name):
			continue
		var badge: Node3D = badges.get(stat_name)
		if badge == null:
			badge = _make_token(STAT_UP, 0.4, 76)
			holder.add_child(badge)
			badges[stat_name] = badge
		var spot: Vector2 = spots[stat_name]
		badge.position = Vector3((spot.x - 0.5) * size.x, 0.05, (spot.y - 0.5) * size.y)
		badge.visible = true
		var value: int = modified[stat_name]
		badge.get_node("Label").text = str(value)
		var disc: MeshInstance3D = badge.get_child(0)
		disc.mesh.material.albedo_color = STAT_UP if value > int(data.get(stat_name)) else STAT_DOWN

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

static func _make_token(color: Color, radius: float = 0.75, font_size: int = 96) -> Node3D:
	var token := Node3D.new()
	var disc := MeshInstance3D.new()
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = radius
	cylinder.bottom_radius = radius
	cylinder.height = 0.08 * radius / 0.75
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.6
	cylinder.material = material
	disc.mesh = cylinder
	token.add_child(disc)
	var label := Label3D.new()
	label.name = "Label"
	label.font_size = font_size
	label.pixel_size = 0.01
	label.outline_size = font_size / 5
	label.modulate = Color.WHITE
	label.outline_modulate = Color(0, 0, 0, 0.8)
	label.rotation_degrees.x = -90
	label.position.y = 0.06
	token.add_child(label)
	return token

# ---------------------------------------------------------------- Cards under this one

const ATTACHMENT_OFFSET := 1.7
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
	if card.get_parent():
		card.reparent(self, true)
	else:
		add_child(card)
	card.zone = Zone.BATTLEFIELD
	card.state = State.REST

# Offsets are kept in the table's frame, not the host's, so an exhausted host turns
# alone while what is under it stays upright and in place
func _layout_under(duration: float = 0.3):
	var turn := rest_rotation_y()
	var to_host := Basis(Vector3.UP, deg_to_rad(-turn))
	for i in attachments.size():
		var card := attachments[i]
		var offset := Vector3(0, -UNDER_DEPTH * (i + 1), -ATTACHMENT_OFFSET * (i + 1))
		card.move_to(to_host * offset, Vector3(0, card.rest_rotation_y() - turn, 0), duration)
	for i in shadows.size():
		var card := shadows[i]
		var offset := SHADOW_OFFSET + SHADOW_STAGGER * i + Vector3(0, -UNDER_DEPTH * (i + 1), 0)
		card.move_to(to_host * offset, Vector3(0, 90 - turn, 180 if card.face_down else 0), duration)
