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
	# start screen: the player sits inside the tank; the menu lives on the red neon cockpit screen
	var menu := Control.new()
	menu.set_anchors_preset(Control.PRESET_FULL_RECT)
	var bg := TextureRect.new()
	bg.texture = load("res://ui/cockpit_bg.jpg")
	bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	bg.stretch_mode = TextureRect.STRETCH_SCALE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	menu.add_child(bg)
	# the black glass screen in the picture spans these fractions of the image
	var scr := VBoxContainer.new()
	scr.anchor_left = 0.372
	scr.anchor_right = 0.630
	scr.anchor_top = 0.378
	scr.anchor_bottom = 0.722
	scr.add_theme_constant_override("separation", 4)
	menu.add_child(scr)
	var t := TextureRect.new()
	t.texture = load("res://ui/title_logo.png")
	t.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	t.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	t.size_flags_stretch_ratio = 0.62
	t.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scr.add_child(t)
	var grid := GridContainer.new()
	grid.columns = 3
	grid.size_flags_vertical = Control.SIZE_EXPAND_FILL
	grid.add_theme_constant_override("h_separation", 8)
	grid.add_theme_constant_override("v_separation", 8)
	scr.add_child(grid)
	var items := [
		["level", "LEVEL %d" % Game.level, Color(1.0, 0.82, 0.2), start_mission],
		["save", "SAVE", Color(0.2, 0.9, 1.0), _save_now],
		["load", "LOAD", Color(0.3, 1.0, 0.45), start_mission],
		["options", "OPTIONS", Color(0.75, 0.45, 1.0), _show_settings],
		["help", "HELP", Color(1.0, 0.6, 0.15), _show_help],
		["rate", "RATE US", Color(1.0, 0.4, 0.75), Game.open_store_page],
	]
	for it in items:
		grid.add_child(_neon_button(it[0], it[1], it[2], it[3]))
	var studio := _label("Nile Safe Studio", 14, Color(1, 1, 1, 0.75))
	studio.set_anchors_preset(Control.PRESET_CENTER_BOTTOM)
	studio.offset_top = -26
	studio.grow_horizontal = Control.GROW_DIRECTION_BOTH
	menu.add_child(studio)
	_swap(menu)


## Glowing neon tile for the cockpit screen; uses ui/m_<id>.png as its icon when present.
func _neon_button(id: String, text: String, col: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	b.size_flags_vertical = Control.SIZE_EXPAND_FILL
	b.focus_mode = Control.FOCUS_NONE
	var ip := "res://ui/m_%s.png" % id
	if ResourceLoader.exists(ip):
		# picture only: the glowing symbol says what the button does (the level tile keeps its number)
		b.icon = load(ip)
		b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_CENTER
		b.text = str(Game.level) if id == "level" else ""
		b.tooltip_text = text
		if id == "level":
			b.add_theme_font_size_override("font_size", 24)
	b.add_theme_font_size_override("font_size", 15)
	for st in ["font_color", "font_hover_color", "font_pressed_color"]:
		b.add_theme_color_override(st, col.lightened(0.35))
	b.add_theme_color_override("font_outline_color", col.darkened(0.5))
	b.add_theme_constant_override("outline_size", 5)
	for pair in [["normal", 0.0], ["hover", 0.15], ["pressed", 0.35]]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = Color(col.r * 0.12, col.g * 0.12, col.b * 0.12, 0.85).lightened(pair[1] * 0.3)
		sb.border_color = col
		sb.set_border_width_all(3)
		sb.set_corner_radius_all(12)
		sb.shadow_color = Color(col.r, col.g, col.b, 0.75 + pair[1] * 0.5)
		sb.shadow_size = 9 + int(pair[1] * 20)
		sb.content_margin_top = 6
		sb.content_margin_bottom = 4
		b.add_theme_stylebox_override(pair[0], sb)
	b.add_theme_stylebox_override("focus", StyleBoxEmpty.new())
	b.pivot_offset = Vector2(50, 40)
	b.button_down.connect(func(): b.scale = Vector2.ONE * 0.94)
	b.button_up.connect(func(): b.scale = Vector2.ONE)
	b.pressed.connect(cb)
	return b


func _save_now() -> void:
	Game.save_data()
	var v := _popup("SAVED")
	v.add_child(_label("Your progress is saved:\nLevel %d" % Game.level, 26, Color(0.2, 0.15, 0.1)))
	_close_btn(v)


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
	var v := _popup("OPTIONS")
	for row in [["MUSIC", "music_vol"], ["BATTLE SOUNDS", "sfx_vol"]]:
		var h := HBoxContainer.new()
		h.add_theme_constant_override("separation", 14)
		var l := _label(row[0], 24, Color(0.2, 0.15, 0.1))
		l.custom_minimum_size = Vector2(220, 0)
		h.add_child(l)
		var sl := HSlider.new()
		sl.min_value = 0.0
		sl.max_value = 1.0
		sl.step = 0.05
		sl.value = float(Game.get(row[1]))
		sl.custom_minimum_size = Vector2(260, 48)
		var key: String = row[1]
		sl.value_changed.connect(func(x: float):
			Game.set(key, x)
			Game.apply_volumes()
			Game.save_data())
		h.add_child(sl)
		v.add_child(h)
	var reset := make_button("RESTART FROM STAGE 1", func():
		Game.level = 1
		Game.best_level = 1
		Game.save_data()
		show_menu(), Color(0.9, 0.35, 0.3))
	reset.custom_minimum_size = Vector2(380, 64)
	v.add_child(reset)
	_close_btn(v)


func _show_help() -> void:
	var v := _popup("HELP")
	var txt := Label.new()
	txt.text = "Left stick: move the tank\nRight stick: turn and aim (push all the way to fire)\nFIRE: shoot without turning\nTap a weapon at the bottom to use it\nPick up floating weapons and +20% health\nHide behind buildings!\nDestroy the enemy HQ to win the stage"
	txt.add_theme_font_size_override("font_size", 24)
	txt.add_theme_color_override("font_color", Color(0.2, 0.15, 0.1))
	v.add_child(txt)
	var mail := make_button("Email us: " + Game.SUPPORT_EMAIL, func(): OS.shell_open("mailto:" + Game.SUPPORT_EMAIL + "?subject=Tank%20Fury"), Color(0.25, 0.5, 0.9))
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
	var out := "/tmp/hsout"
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
