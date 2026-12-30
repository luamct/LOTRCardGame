class_name PhaseTrack
extends Control

# The phases of a round, as a strip of icons above the action banner, with a gold
# tile on the one being played. Under the mouse it opens upward into a list with their
# names, the icons moving from the strip to their lines. This control keeps the strip's
# size; what opens is the panel inside it, so nothing around it moves.
# The resource phase is played but not shown, since nothing is decided in it: the tile is
# already on planning, which comes next.

# As wide as the card resolving above it looks on screen (TableView._place_stack; the
# table audit compares them)
const WIDTH := 213.0
const HEIGHT := 40.0
const PADDING := 5.0
const ICON_SIZE := 24.0
const ROW_HEIGHT := 31.0
const OPEN_DURATION := 0.18
const ADVANCE_DURATION := 0.3
const FONT := preload("res://assets/fonts/Matrix Bold.ttf")
const GOLD := Color(0.93, 0.74, 0.33)
const IDLE := Color(0.85, 0.82, 0.75, 0.75)
const ON_GOLD := Color(0.1, 0.07, 0.03)

const PHASES: Array[Enums.TurnPhase] = [
	Enums.TurnPhase.Planning, Enums.TurnPhase.Quest, Enums.TurnPhase.Travel,
	Enums.TurnPhase.Encounter, Enums.TurnPhase.Combat, Enums.TurnPhase.Refresh]
const ICONS: Array[Texture2D] = [
	preload("res://assets/icons/phases/planning.svg"),
	preload("res://assets/icons/phases/quest.svg"),
	preload("res://assets/icons/phases/travel.svg"),
	preload("res://assets/icons/phases/encounter.svg"),
	preload("res://assets/icons/phases/combat.svg"),
	preload("res://assets/icons/phases/refresh.svg")]

# Where in PHASES the round is, -1 during setup
var current := -1
# 0 the strip, 1 the list with the names
var openness := 0.0:
	set(value):
		openness = value
		_arrange()
# Where the gold tile is, between two phases while it slides
var _marker := 0.0:
	set(value):
		_marker = value
		_arrange()

var panel := Panel.new()
var highlight := Panel.new()
var icons: Array[TextureRect] = []
var names: Array[Label] = []
var _opening: Tween
var _advancing: Tween

func _init():
	name = "PhaseTrack"
	custom_minimum_size = Vector2(WIDTH, HEIGHT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.clip_contents = true
	panel.add_theme_stylebox_override("panel", ScenarioUI._panel_style())
	panel.mouse_entered.connect(open.bind(true))
	panel.mouse_exited.connect(open.bind(false))
	add_child(panel)
	var tile := StyleBoxFlat.new()
	tile.bg_color = GOLD
	tile.set_corner_radius_all(4)
	tile.shadow_color = Color(GOLD, 0.35)
	tile.shadow_size = 4
	highlight.add_theme_stylebox_override("panel", tile)
	highlight.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(highlight)
	for i in PHASES.size():
		var icon := TextureRect.new()
		icon.texture = ICONS[i]
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		icon.size = Vector2.ONE * ICON_SIZE
		panel.add_child(icon)
		icons.append(icon)
		var label := Label.new()
		label.text = Enums.TurnPhase.find_key(PHASES[i])
		label.add_theme_font_override("font", FONT)
		label.add_theme_font_size_override("font_size", 17)
		label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		label.size = Vector2(WIDTH - 60, ROW_HEIGHT)
		panel.add_child(label)
		names.append(label)
	_arrange()

# The tile slides from one phase to the next, but the first one shown (a new game, or a
# table rebuilt by an undo) is just there
func set_phase(phase: Enums.TurnPhase):
	var index := PHASES.find(Enums.TurnPhase.Planning if phase == Enums.TurnPhase.Resource else phase)
	if index == current:
		return
	var slides := current >= 0 and index >= 0 and is_inside_tree()
	current = index
	if _advancing:
		_advancing.kill()
	if not slides:
		_marker = maxf(index, 0.0)
		return
	_advancing = create_tween()
	_advancing.tween_property(self, "_marker", float(index), ADVANCE_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

func open(on: bool):
	if _opening:
		_opening.kill()
	_opening = create_tween()
	_opening.tween_property(self, "openness", 1.0 if on else 0.0, OPEN_DURATION) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

# The place of phase `at` in the strip or, open, its line in the list
func _slot(at: float) -> Rect2:
	var cell := Vector2((WIDTH - PADDING * 2) / PHASES.size(), HEIGHT - PADDING * 2)
	var closed := Rect2(Vector2(PADDING + cell.x * at, PADDING), cell)
	var opened := Rect2(PADDING, PADDING + ROW_HEIGHT * at, WIDTH - PADDING * 2, ROW_HEIGHT)
	return Rect2(closed.position.lerp(opened.position, openness), closed.size.lerp(opened.size, openness))

func _arrange():
	var height := lerpf(HEIGHT, PADDING * 2 + ROW_HEIGHT * PHASES.size(), openness)
	panel.position = Vector2(0, HEIGHT - height)
	panel.size = Vector2(WIDTH, height)
	highlight.visible = current >= 0
	var tile := _slot(_marker)
	highlight.position = tile.position
	highlight.size = tile.size
	for i in icons.size():
		var slot := _slot(i)
		var lit := clampf(1.0 - absf(_marker - i), 0.0, 1.0) if current >= 0 else 0.0
		# The strip centers each icon in its cell; the list has them in a column
		var left := lerpf((slot.size.x - ICON_SIZE) / 2, 8.0, openness)
		icons[i].position = slot.position + Vector2(left, (slot.size.y - ICON_SIZE) / 2)
		icons[i].modulate = IDLE.lerp(ON_GOLD, lit)
		names[i].position = Vector2(PADDING + 44, slot.position.y + (slot.size.y - ROW_HEIGHT) / 2)
		names[i].modulate = Color(IDLE.lerp(ON_GOLD, lit), clampf(openness * 4.0 - 3.0, 0.0, 1.0))
