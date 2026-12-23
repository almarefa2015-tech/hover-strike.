extends Control
## Mini-game: the pet catches falling food. Drag left/right. 40 seconds.

signal finished(score: int)

const FOODS := ["pancakes", "croissant", "fruit_salad", "cake", "donut", "cupcake", "burger", "pizza",
	"apple", "banana", "watermelon", "grapes", "cookies", "lollipop", "fries", "chicken_leg"]
const TIME := 40.0

var main: Node
var portrait: Texture2D
var catcher: TextureRect
var card: Panel
var score_lbl: Label
var time_lbl: Label
var items: Array = []
var t_left := TIME
var spawn_t := 0.0
var score := 0
var running := false
var target_x := 360.0


func _ready() -> void:
	position = Vector2.ZERO
	size = Vector2(720, 1280)
	mouse_filter = Control.MOUSE_FILTER_STOP
	var bg := TextureRect.new()
	bg.texture = load("res://ui/kitchen.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	bg.size = Vector2(720, 1280)
	bg.modulate = Color(0.75, 0.75, 0.85)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	catcher = TextureRect.new()
	catcher.texture = portrait
	catcher.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	catcher.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	catcher.size = Vector2(190, 190)
	catcher.position = Vector2(360 - 95, 1280 - 330)
	catcher.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var ring := Panel.new()
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(1, 1, 1)
	sb.set_corner_radius_all(30); sb.border_color = Color(1, 0.85, 0.3); sb.set_border_width_all(6)
	sb.shadow_color = Color(1, 0.6, 0.2, 0.6); sb.shadow_size = 14
	ring.add_theme_stylebox_override("panel", sb)
	ring.size = Vector2(190, 190)
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.position = catcher.position
	card = ring
	add_child(ring)
	add_child(catcher)

	score_lbl = main._lbl("0", 56, Color(1, 0.92, 0.4))
	var hud := ColorRect.new(); hud.color = Color(0.1, 0.05, 0.2, 0.75)
	hud.size = Vector2(720, 150); hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(hud)
	score_lbl.position = Vector2(40, 40); score_lbl.size = Vector2(300, 80)
	score_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	add_child(score_lbl)
	time_lbl = main._lbl("40", 56, Color(0.6, 0.9, 1))
	time_lbl.position = Vector2(380, 40); time_lbl.size = Vector2(300, 80)
	time_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	add_child(time_lbl)
	var quit: Button = main._icon_btn("", "X", Color(1, 0.45, 0.5), func(): _end(true))
	quit.custom_minimum_size = Vector2(80, 80); quit.size = Vector2(80, 80)
	quit.position = Vector2(320, 40)
	add_child(quit)
	_intro()


func _intro() -> void:
	var l: Label = main._lbl("Catch the food!\nDrag left and right", 48, Color.WHITE)
	l.position = Vector2(0, 480); l.size = Vector2(720, 200)
	add_child(l)
	var tw := create_tween()
	tw.tween_interval(1.8)
	tw.tween_property(l, "modulate:a", 0.0, 0.4)
	tw.tween_callback(func():
		l.queue_free()
		running = true)


func _gui_input(e: InputEvent) -> void:
	if e is InputEventScreenDrag or e is InputEventScreenTouch:
		target_x = e.position.x
	elif e is InputEventMouseMotion and (e.button_mask & MOUSE_BUTTON_MASK_LEFT):
		target_x = e.position.x
	elif e is InputEventMouseButton and e.pressed:
		target_x = e.position.x


func _process(delta: float) -> void:
	var cx := catcher.position.x + 95.0
	cx = lerpf(cx, clampf(target_x, 95.0, 625.0), minf(1.0, delta * 14.0))
	catcher.position.x = cx - 95.0
	card.position = catcher.position
	if not running:
		return
	t_left -= delta
	time_lbl.text = str(maxi(0, ceili(t_left)))
	var speed := 380.0 + (TIME - t_left) * 12.0
	spawn_t -= delta
	if spawn_t <= 0.0:
		spawn_t = maxf(0.38, 0.95 - (TIME - t_left) * 0.015)
		_spawn()
	var catch_rect := Rect2(catcher.position + Vector2(20, 10), Vector2(150, 90))
	for it in items.duplicate():
		var r: TextureRect = it
		r.position.y += speed * delta
		r.rotation += delta * 1.5
		if catch_rect.has_point(r.position + r.size * 0.5):
			score += 1
			score_lbl.text = str(score)
			main._sfx("eat" if score % 2 else "coin")
			_pop(r.position)
			items.erase(r); r.queue_free()
		elif r.position.y > 1300:
			items.erase(r); r.queue_free()
	if t_left <= 0.0:
		_end(false)


func _spawn() -> void:
	var r := TextureRect.new()
	r.texture = load("res://ui/food/%s.png" % FOODS[randi() % FOODS.size()])
	r.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	r.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	r.size = Vector2(110, 110)
	r.pivot_offset = Vector2(55, 55)
	r.position = Vector2(randf_range(30, 580), -120)
	r.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(r)
	items.append(r)


func _pop(at: Vector2) -> void:
	var l: Label = main._lbl("+1", 44, Color(1, 0.9, 0.3))
	l.position = at; l.size = Vector2(110, 60)
	add_child(l)
	var tw := l.create_tween()
	tw.tween_property(l, "position:y", at.y - 90, 0.6)
	tw.parallel().tween_property(l, "modulate:a", 0.0, 0.6)
	tw.tween_callback(l.queue_free)


func _end(quit: bool) -> void:
	if not running and not quit:
		return
	running = false
	for it in items:
		it.queue_free()
	items.clear()
	finished.emit(-1 if quit else score)
