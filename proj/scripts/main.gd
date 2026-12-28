extends Node
## Switches between the menu and a mission.

var current: Node


func _ready() -> void:
	get_tree().quit_on_go_back = false
	var args := OS.get_cmdline_user_args()
	if args.has("--coop-test-host") or args.has("--coop-test-guest"):
		Game.coop = {"code": "123456", "host": args.has("--coop-test-host"), "seed": 777, "stage": 1}
		start_mission()
		_coop_test(args.has("--coop-test-host"))
		return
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
		["level", "LEVEL %d" % Game.level, Color(1.0, 0.82, 0.2), _play_choice],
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
	Game.coop = {}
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


# ---------------------------------------------------------------- co-op lobby

const COOP_DB := "https://command-strike-online-default-rtdb.europe-west1.firebasedatabase.app"
var _lobby_poll: Timer


func _play_choice() -> void:
	Game.coop = {}
	var v := _popup("LEVEL %d" % Game.level)
	var solo := make_button("PLAY SOLO", func():
		(v.get_meta("layer") as Control).queue_free()
		start_mission(), Color(0.2, 0.65, 0.25))
	solo.custom_minimum_size = Vector2(380, 74)
	v.add_child(solo)
	var co := make_button("CO-OP WITH A FRIEND", func():
		(v.get_meta("layer") as Control).queue_free()
		_coop_menu(), Color(0.2, 0.5, 0.95))
	co.custom_minimum_size = Vector2(380, 74)
	v.add_child(co)
	_close_btn(v)


func _coop_menu() -> void:
	var v := _popup("CO-OP")
	v.add_child(_label("Fight the same mission together!", 24, Color(0.2, 0.15, 0.1)))
	var mk := make_button("CREATE ROOM", func():
		(v.get_meta("layer") as Control).queue_free()
		_coop_create(), Color(0.2, 0.65, 0.25))
	mk.custom_minimum_size = Vector2(380, 70)
	v.add_child(mk)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	var le := LineEdit.new()
	le.placeholder_text = "CODE"
	le.max_length = 6
	le.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	le.custom_minimum_size = Vector2(200, 64)
	le.add_theme_font_size_override("font_size", 30)
	le.alignment = HORIZONTAL_ALIGNMENT_CENTER
	row.add_child(le)
	var jn := make_button("JOIN", func():
		var c := le.text.strip_edges()
		if c.length() == 6 and c.is_valid_int():
			(v.get_meta("layer") as Control).queue_free()
			_coop_join(c), Color(0.2, 0.5, 0.95))
	jn.custom_minimum_size = Vector2(160, 64)
	row.add_child(jn)
	v.add_child(row)
	_close_btn(v)


func _http(method: int, path: String, body = null) -> Variant:
	var h := HTTPRequest.new()
	h.timeout = 8.0
	add_child(h)
	var data := "" if body == null else JSON.stringify(body)
	if h.request("%s/%s.json" % [COOP_DB, path], ["Content-Type: application/json"], method, data) != OK:
		h.queue_free()
		return null
	var res = await h.request_completed
	h.queue_free()
	if int(res[1]) != 200:
		return null
	return JSON.parse_string((res[3] as PackedByteArray).get_string_from_utf8())


func _coop_create() -> void:
	var code := str(randi_range(100000, 999999))
	var seed := randi()
	var v := _popup("ROOM CODE")
	var wait := _label("...", 28, Color(0.2, 0.15, 0.1))
	v.add_child(wait)
	var ok = await _http(HTTPClient.METHOD_PUT, "rooms/" + code, {"kind": "tankcoop", "status": "waiting", "seed": seed, "stage": Game.level, "t": Time.get_unix_time_from_system()})
	if ok == null:
		wait.text = "No internet connection"
		_close_btn(v)
		return
	wait.text = code
	wait.add_theme_font_size_override("font_size", 64)
	v.add_child(_label("Send the code to your friend and wait...", 22, Color(0.2, 0.15, 0.1)))
	var msg := "Join me in Tank Fury co-op! Room code: %s\nhttps://play.google.com/store/apps/details?id=com.khaled.naughtytank" % code
	var wa := make_button("SEND ON WHATSAPP", func(): OS.shell_open("https://wa.me/?text=" + msg.uri_encode()), Color(0.15, 0.7, 0.35))
	wa.custom_minimum_size = Vector2(380, 70)
	v.add_child(wa)
	var cancel := make_button("CANCEL", func():
		if _lobby_poll:
			_lobby_poll.queue_free()
			_lobby_poll = null
		_http(HTTPClient.METHOD_DELETE, "rooms/" + code)
		(v.get_meta("layer") as Control).queue_free(), Color(0.8, 0.3, 0.3))
	cancel.custom_minimum_size = Vector2(240, 60)
	v.add_child(cancel)
	_lobby_poll = Timer.new()
	_lobby_poll.wait_time = 1.2
	add_child(_lobby_poll)
	_lobby_poll.timeout.connect(func():
		var st = await _http(HTTPClient.METHOD_GET, "rooms/%s/status" % code)
		if st == "playing" and _lobby_poll:
			_lobby_poll.queue_free()
			_lobby_poll = null
			Game.coop = {"code": code, "host": true, "seed": seed, "stage": Game.level}
			start_mission())
	_lobby_poll.start()


func _coop_join(code: String) -> void:
	var v := _popup("JOINING...")
	var r = await _http(HTTPClient.METHOD_GET, "rooms/" + code)
	if typeof(r) != TYPE_DICTIONARY or r.get("kind", "") != "tankcoop" or r.get("status", "") != "waiting":
		v.add_child(_label("Wrong code or the room is closed", 26, Color(0.6, 0.15, 0.1)))
		_close_btn(v)
		return
	await _http(HTTPClient.METHOD_PATCH, "rooms/" + code, {"status": "playing"})
	Game.coop = {"code": code, "host": false, "seed": int(r["seed"]), "stage": int(r["stage"])}
	start_mission()


func _coop_test(is_host: bool) -> void:
	var out := "/tmp/hsout"
	DirAccess.make_dir_recursive_absolute(out)
	var lv = current
	var tag := "host" if is_host else "guest"
	for k in 8:
		await get_tree().create_timer(2.0).timeout
		if k == 2:
			lv.player.position = Vector3(0, 0, -10) if is_host else Vector3(12, 0, -10)
		lv.firing = k >= 2
		print("COOP %s k=%d units=%d pickups=%d hp=%.0f ally=%s heard=%.1f score=%d" % [tag, k, lv.units.size(), lv.pickups.size(), lv.player_hp, str(lv.ally.position.round()), lv.coop.last_heard, lv.score if is_host else lv.remote_score])
		get_viewport().get_texture().get_image().save_png(out + "/coop_%s_%d.png" % [tag, k])
	get_tree().quit()
