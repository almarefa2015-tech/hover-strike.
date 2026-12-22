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
	var bg := TextureRect.new()
	bg.texture = load("res://ui/menu_bg.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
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
	box.add_theme_constant_override("separation", 6)
	menu.add_child(box)
	if ResourceLoader.exists("res://ui/logo.png"):
		var logo := TextureRect.new()
		logo.texture = load("res://ui/logo.png")
		logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		logo.custom_minimum_size = Vector2(0, 160)
		box.add_child(logo)
	else:
		var t := _label("NAUGHTY TANK", 74, Color(0.35, 0.95, 0.3))
		t.add_theme_color_override("font_outline_color", Color(0.05, 0.2, 0.05))
		t.add_theme_constant_override("outline_size", 18)
		box.add_child(t)
	var st := _label("Stage %d / %d" % [Game.level, Game.MAX_STAGE], 32, Color(1.0, 0.85, 0.2))
	st.add_theme_color_override("font_outline_color", Color(0.45, 0.2, 0.0))
	st.add_theme_constant_override("outline_size", 10)
	box.add_child(st)
	box.add_child(_img_button("res://ui/btn_play.png", 290, start_mission))
	box.add_child(_img_button("res://ui/btn_settings.png", 230, _show_settings))
	box.add_child(_img_button("res://ui/btn_help.png", 230, _show_help))
	var studio := _label("Nile Safe Studio", 18, Color(1, 1, 1, 0.9))
	studio.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.4))
	box.add_child(studio)
	_swap(menu)


## Picture button that squashes a little when pressed.
func _img_button(path: String, width: float, cb: Callable) -> Control:
	var tex: Texture2D = load(path)
	var h := width * tex.get_height() / tex.get_width()
	var c := CenterContainer.new()
	var b := TextureButton.new()
	b.texture_normal = tex
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.custom_minimum_size = Vector2(width, h)
	b.pivot_offset = Vector2(width, h) * 0.5
	b.button_down.connect(func(): b.scale = Vector2.ONE * 0.92)
	b.button_up.connect(func(): b.scale = Vector2.ONE)
	b.pressed.connect(cb)
	c.add_child(b)
	return c


func _popup(title: String) -> VBoxContainer:
	var layer := Control.new()
	layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	current.add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var panel := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(1, 0.97, 0.88)
	sb.set_corner_radius_all(30)
	sb.border_color = Color(1.0, 0.6, 0.1)
	sb.set_border_width_all(8)
	sb.content_margin_left = 40
	sb.content_margin_right = 40
	sb.content_margin_top = 26
	sb.content_margin_bottom = 26
	panel.add_theme_stylebox_override("panel", sb)
	panel.set_anchors_preset(Control.PRESET_CENTER)
	panel.grow_horizontal = Control.GROW_DIRECTION_BOTH
	panel.grow_vertical = Control.GROW_DIRECTION_BOTH
	layer.add_child(panel)
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 16)
	panel.add_child(v)
	var t := _label(title, 44, Color(1.0, 0.55, 0.1))
	t.add_theme_color_override("font_outline_color", Color(0.4, 0.15, 0.0))
	v.add_child(t)
	v.set_meta("layer", layer)
	return v


func _close_btn(v: VBoxContainer) -> void:
	var ok := make_button("OK", func(): (v.get_meta("layer") as Control).queue_free(), Color(0.2, 0.7, 0.25))
	ok.custom_minimum_size = Vector2(200, 64)
	var c := CenterContainer.new()
	c.add_child(ok)
	v.add_child(c)


func _show_settings() -> void:
	var v := _popup("SETTINGS")
	var snd := make_button("", func(): pass, Color(0.2, 0.55, 0.9))
	var upd := func():
		snd.text = "SOUND: " + ("ON" if Game.sound_on else "OFF")
	upd.call()
	snd.pressed.connect(func():
		Game.sound_on = not Game.sound_on
		Game.save_data()
		upd.call())
	snd.custom_minimum_size = Vector2(380, 70)
	v.add_child(snd)
	var reset := make_button("RESTART FROM STAGE 1", func():
		Game.level = 1
		Game.best_level = 1
		Game.save_data()
		show_menu(), Color(0.9, 0.35, 0.3))
	reset.custom_minimum_size = Vector2(380, 70)
	v.add_child(reset)
	var rate := make_button("★ RATE US", Game.open_store_page, Color(0.95, 0.65, 0.1))
	rate.custom_minimum_size = Vector2(380, 70)
	v.add_child(rate)
	_close_btn(v)


func _show_help() -> void:
	var v := _popup("HELP")
	var txt := Label.new()
	txt.text = "Left stick: move the tank\nRight stick: turn and aim (push all the way to fire)\nFIRE: shoot without turning\nTap a weapon at the bottom to use it\nPick up floating weapons and +20% health\nHide behind buildings!\nDestroy the enemy HQ to win the stage"
	txt.add_theme_font_size_override("font_size", 24)
	txt.add_theme_color_override("font_color", Color(0.2, 0.15, 0.1))
	v.add_child(txt)
	var mail := make_button("Email us: " + Game.SUPPORT_EMAIL, func(): OS.shell_open("mailto:" + Game.SUPPORT_EMAIL + "?subject=Naughty%20Tank"), Color(0.25, 0.5, 0.9))
	mail.add_theme_font_size_override("font_size", 20)
	v.add_child(mail)
	_close_btn(v)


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
	Ads.between_stages(show_menu)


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
