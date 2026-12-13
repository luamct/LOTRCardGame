class_name ReadingViewport
extends Marker3D

const MAX_BATTLEFIELD_X = 30  # In both directions: -30, 30
const MAX_VIEWING_X = 8  # In both directions: -8, 8
@export var x_position_curve: Curve

@onready var mesh: MeshInstance3D = $CardMesh/Mesh
@onready var material: StandardMaterial3D = mesh.get_active_material(2)

# The card's modified stats, drawn over the enlarged copy like on the card itself
var _badge_holder := Node3D.new()
var _badges: Dictionary = {}

func _ready():
	mesh.visible = false
	$CardMesh.add_child(_badge_holder)
	_badge_holder.visible = false

func sample_curve(x: float):
	if x > 0: return x_position_curve.sample(x)
	else: return -x_position_curve.sample(-x)

func show_card(card: Card):
	mesh.visible = true

	var x_position: float = card.global_position.x / MAX_BATTLEFIELD_X
	var mesh_x_position: float = sample_curve(x_position) * MAX_VIEWING_X
	mesh.position = Vector3(mesh_x_position, 0, -5)
	mesh.rotation_degrees.y = card.rotation_at_rest

	material.albedo_texture = card.get_texture()
	_show_badges(card)

# The enlarged copy is much closer to the camera than the hand, so the card's own x would
# throw the outer cards far out: put it where the card's center is on screen instead
func highlight_hand_card(card: Card):
	mesh.visible = true
	var camera := get_viewport().get_camera_3d()
	var screen := camera.unproject_position(card.global_position)
	var facing := Plane(camera.global_transform.basis.z, global_position)
	var hit = facing.intersects_ray(camera.project_ray_origin(screen), camera.project_ray_normal(screen))
	mesh.position = Vector3(to_local(hit).x if hit != null else card.position.x, 0, 0)
	mesh.rotation_degrees.y = card.rotation_at_rest

	material.albedo_texture = card.get_texture()
	_show_badges(card)

func hide_card():
	mesh.visible = false
	_badge_holder.visible = false

# The badges this copy shows, by stat (read by tests)
func shown_badges() -> Dictionary:
	var shown := {}
	if _badge_holder.visible:
		for stat_name in _badges:
			if _badges[stat_name].visible:
				shown[stat_name] = int(_badges[stat_name].get_node("Label").text)
	return shown

func _show_badges(card: Card):
	_badge_holder.position = mesh.position
	_badge_holder.rotation = mesh.rotation
	_badge_holder.visible = not card.face_down
	Card.draw_stat_badges(_badge_holder, _badges, card.data, card.shown_modified_stats(), Vector2(card.width, card.height), material)
