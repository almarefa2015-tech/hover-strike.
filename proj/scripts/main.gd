extends Node
## Switches between the menu and a mission.

var current: Node


func _ready() -> void:
	get_tree().quit_on_go_back = false
	var args := OS.get_cmdline_user_args()
	if args.has("--autotest"):
		show_menu()
		_autotest(args)
		return
	var intro := Control.new()
	intro.set_script(load("res://scripts/intro.gd"))
	intro.done.connect(show_menu)
	_swap(intro)


func _swap(n: Node) -> void:
	if current != null:
		current.queue_free()
	current = n
	add_child(n)


func show_menu() -> void:
	var menu := Control.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.05, 0.12)
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(bg)
	var art := TextureRect.new()
	art.texture = load("res://icon.png")
	art.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	art.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	art.anchor_right = 0.5
	art.anchor_bottom = 1.0
	menu.add_child(art)
	var box := VBoxContainer.new()
	box.anchor_left = 0.5
	box.anchor_right = 1.0
	box.anchor_bottom = 1.0
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 22)
	menu.add_child(box)
	box.add_child(_label("NAUGHTY TANK", 72, Color(0.45, 1.0, 0.5)))
	box.add_child(_label("Destroy the enemy command base!", 26, Color(0.8, 0.9, 1.0)))
	box.add_child(_label("Stage %d / %d" % [Game.level, Game.MAX_STAGE], 30, Color(1.0, 0.85, 0.3)))
	var play := make_button("PLAY", start_mission, Color(0.2, 0.7, 0.25))
	play.custom_minimum_size = Vector2(300, 90)
	play.add_theme_font_size_override("font_size", 44)
	var c := CenterContainer.new()
	c.add_child(play)
	box.add_child(c)
	var sup := Button.new()
	sup.flat = true
	sup.text = "Help: " + Game.SUPPORT_EMAIL
	sup.add_theme_font_size_override("font_size", 16)
	sup.add_theme_color_override("font_color", Color(0.8, 0.85, 1.0, 0.8))
	sup.pressed.connect(func(): OS.shell_open("mailto:" + Game.SUPPORT_EMAIL + "?subject=Naughty%20Tank"))
	box.add_child(sup)
	box.add_child(_label("Nile Safe Studio", 16, Color(0.7, 0.75, 0.9, 0.7)))
	_swap(menu)


func start_mission() -> void:
	var lv := Node3D.new()
	lv.set_script(load("res://scripts/level.gd"))
	lv.finished.connect(_on_finished)
	_swap(lv)


func _on_finished(won: bool) -> void:
	if won:
		Game.level = 1 if Game.level >= Game.MAX_STAGE else Game.level + 1
		Game.best_level = maxi(Game.best_level, Game.level)
		Game.save_data()
	show_menu()


static func _label(t: String, size: int, col := Color.WHITE) -> Label:
	var l := Label.new()
	l.text = t
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.8))
	l.add_theme_constant_override("outline_size", 8)
	return l


static func make_button(t: String, cb: Callable, col := Color(0.3, 0.4, 0.8)) -> Button:
	var b := Button.new()
	b.text = t
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(18)
	sb.border_color = Color(1, 1, 1, 0.7)
	sb.set_border_width_all(3)
	b.add_theme_stylebox_override("normal", sb)
	var sh := sb.duplicate()
	sh.bg_color = col.lightened(0.2)
	b.add_theme_stylebox_override("hover", sh)
	b.add_theme_stylebox_override("pressed", sh)
	b.add_theme_font_size_override("font_size", 28)
	b.pressed.connect(cb)
	return b


## Development helper: saves screenshots of a mission.
func _autotest(args: PackedStringArray) -> void:
	var out := "/tmp/hs"
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().create_timer(1.0).timeout
	get_viewport().get_texture().get_image().save_png(out + "/menu.png")
	start_mission()
	var lv = current
	var k := 0
	for t in [3.0, 2.0, 2.0, 2.0, 3.0, 3.0]:
		await get_tree().create_timer(t).timeout
		if k == 1:
			lv.player.position = Vector3(0, 0, -10)
		if k == 3:
			lv.player.position = Vector3(20, 0, 30)
			lv.player_hp = 100.0
		lv.firing = k >= 1
		get_viewport().get_texture().get_image().save_png(out + "/shot_%d.png" % k)
		k += 1
	get_tree().quit()
