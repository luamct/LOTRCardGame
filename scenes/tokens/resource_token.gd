class_name ResourceToken
extends RigidBody3D

# A gold resource coin. The edge is the scene's cylinder; both faces are discs
# whose relief (rim, groove and an eight-pointed star) is drawn in code once and
# shared by every coin, as a color texture and a normal map.

const RADIUS := 0.5
const THICKNESS := 0.12
const TEXTURE_SIZE := 256

static var _face_material: StandardMaterial3D

# Where the coin lies in its card's rows; a new coin takes the first free one
var slot := 0
# Set when a payment is about to spend this coin: it goes before the others
var spending := false

# What the coin looks like, apart from its body: lifts and wears an outline when marked
var _visual: Node3D
var _outline: MeshInstance3D
var _lift: Tween
const MARK_LIFT := 0.28
const OUTLINE_GROWTH := 0.12

func _ready():
	_visual = Node3D.new()
	add_child(_visual)
	$MeshInstance3D.reparent(_visual, false)
	for side in [1, -1]:
		var face := MeshInstance3D.new()
		var disc := PlaneMesh.new()
		disc.size = Vector2.ONE * RADIUS * 2
		disc.material = face_material()
		face.mesh = disc
		face.position.y = side * (THICKNESS / 2 + 0.003)
		if side < 0:
			face.rotation.x = PI
		_visual.add_child(face)
	_outline = MeshInstance3D.new()
	var ring := CylinderMesh.new()
	ring.top_radius = RADIUS + OUTLINE_GROWTH
	ring.bottom_radius = RADIUS + OUTLINE_GROWTH
	ring.height = THICKNESS * 0.6
	ring.radial_segments = 40
	ring.rings = 1
	var glow := StandardMaterial3D.new()
	glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	ring.material = glow
	_outline.mesh = ring
	_outline.visible = false
	_visual.add_child(_outline)

# Marked coins rise a little with an outline in `color`: the ones a payment would
# spend, or the ones the player picked. A clear color unmarks the coin
func mark(color: Color):
	var on := color.a > 0.0
	if on:
		(_outline.mesh.material as StandardMaterial3D).albedo_color = color
	_outline.visible = on
	if _lift:
		_lift.kill()
	_lift = create_tween()
	_lift.tween_property(_visual, "position:y", MARK_LIFT if on else 0.0, 0.12).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func is_marked() -> bool:
	return _outline.visible

static func face_material() -> StandardMaterial3D:
	if _face_material != null:
		return _face_material
	var heights := PackedFloat32Array()
	heights.resize(TEXTURE_SIZE * TEXTURE_SIZE)
	for y in TEXTURE_SIZE:
		for x in TEXTURE_SIZE:
			heights[y * TEXTURE_SIZE + x] = _height(_to_unit(x), _to_unit(y))
	var albedo := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGBA8)
	var normals := Image.create(TEXTURE_SIZE, TEXTURE_SIZE, false, Image.FORMAT_RGB8)
	for y in TEXTURE_SIZE:
		for x in TEXTURE_SIZE:
			var u := _to_unit(x)
			var v := _to_unit(y)
			var r := Vector2(u, v).length()
			var h := heights[y * TEXTURE_SIZE + x]
			var dx := heights[y * TEXTURE_SIZE + mini(x + 1, TEXTURE_SIZE - 1)] - heights[y * TEXTURE_SIZE + maxi(x - 1, 0)]
			var dy := heights[mini(y + 1, TEXTURE_SIZE - 1) * TEXTURE_SIZE + x] - heights[maxi(y - 1, 0) * TEXTURE_SIZE + x]
			var normal := Vector3(-dx * 12.0, -dy * 12.0, 1.0).normalized()
			normals.set_pixel(x, y, Color(normal.x * 0.5 + 0.5, normal.y * 0.5 + 0.5, normal.z * 0.5 + 0.5))
			# Raised parts catch more light; the field darkens toward the rim
			var gold := Color(0.93, 0.74, 0.34).lerp(Color(0.72, 0.5, 0.2), clampf(r, 0.0, 1.0))
			gold = gold.lerp(Color(1.0, 0.88, 0.55), clampf(h, 0.0, 1.0) * 0.45)
			gold.a = clampf((1.0 - r) * TEXTURE_SIZE * 0.5, 0.0, 1.0)
			albedo.set_pixel(x, y, gold)
	albedo.generate_mipmaps()
	normals.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(albedo)
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	material.alpha_scissor_threshold = 0.5
	material.normal_enabled = true
	material.normal_texture = ImageTexture.create_from_image(normals)
	material.normal_scale = 1.4
	material.metallic = 0.85
	material.roughness = 0.38
	_face_material = material
	return material

static func _to_unit(pixel: int) -> float:
	return (pixel + 0.5) / TEXTURE_SIZE * 2.0 - 1.0

# Relief of the face at (u, v) in [-1, 1]: raised rim, a groove inside it, and a
# raised star with alternating long and short points
static func _height(u: float, v: float) -> float:
	var r := Vector2(u, v).length()
	var rim := smoothstep(0.80, 0.88, r) * (1.0 - smoothstep(0.96, 1.0, r))
	var groove := -0.6 * (1.0 - absf(r - 0.74) / 0.025) if absf(r - 0.74) < 0.025 else 0.0
	var angle := atan2(v, u)
	var point := absf(cos(angle * 4.0))
	var reach := 0.62 if cos(angle * 4.0) > 0.0 else 0.42
	var star_edge := 0.12 + (reach - 0.12) * pow(point, 6.0)
	var star := 0.8 * (1.0 - smoothstep(star_edge - 0.03, star_edge, r))
	var center := 0.3 * (1.0 - smoothstep(0.07, 0.1, r))
	return rim + groove + star + center
