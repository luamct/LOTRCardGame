class_name CoachBubble
extends CanvasLayer

# What the coach looks like: a note beside what it is about, with the rest of the screen
# darkened. Talking, it covers the table, and a click anywhere turns the page. Asking for
# something, it is only a note: the table under it works as usual, and it fades while the
# player reads or carries a card.

signal next_pressed
signal quiet_pressed

const WIDTH := 340.0
const GAP := 18.0
const MARGIN := 12.0
const PADDING := 5.0
const MAX_HOLES := 8
const TALK_DIM := 0.62
const ASK_DIM := 0.3
const READING_ALPHA := 0.2
const CORRECTION_TIME := 3.5
# A click meant for the table, just before the note came up, doesn't turn the page
const CLICK_DELAY := 0.25
const PICTURE_SIZE := Vector2(286, 400)
const SPOT_SIZE := Vector2(58, 40)
const GOLD := "#f0c465"
const SHADE := preload("res://scenes/tutorial/coach_shade.gdshader")

var _root := Control.new()
var _shade := ColorRect.new()
var _picture := TextureRect.new()
var _panel := PanelContainer.new()
var _title := Label.new()
var _text := RichTextLabel.new()
var _correction := Label.new()
var _count := Label.new()
var _quiet: Button
var _next: Button
var _material := ShaderMaterial.new()

var _talking := false
var _open := false
var _since := 0.0
var _corrected_until := 0.0
var _clock := 0.0
var _spot := Vector2.ZERO
var _dim := 0.0
var _emphasis := RegEx.create_from_string("\\*(.+?)\\*")

func _init() -> void:
	name = "CoachBubble"
	# Above the table's own interface
	layer = 2

func _ready() -> void:
	_root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_root.gui_input.connect(_on_click)
	add_child(_root)
	_material.shader = SHADE
	_shade.material = _material
	_shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_root.add_child(_shade)
	_picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_picture.size = PICTURE_SIZE
	_picture.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Under the shade, which leaves the picture lit and draws the circle on it
	_picture.show_behind_parent = true
	_shade.add_child(_picture)
	_build_panel()
	_root.visible = false

func _build_panel() -> void:
	var style := ScenarioUI._panel_style()
	style.bg_color = Color(0.07, 0.06, 0.05, 0.97)
	style.border_color = MenuStyle.GOLD.darkened(0.15)
	style.set_content_margin_all(16)
	style.content_margin_bottom = 12
	style.shadow_color = Color(0, 0, 0, 0.6)
	style.shadow_size = 10
	_panel.add_theme_stylebox_override("panel", style)
	_panel.custom_minimum_size.x = WIDTH
	_root.add_child(_panel)
	var box := VBoxContainer.new()
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_theme_constant_override("separation", 8)
	_panel.add_child(box)
	_title.add_theme_font_override("font", ScenarioUI.ACTION_FONT)
	_title.add_theme_font_size_override("font_size", 20)
	_title.add_theme_color_override("font_color", MenuStyle.GOLD)
	box.add_child(_title)
	_text.bbcode_enabled = true
	_text.fit_content = true
	_text.scroll_active = false
	_text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_text.custom_minimum_size.x = WIDTH - 32
	_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_text.add_theme_font_size_override("normal_font_size", 16)
	_text.add_theme_color_override("default_color", Color(0.93, 0.9, 0.84))
	_text.add_theme_constant_override("line_separation", 3)
	box.add_child(_text)
	_correction.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_correction.custom_minimum_size.x = WIDTH - 32
	_correction.add_theme_font_size_override("font_size", 15)
	_correction.add_theme_color_override("font_color", MenuStyle.PROBLEM)
	box.add_child(_correction)
	var row := HBoxContainer.new()
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_theme_constant_override("separation", 12)
	box.add_child(row)
	_quiet = MenuStyle.link(row, "", func(): quiet_pressed.emit())
	_quiet.focus_mode = Control.FOCUS_NONE
	_quiet.add_theme_font_size_override("font_size", 13)
	_count.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_count.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_count.add_theme_font_size_override("font_size", 13)
	_count.add_theme_color_override("font_color", Color(MenuStyle.TEXT, 0.6))
	row.add_child(_count)
	_next = Button.new()
	_next.focus_mode = Control.FOCUS_NONE
	_next.custom_minimum_size = Vector2(84, 30)
	ScenarioUI._style_button(_next, MenuStyle.GOLD)
	_next.pressed.connect(func(): next_pressed.emit())
	row.add_child(_next)

# ---------------------------------------------------------------- What it says

# A page to read. `left` more come right after it
func talk(page: Dictionary, left: int, in_tutorial: bool) -> void:
	_talking = true
	_write(page)
	_quiet.text = "Skip the tutorial" if in_tutorial else "No more tips"
	_count.text = "%d more" % left if left > 0 else ""
	_next.text = "Next" if left > 0 else ("Continue" if in_tutorial else "Got it")
	_next.visible = true
	_show()

# Something to do, or to consider while deciding
func ask(task: Dictionary, in_tutorial: bool) -> void:
	_talking = false
	_write(task)
	_quiet.text = "Skip the tutorial" if in_tutorial else "No more tips"
	_count.text = ""
	_next.visible = false
	_show()

# Why what the player tried isn't what comes now
func correct(why: String) -> void:
	_correction.text = why
	_correction.visible = true
	_corrected_until = _clock + CORRECTION_TIME

func close() -> void:
	_open = false
	_root.visible = false

func is_open() -> bool:
	return _open

func _write(said: Dictionary) -> void:
	_title.text = said.get("title", "")
	_title.visible = _title.text != ""
	_text.text = _emphasis.sub(said["text"], "[color=%s]$1[/color]" % GOLD, true)
	_correction.visible = false
	_corrected_until = 0.0
	var definition: CardData = CardDatabase.card_by_name(said["picture"]) if said.has("picture") else null
	_picture.visible = definition != null
	if definition != null:
		_picture.texture = Card.get_card_art_texture(definition)
	_spot = said.get("spot", Vector2.ZERO)

func _show() -> void:
	var was_open := _open
	_open = true
	_since = _clock
	_root.visible = true
	_root.mouse_filter = Control.MOUSE_FILTER_STOP if _talking else Control.MOUSE_FILTER_IGNORE
	_panel.mouse_filter = Control.MOUSE_FILTER_PASS if _talking else Control.MOUSE_FILTER_IGNORE
	if not was_open:
		_dim = 0.0
		_root.modulate.a = 0.0

func _on_click(event: InputEvent) -> void:
	var click := event as InputEventMouseButton
	if _talking and click != null and click.pressed and click.button_index == MOUSE_BUTTON_LEFT and _clock - _since > CLICK_DELAY:
		next_pressed.emit()

# ---------------------------------------------------------------- Where it is

func _process(delta: float) -> void:
	_clock += delta
	if _correction.visible and _clock > _corrected_until:
		_correction.visible = false

# Lights the `targets` and puts the note beside them, off the `obstacles`. Called every
# frame it is open: cards may still be settling
func point_at(targets: Array[Rect2], obstacles: Array[Rect2], reading: bool) -> void:
	var screen := _root.get_viewport_rect().size
	var lit: Array[Rect2] = []
	var ring := Vector4.ZERO
	if _picture.visible:
		_picture.position = Vector2(screen.x * 0.5 - PICTURE_SIZE.x - GAP, (screen.y - PICTURE_SIZE.y) * 0.5)
		targets = [Rect2(_picture.position, PICTURE_SIZE)]
		lit = [targets[0]]
		if _spot != Vector2.ZERO:
			var at := _picture.position + _spot * PICTURE_SIZE - SPOT_SIZE * 0.5
			ring = Vector4(at.x, at.y, SPOT_SIZE.x, SPOT_SIZE.y)
	else:
		for target in targets:
			lit.append(target.grow(PADDING))
	var fades := reading and not _talking and not _correction.visible
	var weight := 0.18
	_dim = lerpf(_dim, TALK_DIM if _talking else (0.0 if fades else ASK_DIM), weight)
	_root.modulate.a = lerpf(_root.modulate.a, READING_ALPHA if fades else 1.0, weight)
	var holes := PackedVector4Array()
	for rect in lit.slice(0, MAX_HOLES):
		holes.append(Vector4(rect.position.x, rect.position.y, rect.size.x, rect.size.y))
	var count := holes.size()
	holes.resize(MAX_HOLES)
	_material.set_shader_parameter("holes", holes)
	_material.set_shader_parameter("hole_count", count)
	_material.set_shader_parameter("ring", ring)
	_material.set_shader_parameter("screen", screen)
	_material.set_shader_parameter("dim", _dim)
	_panel.reset_size()
	_panel.position = place(_panel.size, targets, obstacles, screen)

# The spot for a note of this size beside the targets that covers the least of them and
# of the obstacles; near the middle of the screen when it is about nothing in particular
static func place(size: Vector2, targets: Array[Rect2], obstacles: Array[Rect2], screen: Vector2) -> Vector2:
	var most := screen - size - Vector2.ONE * MARGIN
	var around := Rect2(screen * 0.5, Vector2.ZERO)
	if not targets.is_empty():
		around = targets[0]
	for target in targets:
		around = around.merge(target)
	# Beside the whole panel a button is in, not on it
	for obstacle in obstacles:
		if not targets.is_empty() and obstacle.encloses(around):
			around = obstacle
	var middle := around.get_center() - size * 0.5
	var best := Vector2.ZERO
	var best_cost := INF
	var spots: Array[Vector2] = [
		Vector2(around.end.x + GAP, middle.y), Vector2(around.position.x - size.x - GAP, middle.y),
		Vector2(middle.x, around.position.y - size.y - GAP), Vector2(middle.x, around.end.y + GAP),
	]
	if targets.is_empty():
		spots = []
	# Anywhere else, the nearer the better, when beside it there's no room
	var sides := spots.size()
	for column in 7:
		for row in 7:
			spots.append(Vector2.ONE * MARGIN + (most - Vector2.ONE * MARGIN) * Vector2(column, row) / 6.0)
	for i in spots.size():
		var at := spots[i].clamp(Vector2.ONE * MARGIN, most)
		var note := Rect2(at, size)
		var cost := at.distance_to(spots[i]) * 0.01 if i < sides else 100.0 + at.distance_to(middle) * 10.0
		for rect: Rect2 in targets + obstacles:
			cost += note.intersection(rect.grow(PADDING)).get_area()
		if cost < best_cost:
			best_cost = cost
			best = at
	return best
