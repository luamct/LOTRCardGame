class_name ReadingViewport
extends Marker3D

const MAX_VIEWING_X = 8  # In both directions: -8, 8
# A card two thirds of the way to the screen's edge gets the copy at the edge of where
# copies go (the table's x of ±30, when the camera looked at x = 0)
const SCREEN_TO_BATTLEFIELD := 1.5
@export var x_position_curve: Curve

@onready var mesh: MeshInstance3D = $CardMesh/Mesh
@onready var material: StandardMaterial3D = mesh.get_active_material(2)

# The card's modified stats, drawn over the enlarged copy like on the card itself
var _badge_holder := Node3D.new()
var _badges: Dictionary = {}
# The card's selection glow, on the copy too: a plane like the card's own, in the
# badges' pose, so it grows and shrinks with the copy
var _glow := MeshInstance3D.new()
var _shown: Card

# The copy grows into place when shown and shrinks away when hidden. The mesh and its
# badges move together, as one pose: a position and a scale over the mesh's own
var _base_scale: Vector3
var _pose_tween: Tween
const GROW_DURATION := 0.14
const SHRINK_DURATION := 0.07
# Where a table card's copy starts growing from, and where any copy shrinks to
const POP_SCALE := 0.88

# The table's one light comes from the left, and a shinier copy mirrors it into the
# camera only on that side: at the model's 0.5, a card on the left was washed out by
# eight times the glare of one on the right. At 0.9 the sheen is faint and even
const ROUGHNESS := 0.9

func _ready():
	material.roughness = ROUGHNESS
	# So close to the camera, its shadow would fall on the hand and the board
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_base_scale = mesh.scale
	mesh.visible = false
	$CardMesh.add_child(_badge_holder)
	_badge_holder.visible = false
	_glow.position.y = Card.OUTLINE_HEIGHT
	_glow.visible = false
	_badge_holder.add_child(_glow)

func sample_curve(x: float):
	if x > 0: return x_position_curve.sample(x)
	else: return -x_position_curve.sample(-x)

# Left or right of the screen by where the card is seen, wherever the camera looks
func show_card(card: Card):
	var camera := get_viewport().get_camera_3d()
	var screen_x := camera.unproject_position(card.global_position).x / get_viewport().get_visible_rect().size.x
	var x_position: float = clampf((screen_x * 2.0 - 1.0) * SCREEN_TO_BATTLEFIELD, -1.0, 1.0)
	var mesh_x_position: float = sample_curve(x_position) * MAX_VIEWING_X
	var spot := Vector3(mesh_x_position, 0, -5)
	_show(card, spot, POP_SCALE, spot)

# The enlarged copy is much closer to the camera than the hand, so the card's own x would
# throw the outer cards far out: put it where the card's center is on screen instead
# It starts where the hand card is seen, at the size it is seen, so the card itself seems
# to rise out of the hand and grow
func highlight_hand_card(card: Card):
	var start = _on_facing_plane(card.global_position)
	var spot := Vector3(start.x if start != null else card.position.x, 0, 0)
	var start_scale := POP_SCALE
	if start != null:
		var edge = _on_facing_plane(card.global_transform * Vector3(card.width * 0.5, 0, 0))
		var copy_width := mesh.global_transform.basis.x.length() / _base_scale.x * card.width
		if edge != null and copy_width > 0:
			start_scale = clampf(2.0 * start.distance_to(edge) / copy_width, 0.2, 1.0)
	_show(card, spot, start_scale, start if start != null else spot)

func hide_card():
	if not mesh.visible:
		return
	var from_scale := mesh.scale.x / _base_scale.x
	var at := mesh.position
	_animate_pose(func(t: float): _set_pose(at, lerpf(from_scale, POP_SCALE, t)), SHRINK_DURATION, Tween.EASE_IN)
	_shown = null
	_pose_tween.tween_callback(func():
		mesh.visible = false
		_badge_holder.visible = false)

func _show(card: Card, spot: Vector3, start_scale: float, start: Vector3):
	mesh.visible = true
	mesh.rotation_degrees.y = card.rotation_at_rest
	material.albedo_texture = card.get_texture()
	_set_pose(start, start_scale)
	_show_badges(card)
	_shown = card
	show_glow(card)
	_animate_pose(func(t: float): _set_pose(start.lerp(spot, t), lerpf(start_scale, 1.0, t)), GROW_DURATION, Tween.EASE_OUT)

func _animate_pose(pose: Callable, duration: float, easing: Tween.EaseType):
	if _pose_tween != null and _pose_tween.is_valid():
		_pose_tween.kill()
	_pose_tween = create_tween()
	_pose_tween.tween_method(pose, 0.0, 1.0, duration).set_trans(Tween.TRANS_CUBIC).set_ease(easing)

func _set_pose(at: Vector3, pose_scale: float):
	mesh.position = at
	mesh.scale = _base_scale * pose_scale
	_badge_holder.position = at
	_badge_holder.scale = Vector3.ONE * pose_scale

# Where a point of the table is seen on the plane the copy is shown in, in local space
func _on_facing_plane(point: Vector3) -> Variant:
	var camera := get_viewport().get_camera_3d()
	var screen := camera.unproject_position(point)
	var facing := Plane(camera.global_transform.basis.z, global_position)
	var hit = facing.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
	return to_local(hit) if hit != null else null

# The badges this copy shows, by stat (read by tests)
func shown_badges() -> Dictionary:
	var shown := {}
	if _badge_holder.visible:
		for stat_name in _badges:
			if _badges[stat_name].visible:
				shown[stat_name] = int(_badges[stat_name].get_node("Label").text)
	return shown

# Called again by the card when its glow changes while its copy is shown (a click picks it)
func show_glow(card: Card):
	if card != _shown:
		return
	var source := card.highlight_mesh
	_glow.mesh = source.mesh
	_glow.visible = source.visible
	for parameter in ["aura_color", "intensity", "seed"]:
		_glow.set_instance_shader_parameter(parameter, source.get_instance_shader_parameter(parameter))

func _show_badges(card: Card):
	_badge_holder.rotation = mesh.rotation
	_badge_holder.visible = not card.face_down
	Card.draw_stat_badges(_badge_holder, _badges, card.data, card.shown_modified_stats(), Vector2(card.width, card.height), material)
