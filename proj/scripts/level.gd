extends Node3D
## One Hover Strike mission: terrain, enemy base, player hover tank, weapons, HUD.

signal finished(won: bool)

const MAP := 200.0            # half size of the playable area (metres)
const CAM_OFFSET := Vector3(0, 19, -17)
const SIGHT := 42.0            # enemies only notice the player this close (unless alerted)
const PLAYER_RANGE := 95.0     # player aim assist reaches further than enemy sight
const VIEW_DIST := 150.0       # meshes further than this are not drawn (performance)
const BASE := Vector2(0, 110)

## Enemy / building definitions.
## size = model width, hp, r = collision radius, spd = move speed (0 = static),
## fly = flying height, rng = fire range, rate = seconds between shots, dmg = shot damage.
const KINDS := {
	"turret": {"size": 6.0, "hp": 120.0, "r": 3.0, "spd": 0.0, "rng": 55.0, "rate": 1.3, "dmg": 6.0, "pts": 50},
	"bunker": {"size": 9.0, "hp": 220.0, "r": 4.5, "spd": 0.0, "rng": 50.0, "rate": 2.0, "dmg": 10.0, "pts": 80},
	"watchtower": {"size": 7.0, "hp": 90.0, "r": 3.5, "spd": 0.0, "rng": 60.0, "rate": 1.0, "dmg": 4.0, "pts": 40},
	"scout_buggy": {"size": 5.0, "hp": 50.0, "r": 2.5, "spd": 15.0, "rng": 30.0, "rate": 0.8, "dmg": 3.0, "pts": 30},
	"enemy_tank": {"size": 7.0, "hp": 160.0, "r": 3.5, "spd": 7.0, "rng": 45.0, "rate": 1.8, "dmg": 10.0, "pts": 100},
	"missile_truck": {"size": 8.0, "hp": 120.0, "r": 4.0, "spd": 6.0, "rng": 70.0, "rate": 3.2, "dmg": 15.0, "pts": 120, "homing": true},
	"walker": {"size": 8.0, "hp": 260.0, "r": 4.0, "spd": 4.0, "rng": 50.0, "rate": 1.1, "dmg": 8.0, "pts": 150},
	"helicopter": {"size": 9.0, "hp": 110.0, "r": 4.5, "spd": 12.0, "fly": 16.0, "rng": 55.0, "rate": 0.9, "dmg": 5.0, "pts": 120},
	"hq": {"size": 30.0, "hp": 1500.0, "r": 14.0, "pts": 1000},
	"factory": {"size": 22.0, "hp": 700.0, "r": 10.0, "pts": 400},
	"fuel": {"size": 12.0, "hp": 80.0, "r": 6.0, "pts": 60, "boom": 18.0},
	"power": {"size": 12.0, "hp": 300.0, "r": 6.0, "pts": 150},
	"radar": {"size": 9.0, "hp": 250.0, "r": 4.5, "pts": 150},
	"ammo": {"size": 16.0, "hp": 200.0, "r": 8.0, "pts": 100, "drop": "missile"},
	"wall": {"size": 14.0, "hp": 400.0, "r": 5.0, "pts": 20},
}

var noise := FastNoiseLite.new()
var rng := RandomNumberGenerator.new()
var player: Node3D
var player_hp := 150.0
var player_max := 150.0
var yaw := 0.0
var vel := Vector3.ZERO
var units: Array = []       # Array of Node3D with meta data (enemies + buildings)
var props: Array = []       # indestructible city buildings: meta "half" (Vector2) and "h" (height)
var shots: Array = []       # Array of Dictionary
var pickups: Array = []     # Array of Node3D
var weapons := {}           # name -> ammo (-1 unlimited)
var weapon := "shell"
var weapon_btns := {}
var fire_cd := 0.0
var firing := false
var score := 0
var done := false
var hq: Node3D
var factory: Node3D
var spawn_cd := 10.0
var cam: Camera3D
var shake := 0.0
var t := 0.0
var diff := 1.0
var stage := 1            # 1..3
var slow_t := 0.0         # player frozen time
var burn_t := 0.0         # player burning time

# HUD
var hud: CanvasLayer
var hp_bar: ProgressBar
var lbl_weapon: Label
var lbl_info: Label
var lbl_msg: Label
var msg_time := 0.0
var joy_base: Control
var joy_knob: Control
var joy_touch := -1
var joy_vec := Vector2.ZERO
var fire_touch := -1
var btn_fire: Control
var aim_base: Control
var aim_knob: Control
var aim_touch := -1
var aim_vec := Vector2.ZERO
var crosshair: Node3D
var cross_mat: StandardMaterial3D

var glow_mats := {}

# ---- online co-op (see coop.gd); empty when playing solo
var coop: Node = null
var guest := false            # this phone mirrors the host's battle
var ally: Node3D              # the friend's tank as seen on this phone
var ally_alive := true
var ally_target := Vector3.ZERO
var ally_yaw := 0.0
var next_id := 0
var guest_hurt := 0.0         # host: total damage dealt to the guest so far
var guest_hurt_seen := 0.0    # guest: how much of that is already applied
var dmg_sent := {}            # guest: total damage this phone did to each unit id
var dmg_applied := {}         # host: guest damage already applied per unit id
var fire_ev: Array = []       # recent "who fired at whom" events, for the other phone's eyes
var ev_seq := 0
var ev_seen := 0
var taken: Array = []         # guest: pickup ids collected here
var dead_t := 0.0             # respawn countdown after this tank is destroyed
var remote_score := 0


func _ready() -> void:
	rng.randomize()
	stage = clampi(Game.level, 1, Game.MAX_STAGE)
	if not Game.coop.is_empty():
		# both phones build the identical map and enemy base from the room seed
		rng.seed = int(Game.coop["seed"])
		stage = int(Game.coop["stage"])
		guest = not bool(Game.coop["host"])
	diff = 1.0 + 0.2 * (stage - 1)
	noise.seed = 7 + Game.level
	noise.frequency = 0.008
	noise.fractal_octaves = 3
	_build_world()
	_build_player()
	_build_base()
	_build_city()
	_build_hud()
	weapons = {"shell": -1}
	_update_weapon_label()
	flash("DESTROY THE ENEMY HQ!", 3.5)
	if not Game.coop.is_empty():
		_coop_start()


# ---------------------------------------------------------------- world

func height(_x: float, _z: float) -> float:
	return 0.0


func _build_world() -> void:
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var ps := ProceduralSkyMaterial.new()
	ps.sky_top_color = Color(0.18, 0.32, 0.6)
	ps.sky_horizon_color = Color(0.75, 0.55, 0.45)
	ps.ground_horizon_color = Color(0.5, 0.4, 0.35)
	ps.ground_bottom_color = Color(0.2, 0.18, 0.16)
	sky.sky_material = ps
	e.sky = sky
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color(0.95, 0.92, 0.9)
	e.ambient_light_energy = 0.4
	e.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	e.tonemap_exposure = 0.8
	e.fog_enabled = true
	e.fog_light_color = Color(0.7, 0.6, 0.55)
	e.fog_density = 0.0012
	env.environment = e
	add_child(env)

	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-52, 35, 0)
	sun.light_energy = 0.9
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 75.0
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	add_child(sun)

	_build_city_ground()

	cam = Camera3D.new()
	cam.fov = 55.0
	cam.far = 260.0
	add_child(cam)


func _ground_color(x: float, z: float, y: float) -> Color:
	var base_d := Vector2(x, z - 110.0).length()
	var v := noise.get_noise_2d(x * 4.0, z * 4.0) * 0.08
	var c: Color
	if base_d < 60.0:
		c = Color(0.3, 0.29, 0.27)   # concrete base ground
	elif y > 5.0:
		c = Color(0.36, 0.3, 0.24)  # rocky hills
	elif y < -4.0:
		c = Color(0.42, 0.34, 0.22)  # dry valleys
	else:
		c = Color(0.2, 0.32, 0.12)   # grass
	return Color(c.r + v, c.g + v, c.b + v)


# ---------------------------------------------------------------- player

func _build_player() -> void:
	player = Node3D.new()
	var m := Game.make_model("hover_tank", 7.0)
	m.name = "Model"
	player.add_child(m)
	# blue hover glow under the tank
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.3, 0.7, 1.0)
	glow.light_energy = 2.5
	glow.omni_range = 7.0
	glow.position = Vector3(0, 0.3, 0)
	player.add_child(glow)
	var jets := CPUParticles3D.new()
	jets.amount = 40
	jets.lifetime = 0.35
	jets.direction = Vector3.DOWN
	jets.spread = 25.0
	jets.initial_velocity_min = 4.0
	jets.initial_velocity_max = 7.0
	jets.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	jets.emission_box_extents = Vector3(2.2, 0.1, 2.6)
	jets.scale_amount_min = 0.25
	jets.scale_amount_max = 0.45
	jets.mesh = _glow_quad(Color(0.4, 0.8, 1.0))
	jets.position = Vector3(0, 0.6, 0)
	player.add_child(jets)
	player.position = Vector3(-20, 0, -170)
	add_child(player)


func _glow_quad(col: Color) -> QuadMesh:
	var q := QuadMesh.new()
	q.size = Vector2.ONE
	q.material = _glow_mat(col)
	return q


func _glow_mat(col: Color) -> StandardMaterial3D:
	var key := col.to_html()
	if glow_mats.has(key):
		return glow_mats[key]
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.albedo_color = col
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	glow_mats[key] = m
	return m


var _dot_tex: ImageTexture
func _soft_dot() -> ImageTexture:
	if _dot_tex != null:
		return _dot_tex
	var img := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	for y in 64:
		for x in 64:
			var d := Vector2(x - 31.5, y - 31.5).length() / 32.0
			var a := clampf(1.0 - d, 0.0, 1.0)
			img.set_pixel(x, y, Color(1, 1, 1, a * a))
	_dot_tex = ImageTexture.create_from_image(img)
	return _dot_tex


# ---------------------------------------------------------------- enemy base

func _spawn(kind: String, pos: Vector2, facing := PI) -> Node3D:
	if not ResourceLoader.exists("res://models/%s.glb" % kind):
		return null
	var k: Dictionary = KINDS[kind]
	var u := Node3D.new()
	u.add_child(Game.make_model(kind, k["size"], VIEW_DIST))
	u.position = Vector3(pos.x, height(pos.x, pos.y) + float(k.get("fly", 0.0)), pos.y)
	u.rotation.y = facing
	u.set_meta("kind", kind)
	u.set_meta("hp", float(k["hp"]) * diff)
	u.set_meta("max", float(k["hp"]) * diff)
	u.set_meta("cd", rng.randf_range(0.5, 2.0))
	u.set_meta("frozen", 0.0)
	u.set_meta("id", next_id)
	next_id += 1
	add_child(u)
	units.append(u)
	return u


func _build_base() -> void:
	var b := Vector2(0, 110)
	hq = _spawn("hq", b)
	factory = _spawn("factory", b + Vector2(-38, -10))
	_spawn("power", b + Vector2(36, -6))
	_spawn("radar", b + Vector2(30, 22))
	_spawn("ammo", b + Vector2(-34, 26))
	for p in [Vector2(-18, -40), Vector2(22, -38), Vector2(-50, -35)]:
		_spawn("fuel", b + p)
	for i in 7:
		var x := -48.0 + i * 16.0
		if absf(x) > 8.0:
			_spawn("wall", b + Vector2(x, -52), 0.0)
	for p in [Vector2(-10, -60), Vector2(10, -60), Vector2(-55, -20), Vector2(55, -20), Vector2(0, 45)]:
		_spawn("turret", b + p)
	for p in [Vector2(-30, -62), Vector2(30, -62)]:
		_spawn("bunker", b + p)
	for p in [Vector2(-60, 40), Vector2(60, 40), Vector2(-62, -50), Vector2(62, -50)]:
		_spawn("watchtower", b + p)
	if stage >= 2:
		# second wall ring and more guns
		for i in 9:
			var x := -64.0 + i * 16.0
			if absf(x) > 8.0:
				_spawn("wall", b + Vector2(x, -78), 0.0)
		for p in [Vector2(-25, -85), Vector2(25, -85), Vector2(-70, 0), Vector2(70, 0)]:
			_spawn("turret", b + p)
		_spawn("bunker", b + Vector2(0, -92))
	if stage >= 3:
		for z in [-40.0, -10.0, 20.0]:
			_spawn("wall", b + Vector2(-72, z), PI * 0.5)
			_spawn("wall", b + Vector2(72, z), PI * 0.5)
		for p in [Vector2(-45, -100), Vector2(45, -100), Vector2(-20, 60), Vector2(20, 60), Vector2(-80, 30), Vector2(80, 30)]:
			_spawn("turret", b + p)
		for p in [Vector2(-50, -88), Vector2(50, -88)]:
			_spawn("bunker", b + p)
	# defenders spread over the map: more tanks every stage
	var defenders := ["scout_buggy", "scout_buggy", "enemy_tank", "enemy_tank", "missile_truck", "walker"]
	var extra: int = [0, 5, 10][stage - 1]
	for i in extra:
		defenders.append(["enemy_tank", "enemy_tank", "scout_buggy", "missile_truck", "walker"][i % 5])
	for d in defenders:
		var p := Vector2(rng.randf_range(-120, 120), rng.randf_range(-60, 70))
		_spawn(d, p)
	# helicopters only on the hard stages: parked on pads inside the base
	var pads: Array = [[], [Vector2(-18, 20)], [Vector2(-18, 20), Vector2(18, 28)]][stage - 1]
	for pad in pads:
		var h := _spawn("helicopter", BASE + pad)
		if h:
			h.set_meta("parked", true)
			h.position.y = height(h.position.x, h.position.z)
	# weapon pickups along the way
	_spawn_pickup("mgun", Vector2(-20, -140))
	_spawn_pickup("freeze", Vector2(-80, -110))
	_spawn_pickup("napalm", Vector2(40, -60))
	_spawn_pickup("electric", Vector2(-140, 20))
	_spawn_pickup("missile", Vector2(40, -150))
	_spawn_pickup("mega", Vector2(100, -20))
	for hp in [Vector2(-20, -40), Vector2(-80, 0), Vector2(100, -100), Vector2(160, 30)]:
		_spawn_pickup("health", hp)


func _flying(u: Node3D) -> bool:
	return KINDS[u.get_meta("kind")].has("fly") and not u.get_meta("parked", false)


## An enemy that gets hit (and its friends nearby) hunts the player down.
func _alert(u: Node3D) -> void:
	if u.get_meta("alert", false):
		return
	u.set_meta("alert", true)
	u.set_meta("parked", false)
	for o: Node3D in units:
		if o != u and KINDS[o.get_meta("kind")].has("rng") and (o.position - u.position).length() < 30.0:
			o.set_meta("alert", true)
			o.set_meta("parked", false)


func _spawn_pickup(kind: String, pos: Vector2) -> void:
	var p := Node3D.new()
	var col: Color = Color(0.3, 1.0, 0.4) if kind == "health" else Game.WEAPONS[kind]["color"]
	var ring := CPUParticles3D.new()
	ring.amount = 24
	ring.lifetime = 1.2
	ring.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	ring.emission_ring_radius = 1.8
	ring.emission_ring_inner_radius = 1.6
	ring.emission_ring_height = 0.1
	ring.emission_ring_axis = Vector3.UP
	ring.direction = Vector3.UP
	ring.spread = 5.0
	ring.gravity = Vector3.ZERO
	ring.initial_velocity_min = 1.5
	ring.initial_velocity_max = 2.5
	ring.scale_amount_min = 0.4
	ring.scale_amount_max = 0.6
	ring.mesh = _glow_quad(col)
	p.add_child(ring)
	var tex := Game.icon(kind)
	if tex != null:
		var spr := Sprite3D.new()
		spr.texture = tex
		spr.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		spr.pixel_size = 4.5 / maxf(tex.get_width(), 1.0)
		spr.position.y = 4.5
		spr.no_depth_test = true
		p.add_child(spr)
	else:
		var lbl := Label3D.new()
		lbl.text = "+20% HEALTH" if kind == "health" else Game.WEAPONS[kind]["name"]
		lbl.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		lbl.font_size = 140
		lbl.outline_size = 28
		lbl.modulate = col.lightened(0.3)
		lbl.position.y = 4.6
		lbl.no_depth_test = true
		p.add_child(lbl)
	p.position = Vector3(pos.x, height(pos.x, pos.y), pos.y)
	p.set_meta("kind", kind)
	p.set_meta("id", next_id)
	next_id += 1
	add_child(p)
	pickups.append(p)


# ---------------------------------------------------------------- HUD

func _build_hud() -> void:
	hud = CanvasLayer.new()
	add_child(hud)
	var top := HBoxContainer.new()
	top.position = Vector2(20, 14)
	top.add_theme_constant_override("separation", 14)
	hud.add_child(top)
	hp_bar = ProgressBar.new()
	hp_bar.custom_minimum_size = Vector2(300, 30)
	hp_bar.show_percentage = false
	var fg := StyleBoxFlat.new()
	fg.bg_color = Color(0.3, 0.95, 0.35)
	fg.set_corner_radius_all(8)
	var bgs := StyleBoxFlat.new()
	bgs.bg_color = Color(0, 0, 0, 0.55)
	bgs.set_corner_radius_all(8)
	hp_bar.add_theme_stylebox_override("fill", fg)
	hp_bar.add_theme_stylebox_override("background", bgs)
	top.add_child(hp_bar)
	lbl_weapon = _hud_label("", 26, Color(1, 0.9, 0.4))
	top.add_child(lbl_weapon)
	lbl_info = _hud_label("", 22, Color(0.85, 0.9, 1.0))
	lbl_info.position = Vector2(20, 54)
	hud.add_child(lbl_info)
	lbl_msg = _hud_label("", 44, Color(1, 1, 1))
	lbl_msg.anchor_left = 0.0
	lbl_msg.anchor_right = 1.0
	lbl_msg.offset_top = 150
	lbl_msg.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	hud.add_child(lbl_msg)

	var back := preload("res://scripts/main.gd").make_button("MENU", func(): _end(false, true), Color(0.35, 0.35, 0.5))
	back.anchor_left = 1.0
	back.anchor_right = 1.0
	back.offset_left = -140
	back.offset_right = -16
	back.offset_top = 14
	back.offset_bottom = 66
	back.add_theme_font_size_override("font_size", 22)
	hud.add_child(back)

	# virtual joystick (left) and fire / weapon buttons (right)
	joy_base = _circle(190.0, Color(0, 0, 0, 0.3))
	joy_base.anchor_top = 1.0
	joy_base.anchor_bottom = 1.0
	joy_base.offset_left = 50
	joy_base.offset_right = 240
	joy_base.offset_top = -250
	joy_base.offset_bottom = -60
	hud.add_child(joy_base)
	joy_knob = _circle(80.0, Color(1, 1, 1, 0.6))
	joy_knob.position = Vector2(55, 55)
	joy_base.add_child(joy_knob)

	# right stick: turn the tank / aim. Pushing it far also fires.
	aim_base = _circle(190.0, Color(0.3, 0, 0, 0.3))
	aim_base.anchor_left = 1.0
	aim_base.anchor_right = 1.0
	aim_base.anchor_top = 1.0
	aim_base.anchor_bottom = 1.0
	aim_base.offset_left = -240
	aim_base.offset_right = -50
	aim_base.offset_top = -250
	aim_base.offset_bottom = -60
	hud.add_child(aim_base)
	aim_knob = _circle(80.0, Color(1.0, 0.4, 0.3, 0.55))
	aim_knob.position = Vector2(55, 55)
	aim_base.add_child(aim_knob)
	# fire button above the aim stick (fire without turning)
	btn_fire = _circle(110.0, Color(1.0, 0.3, 0.2, 0.5))
	btn_fire.anchor_left = 1.0
	btn_fire.anchor_right = 1.0
	btn_fire.anchor_top = 1.0
	btn_fire.anchor_bottom = 1.0
	btn_fire.offset_left = -200
	btn_fire.offset_right = -90
	btn_fire.offset_top = -390
	btn_fire.offset_bottom = -280
	hud.add_child(btn_fire)
	var fl := _hud_label("FIRE", 26, Color.WHITE)
	fl.size = Vector2(110, 110)
	fl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	fl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	btn_fire.add_child(fl)
	var hint_l := _hud_label("MOVE", 18, Color(1, 1, 1, 0.7))
	hint_l.position = Vector2(0, -26)
	hint_l.size = Vector2(190, 24)
	hint_l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	joy_base.add_child(hint_l)
	var hint_r := _hud_label("AIM", 18, Color(1, 1, 1, 0.7))
	hint_r.position = Vector2(0, -26)
	hint_r.size = Vector2(190, 24)
	hint_r.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	aim_base.add_child(hint_r)
	_build_crosshair()

	# weapon bar: every weapon, lit when the player has ammo for it
	var bar := HBoxContainer.new()
	bar.anchor_left = 0.5
	bar.anchor_right = 0.5
	bar.anchor_top = 1.0
	bar.anchor_bottom = 1.0
	bar.offset_left = -330
	bar.offset_right = 330
	bar.offset_top = -112
	bar.offset_bottom = -14
	bar.alignment = BoxContainer.ALIGNMENT_CENTER
	bar.add_theme_constant_override("separation", 8)
	hud.add_child(bar)
	for w in Game.WEAPON_ORDER:
		# icon only, no box; hidden until the weapon's icon art exists
		var b := TextureButton.new()
		b.custom_minimum_size = Vector2(88, 88)
		b.ignore_texture_size = true
		b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
		b.texture_normal = Game.icon(w)
		b.visible = b.texture_normal != null
		b.pivot_offset = Vector2(44, 44)
		b.focus_mode = Control.FOCUS_NONE
		b.pressed.connect(_select_weapon.bind(w))
		var cnt := _hud_label("", 18, Color.WHITE)
		cnt.position = Vector2(0, 70)
		cnt.size = Vector2(88, 24)
		cnt.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		cnt.name = "Count"
		b.add_child(cnt)
		bar.add_child(b)
		weapon_btns[w] = b


func _hud_label(txt: String, size: int, col: Color) -> Label:
	var l := Label.new()
	l.text = txt
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.add_theme_color_override("font_outline_color", Color(0, 0, 0, 0.85))
	l.add_theme_constant_override("outline_size", 8)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return l


func _circle(d: float, col: Color) -> Panel:
	var p := Panel.new()
	p.custom_minimum_size = Vector2(d, d)
	p.size = Vector2(d, d)
	var sb := StyleBoxFlat.new()
	sb.bg_color = col
	sb.set_corner_radius_all(int(d / 2))
	sb.border_color = Color(1, 1, 1, 0.5)
	sb.set_border_width_all(3)
	p.add_theme_stylebox_override("panel", sb)
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return p


func _input(event: InputEvent) -> void:
	var w := get_viewport().get_visible_rect().size.x
	if event is InputEventScreenTouch:
		var e := event as InputEventScreenTouch
		if e.pressed:
			if Rect2(btn_fire.global_position, btn_fire.size).grow(25).has_point(e.position):
				fire_touch = e.index
				firing = true
			elif e.position.y > 120 and e.position.x < w * 0.4:
				joy_touch = e.index
				_update_joy(e.position)
			elif e.position.y > 120 and e.position.x > w * 0.6:
				aim_touch = e.index
				_update_aim(e.position)
		else:
			if e.index == joy_touch:
				joy_touch = -1
				joy_vec = Vector2.ZERO
				joy_knob.position = Vector2(55, 55)
			if e.index == aim_touch:
				aim_touch = -1
				aim_vec = Vector2.ZERO
				aim_knob.position = Vector2(55, 55)
			if e.index == fire_touch:
				fire_touch = -1
				firing = false
	elif event is InputEventScreenDrag:
		var d := event as InputEventScreenDrag
		if d.index == joy_touch:
			_update_joy(d.position)
		elif d.index == aim_touch:
			_update_aim(d.position)


func _update_joy(p: Vector2) -> void:
	var c := joy_base.global_position + joy_base.size * 0.5
	var v := (p - c) / 95.0
	if v.length() > 1.0:
		v = v.normalized()
	joy_vec = v
	joy_knob.position = Vector2(55, 55) + v * 70.0


func _update_aim(p: Vector2) -> void:
	var c := aim_base.global_position + aim_base.size * 0.5
	var v := (p - c) / 95.0
	if v.length() > 1.0:
		v = v.normalized()
	aim_vec = v
	aim_knob.position = Vector2(55, 55) + v * 70.0


func _build_crosshair() -> void:
	crosshair = Node3D.new()
	cross_mat = StandardMaterial3D.new()
	cross_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	cross_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	cross_mat.no_depth_test = true
	cross_mat.albedo_color = Color(0.3, 1.0, 0.4, 0.9)
	var im := ImmediateMesh.new()
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, cross_mat)
	# ring
	var segs := 40
	for i in segs:
		var a0 := TAU * i / segs
		var a1 := TAU * (i + 1) / segs
		var p0 := Vector3(cos(a0), 0, sin(a0))
		var p1 := Vector3(cos(a1), 0, sin(a1))
		im.surface_add_vertex(p0 * 1.7); im.surface_add_vertex(p0 * 2.0); im.surface_add_vertex(p1 * 2.0)
		im.surface_add_vertex(p0 * 1.7); im.surface_add_vertex(p1 * 2.0); im.surface_add_vertex(p1 * 1.7)
	# four ticks
	for d in [Vector3(1, 0, 0), Vector3(-1, 0, 0), Vector3(0, 0, 1), Vector3(0, 0, -1)]:
		var side: Vector3 = Vector3(-d.z, 0, d.x) * 0.15
		var a: Vector3 = d * 0.6
		var b: Vector3 = d * 2.6
		im.surface_add_vertex(a - side); im.surface_add_vertex(b - side); im.surface_add_vertex(b + side)
		im.surface_add_vertex(a - side); im.surface_add_vertex(b + side); im.surface_add_vertex(a + side)
	im.surface_end()
	var mi := MeshInstance3D.new()
	mi.mesh = im
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	crosshair.add_child(mi)
	add_child(crosshair)


func flash(txt: String, dur := 2.0) -> void:
	lbl_msg.text = txt
	msg_time = dur


func _update_weapon_label() -> void:
	var a: int = weapons[weapon]
	lbl_weapon.text = Game.WEAPONS[weapon]["name"] + ("" if a < 0 else "  x%d" % a)
	for w in weapon_btns:
		var b: TextureButton = weapon_btns[w]
		var n: int = int(weapons.get(w, 0))
		var have := n != 0
		(b.get_node("Count") as Label).text = "" if not have else ("∞" if n < 0 else str(n))
		b.disabled = not have
		b.modulate = Color(1, 1, 1, 1) if have else Color(0.35, 0.35, 0.35, 0.6)
		b.scale = Vector2.ONE * (1.18 if w == weapon else 1.0)


func _select_weapon(w: String) -> void:
	if int(weapons.get(w, 0)) != 0:
		weapon = w
		_update_weapon_label()


func _next_weapon() -> void:
	var order: Array = Game.WEAPON_ORDER.filter(func(w): return weapons.has(w))
	var i := order.find(weapon)
	weapon = order[(i + 1) % order.size()]
	_update_weapon_label()


# ---------------------------------------------------------------- game loop

func _process(dt: float) -> void:
	t += dt
	if msg_time > 0.0:
		msg_time -= dt
		if msg_time <= 0.0:
			lbl_msg.text = ""
	if done:
		_update_shots(dt)
		_update_camera(dt)
		return
	if coop:
		_coop_tick(dt)
	if dead_t > 0.0:
		_respawn_tick(dt)
	else:
		_update_player(dt)
	if guest:
		_guest_units(dt)
	else:
		_update_units(dt)
	_update_shots(dt)
	_update_pickups(dt)
	_update_camera(dt)
	hp_bar.value = player_hp / player_max * 100.0
	var left := units.filter(func(u): return KINDS[u.get_meta("kind")].has("spd")).size()
	lbl_info.text = "Score %d   Enemies %d" % [remote_score if guest else score, left]


func _update_player(dt: float) -> void:
	var mv := Vector3(-joy_vec.x, 0, -joy_vec.y)
	# keyboard (testing on PC)
	var kx := Input.get_axis("ui_right", "ui_left")
	var kz := Input.get_axis("ui_down", "ui_up")
	if kx != 0.0 or kz != 0.0:
		mv = Vector3(kx, 0, kz).limit_length(1.0)
	if Input.is_key_pressed(KEY_SPACE):
		firing = true
	var spd := 22.0
	if slow_t > 0.0:
		slow_t -= dt
		spd = 0.0
		if slow_t <= 0.0:
			_set_ice(player, false)
	if burn_t > 0.0:
		burn_t -= dt
		_hurt_player(4.0 * dt)
	player.get_node("Model").scale = Vector3.ONE
	vel = vel.lerp(mv * spd, 1.0 - exp(-4.0 * dt))
	var np := player.position + vel * dt
	np.x = clampf(np.x, -MAP, MAP)
	np.z = clampf(np.z, -MAP, MAP)
	# push out of buildings / static units
	for u: Node3D in units:
		var r: float = KINDS[u.get_meta("kind")]["r"]
		if r <= 0.0 or _flying(u):
			continue
		var d := Vector2(np.x - u.position.x, np.z - u.position.z)
		var minr := r + 3.0
		if d.length() < minr and d.length() > 0.01:
			var push := d.normalized() * minr
			np.x = u.position.x + push.x
			np.z = u.position.z + push.y
	var pp := _push_props(Vector2(np.x, np.z), 3.0)
	np.x = pp.x
	np.z = pp.y
	var hover := 1.2 + sin(t * 3.0) * 0.15
	np.y = lerpf(player.position.y, height(np.x, np.z) + hover, 1.0 - exp(-10.0 * dt))
	player.position = np
	# right stick turns the tank; otherwise keep the current heading
	var want := yaw
	if aim_vec.length() > 0.2:
		want = atan2(-aim_vec.x, -aim_vec.y)
	var kaim := Input.get_axis("ui_page_down", "ui_page_up")
	if kaim != 0.0:
		want = yaw + kaim * 3.0 * dt
	yaw = lerp_angle(yaw, want, 1.0 - exp(-9.0 * dt))
	var tgt := _aim_target()
	_update_crosshair(tgt)
	player.rotation.y = yaw
	player.get_node("Model").rotation.z = clampf(-vel.dot(player.basis.x) * 0.012, -0.2, 0.2)
	fire_cd -= dt
	var shooting := firing or aim_vec.length() > 0.75
	_flamethrower(shooting and weapon == "napalm" and int(weapons.get("napalm", 0)) != 0 and not done)
	if shooting and fire_cd <= 0.0:
		_player_fire(tgt)


## Target closest to where the barrel points (small aim-assist cone).
func _aim_target() -> Node3D:
	var fwd := Vector2(sin(yaw), cos(yaw))
	var best: Node3D = null
	var best_score := 1e9
	for u: Node3D in units:
		var d := Vector2(u.position.x - player.position.x, u.position.z - player.position.z)
		var dist := d.length()
		if dist > PLAYER_RANGE or dist < 0.1:
			continue
		var flying: bool = _flying(u)
		var ang := absf(fwd.angle_to(d / dist))
		if ang > (0.35 if flying else 0.2):
			continue
		var score := ang * 60.0 + dist
		if score < best_score and (flying or _clear_line(player.position + Vector3.UP * 2.0, u.position + Vector3.UP * 2.0, u)):
			best_score = score
			best = u
	return best


func _update_crosshair(tgt: Node3D) -> void:
	var p: Vector3
	if tgt != null:
		p = tgt.position
		cross_mat.albedo_color = Color(1.0, 0.25, 0.2, 0.95)
		crosshair.scale = Vector3.ONE * (1.6 + 0.1 * sin(t * 10.0))
	else:
		var fwd := Vector3(sin(yaw), 0, cos(yaw))
		var dist := 30.0
		# stop at the first building in the way
		for i in range(4, 31, 2):
			var q := player.position + fwd * float(i)
			q.y = 2.0
			if _inside_prop(q):
				dist = float(i)
				break
		p = player.position + fwd * dist
		cross_mat.albedo_color = Color(0.3, 1.0, 0.4, 0.85)
		crosshair.scale = Vector3.ONE * 1.2
	crosshair.position = Vector3(p.x, 0.3, p.z)
	crosshair.rotation.y = t * 0.8


func _best_target(rng_max: float) -> Node3D:
	var best: Node3D = null
	var best_d := rng_max
	for u: Node3D in units:
		var d := (u.position - player.position).length()
		if KINDS[u.get_meta("kind")]["r"] <= 0.0:
			d += 25.0   # prefer real targets over walls
		if d < best_d:
			best_d = d
			best = u
	return best


func _player_fire(tgt: Node3D) -> void:
	var w: Dictionary = Game.WEAPONS[weapon]
	var a: int = weapons[weapon]
	if a == 0:
		flash("OUT OF AMMO", 1.0)
		weapon = "shell"
		_update_weapon_label()
		return
	fire_cd = w["rate"]
	if a > 0:
		weapons[weapon] = a - 1
		_update_weapon_label()
	var fwd := Vector3(sin(yaw), 0, cos(yaw))
	var muzzle := player.position + fwd * 4.0 + Vector3.UP * 2.2
	var aim := fwd
	if tgt != null:
		aim = (tgt.position + Vector3.UP * 2.0 - muzzle).normalized()
	match weapon:
		"electric":
			_zap(muzzle, tgt, w)
		"napalm":
			for i in 2:
				var spread := aim.rotated(Vector3.UP, rng.randf_range(-0.12, 0.12))
				_shot(muzzle, spread * w["speed"], w, true, null, 0.7)
		"missile":
			_shot(muzzle + Vector3.UP, (aim + Vector3.UP * 0.4).normalized() * w["speed"], w, true, tgt)
		_:
			_shot(muzzle, aim * w["speed"], w, true)
	if coop and guest:
		# let the host phone draw this shot coming out of our tank
		var tp := muzzle + aim * 40.0 if tgt == null else tgt.position + Vector3.UP * 2.0
		ev_seq += 1
		fire_ev.append([ev_seq, weapon, snappedf(tp.x, 0.1), snappedf(tp.y, 0.1), snappedf(tp.z, 0.1)])
		if fire_ev.size() > 8:
			fire_ev.pop_front()


## Electric beam: while the trigger is held a lightning beam stays locked on one enemy,
## draining its health. A shocked vehicle keeps moving but panics and runs away from
## the player, so the player has to chase it and keep the beam on it to finish it.
func _zap(from: Vector3, tgt: Node3D, w: Dictionary) -> void:
	var target := tgt
	if target == null or not units.has(target):
		target = null
		var fwd := Vector2(sin(yaw), cos(yaw))
		var bd := 45.0
		for u: Node3D in units:
			var d := Vector2(u.position.x - from.x, u.position.z - from.z)
			var dist := d.length()
			if dist < bd and dist > 0.1 and absf(fwd.angle_to(d / dist)) < 0.6:
				bd = dist
				target = u
	if target == null:
		_bolt(from, from + Vector3(sin(yaw), 0, cos(yaw)) * 25.0, w["color"])
		return
	_bolt(from, target.position + Vector3.UP * 2.5, w["color"])
	if KINDS[target.get_meta("kind")].has("spd"):
		target.set_meta("shocked", 1.6)
	_damage(target, w["dmg"])


func _lightning(from: Vector3, w: Dictionary) -> void:
	var hit: Array = []
	var cur := from
	for i in 4:
		var best: Node3D = null
		var bd := 45.0 if i == 0 else 25.0
		for u: Node3D in units:
			if hit.has(u):
				continue
			var d := (u.position - cur).length()
			if d < bd:
				bd = d
				best = u
		if best == null:
			break
		var to := best.position + Vector3.UP * 2.5
		_bolt(cur, to, w["color"])
		hit.append(best)
		_damage(best, w["dmg"])
		cur = to
	if hit.is_empty():
		_bolt(from, from + Vector3(sin(yaw), 0, cos(yaw)) * 25.0, w["color"])


func _bolt(a: Vector3, b: Vector3, col: Color) -> void:
	# glowing jagged ribbon (core + glow) with branches, flickers twice
	for flick in 3:
		var im := ImmediateMesh.new()
		var mi := MeshInstance3D.new()
		mi.mesh = im
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var glow := StandardMaterial3D.new()
		glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		glow.cull_mode = BaseMaterial3D.CULL_DISABLED
		glow.albedo_color = Color(col.r, col.g, col.b, 0.55)
		var core := glow.duplicate()
		core.albedo_color = Color(1, 1, 1, 1)
		var pts := _bolt_points(a, b, 12, 1.4)
		_ribbon(im, pts, 0.9, glow)
		_ribbon(im, pts, 0.22, core)
		for br in 2:
			var i0 := rng.randi_range(2, pts.size() - 3)
			var end: Vector3 = pts[i0] + Vector3(rng.randf_range(-1, 1), rng.randf_range(-0.3, 1), rng.randf_range(-1, 1)).normalized() * rng.randf_range(3.0, 6.0)
			var bp := _bolt_points(pts[i0], end, 5, 0.8)
			_ribbon(im, bp, 0.45, glow)
			_ribbon(im, bp, 0.1, core)
		add_child(mi)
		var t0 := 0.05 * flick
		get_tree().create_timer(t0 + 0.07).timeout.connect(mi.queue_free)
		if flick > 0:
			mi.visible = false
			get_tree().create_timer(t0).timeout.connect(func(): if is_instance_valid(mi): mi.visible = true)
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 6.0
	l.omni_range = 16.0
	l.position = b
	add_child(l)
	get_tree().create_timer(0.2).timeout.connect(l.queue_free)
	_sparks(b, col)


func _bolt_points(a: Vector3, b: Vector3, segs: int, jag: float) -> Array:
	var pts := []
	for i in segs + 1:
		var p := a.lerp(b, float(i) / segs)
		if i > 0 and i < segs:
			p += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * jag
		pts.append(p)
	return pts


func _ribbon(im: ImmediateMesh, pts: Array, width: float, mat: Material) -> void:
	var camp := cam.global_position
	im.surface_begin(Mesh.PRIMITIVE_TRIANGLES, mat)
	for i in pts.size() - 1:
		var p0: Vector3 = pts[i]
		var p1: Vector3 = pts[i + 1]
		var side := (p1 - p0).cross(camp - p0).normalized() * width * 0.5
		im.surface_add_vertex(p0 - side); im.surface_add_vertex(p0 + side); im.surface_add_vertex(p1 + side)
		im.surface_add_vertex(p0 - side); im.surface_add_vertex(p1 + side); im.surface_add_vertex(p1 - side)
	im.surface_end()


func _sparks(p: Vector3, col: Color) -> void:
	var sp := CPUParticles3D.new()
	sp.one_shot = true
	sp.explosiveness = 1.0
	sp.amount = 24
	sp.lifetime = 0.5
	sp.spread = 180.0
	sp.initial_velocity_min = 6.0
	sp.initial_velocity_max = 14.0
	sp.gravity = Vector3(0, -20, 0)
	sp.scale_amount_min = 0.2
	sp.scale_amount_max = 0.4
	sp.mesh = _glow_quad(col.lightened(0.4))
	sp.position = p
	add_child(sp)
	sp.emitting = true
	get_tree().create_timer(1.0).timeout.connect(sp.queue_free)


## Flame stream from the barrel while napalm is firing.
var flame: CPUParticles3D
func _flamethrower(on: bool) -> void:
	if flame == null:
		flame = CPUParticles3D.new()
		flame.amount = 140
		flame.lifetime = 0.75
		flame.local_coords = false
		flame.direction = Vector3(0, 0.05, 1)
		flame.spread = 9.0
		flame.gravity = Vector3(0, 4.0, 0)
		flame.initial_velocity_min = 30.0
		flame.initial_velocity_max = 40.0
		flame.damping_min = 12.0
		flame.damping_max = 22.0
		flame.scale_amount_min = 1.0
		flame.scale_amount_max = 1.8
		var curve := Curve.new()
		curve.add_point(Vector2(0, 0.3))
		curve.add_point(Vector2(0.5, 1.6))
		curve.add_point(Vector2(1, 2.4))
		flame.scale_amount_curve = curve
		var grad := Gradient.new()
		grad.set_color(0, Color(1, 1, 0.8, 1))
		grad.add_point(0.15, Color(1.0, 0.85, 0.2, 1))
		grad.add_point(0.45, Color(1.0, 0.35, 0.05, 0.9))
		grad.add_point(0.75, Color(0.6, 0.1, 0.02, 0.5))
		grad.set_color(grad.get_point_count() - 1, Color(0.15, 0.1, 0.1, 0.0))
		flame.color_ramp = grad
		flame.mesh = _glow_quad(Color.WHITE)
		flame.position = Vector3(0, 2.2, 4.0)
		player.add_child(flame)
		var fl := OmniLight3D.new()
		fl.name = "FlameLight"
		fl.light_color = Color(1.0, 0.5, 0.1)
		fl.light_energy = 0.0
		fl.omni_range = 18.0
		fl.position = Vector3(0, 2.5, 8.0)
		player.add_child(fl)
	flame.emitting = on
	(player.get_node("FlameLight") as OmniLight3D).light_energy = 5.0 if on else 0.0


func _fire_burst(p: Vector3) -> void:
	var f := CPUParticles3D.new()
	f.one_shot = true
	f.explosiveness = 0.7
	f.amount = 14
	f.lifetime = 1.0
	f.direction = Vector3.UP
	f.spread = 40.0
	f.initial_velocity_min = 2.0
	f.initial_velocity_max = 5.0
	f.gravity = Vector3(0, 3, 0)
	f.scale_amount_min = 1.2
	f.scale_amount_max = 2.4
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 0.9, 0.4, 1))
	grad.add_point(0.4, Color(1, 0.4, 0.05, 0.8))
	grad.set_color(grad.get_point_count() - 1, Color(0.2, 0.1, 0.1, 0))
	f.color_ramp = grad
	f.mesh = _glow_quad(Color.WHITE)
	f.position = p
	add_child(f)
	f.emitting = true
	get_tree().create_timer(1.5).timeout.connect(f.queue_free)


func _ice_burst(p: Vector3) -> void:
	var f := CPUParticles3D.new()
	f.one_shot = true
	f.explosiveness = 1.0
	f.amount = 30
	f.lifetime = 0.9
	f.spread = 180.0
	f.initial_velocity_min = 4.0
	f.initial_velocity_max = 10.0
	f.gravity = Vector3(0, -8, 0)
	f.scale_amount_min = 0.3
	f.scale_amount_max = 0.8
	f.mesh = _glow_quad(Color(0.7, 0.95, 1.0))
	f.position = p
	add_child(f)
	f.emitting = true
	get_tree().create_timer(1.3).timeout.connect(f.queue_free)


var _ice_mat: StandardMaterial3D
func _set_ice(u: Node3D, on: bool) -> void:
	if _ice_mat == null:
		_ice_mat = StandardMaterial3D.new()
		_ice_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_ice_mat.albedo_color = Color(0.75, 0.92, 1.0, 0.6)
		_ice_mat.emission_enabled = true
		_ice_mat.emission = Color(0.4, 0.8, 1.0)
		_ice_mat.emission_energy_multiplier = 0.6
		_ice_mat.metallic = 0.3
		_ice_mat.roughness = 0.1
		_ice_mat.rim_enabled = true
		_ice_mat.rim = 1.0
	for mi in u.find_children("*", "MeshInstance3D", true, false):
		if mi.get_parent() is CPUParticles3D:
			continue
		(mi as MeshInstance3D).material_overlay = _ice_mat if on else null
	var old := u.get_node_or_null("IceFx")
	if old:
		old.queue_free()
	if on:
		var sn := CPUParticles3D.new()
		sn.name = "IceFx"
		sn.amount = 16
		sn.lifetime = 1.2
		sn.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
		sn.emission_box_extents = Vector3(2.5, 1.5, 3.0)
		sn.direction = Vector3.UP
		sn.spread = 30.0
		sn.gravity = Vector3(0, 0.5, 0)
		sn.initial_velocity_min = 0.3
		sn.initial_velocity_max = 1.0
		sn.scale_amount_min = 0.25
		sn.scale_amount_max = 0.5
		sn.mesh = _glow_quad(Color(0.85, 0.97, 1.0))
		sn.position = Vector3(0, 2.0, 0)
		u.add_child(sn)


func _freeze_unit(u: Node3D, secs: float) -> void:
	var was: float = u.get_meta("frozen")
	u.set_meta("frozen", secs)
	if was <= 0.0:
		_set_ice(u, true)


func _shot(pos: Vector3, v: Vector3, w: Dictionary, mine: bool, homing: Node3D = null, life := 3.0) -> void:
	var n := Node3D.new()
	var wkind := ""
	for k in Game.WEAPONS:
		if Game.WEAPONS[k] == w:
			wkind = k
	if wkind == "" and w.has("effect"):
		wkind = w["effect"]
	if wkind == "napalm":
		n.position = pos
		add_child(n)
		shots.append({"node": n, "v": v, "dmg": w["dmg"], "splash": w["splash"], "mine": mine, "life": life,
			"homing": homing, "col": w["color"], "freeze": false, "effect": w.get("effect", ""), "kind": wkind, "quiet": true})
		return
	var q := MeshInstance3D.new()
	q.mesh = _glow_quad(w["color"])
	var s := 1.8 if w["splash"] < 10.0 else 3.5
	q.scale = Vector3.ONE * s
	n.add_child(q)
	var core := MeshInstance3D.new()
	core.mesh = _glow_quad(Color(1, 1, 1))
	core.scale = Vector3.ONE * s * 0.45
	n.add_child(core)
	n.position = pos
	add_child(n)
	shots.append({"node": n, "v": v, "dmg": w["dmg"] * (1.0 if mine else 1.0), "splash": w["splash"], "mine": mine,
		"life": life, "homing": homing, "col": w["color"], "freeze": w == Game.WEAPONS["freeze"], "effect": w.get("effect", ""), "kind": wkind})


func _is_cover(u: Node3D) -> bool:
	var k: Dictionary = KINDS[u.get_meta("kind")]
	return not k.has("spd") and float(k["r"]) >= 3.0


## True if nothing solid stands between a and b (2D check against building circles).
func _clear_line(a: Vector3, b: Vector3, ignore: Node3D = null) -> bool:
	if _props_block(a, b):
		return false
	var a2 := Vector2(a.x, a.z)
	var b2 := Vector2(b.x, b.z)
	for u: Node3D in units:
		if u == ignore or not _is_cover(u):
			continue
		var c := Vector2(u.position.x, u.position.z)
		var r: float = float(KINDS[u.get_meta("kind")]["r"]) * 0.85
		var cp := Geometry2D.get_closest_point_to_segment(c, a2, b2)
		if cp.distance_to(c) < r and cp.distance_to(a2) > r * 0.5:
			return false
	return true


func _update_shots(dt: float) -> void:
	for s in shots.duplicate():
		var n: Node3D = s["node"]
		s["life"] -= dt
		var h: Node3D = s["homing"]
		if h != null and is_instance_valid(h) and h.is_inside_tree():
			var want: Vector3 = (h.position + Vector3.UP * 2.0 - n.position).normalized() * s["v"].length()
			s["v"] = s["v"].lerp(want, 1.0 - exp(-3.5 * dt))
		n.position += s["v"] * dt
		var hit := false
		if s["mine"]:
			for u: Node3D in units:
				if _flying(u) and s.get("kind", "") != "missile":
					continue
				var r: float = maxf(KINDS[u.get_meta("kind")]["r"], 3.0)
				var c: Vector3 = u.position + Vector3.UP * 2.0
				if (n.position - c).length() < r:
					hit = true
					break
		else:
			if dead_t <= 0.0 and player.visible and (n.position - (player.position + Vector3.UP * 1.5)).length() < 3.2:
				hit = true
			elif ally != null and ally.visible and (n.position - (ally.position + Vector3.UP * 1.5)).length() < 3.2:
				hit = true
				s["on_ally"] = true
			else:
				for u: Node3D in units:
					if _is_cover(u) and Vector2(n.position.x - u.position.x, n.position.z - u.position.z).length() < float(KINDS[u.get_meta("kind")]["r"]) * 0.85 and n.position.y < u.position.y + float(u.get_child(0).get_meta("height", 8.0)):
						hit = true
						s["blocked"] = true
						break
		if n.position.y < height(n.position.x, n.position.z):
			hit = true
		elif not hit and _inside_prop(n.position):
			hit = true
			s["blocked"] = true
		if hit or s["life"] <= 0.0:
			if hit:
				_explode_shot(s)
			shots.erase(s)
			n.queue_free()


func _explode_shot(s: Dictionary) -> void:
	var p: Vector3 = s["node"].position
	var splash: float = s["splash"]
	if s.get("kind", "") == "napalm":
		_fire_burst(p)
	elif s.get("kind", "") == "freeze":
		_ice_burst(p)
	else:
		_explosion(p, splash * 0.6 + 1.0, s["col"])
	if s.get("cosmetic", false):
		return
	if s["mine"]:
		for u: Node3D in units.duplicate():
			if _flying(u) and s.get("kind", "") != "missile":
				continue
			var d := (u.position + Vector3.UP * 2.0 - p).length() - float(KINDS[u.get_meta("kind")]["r"])
			if d < splash:
				_damage(u, s["dmg"] * (1.0 if d < splash * 0.4 else 0.6))
				if s["freeze"] and KINDS[u.get_meta("kind")].has("spd"):
					_freeze_unit(u, 4.0)
		if splash > 15.0:
			shake = 1.2
	elif s.get("on_ally", false):
		_hurt_tank(ally, s["dmg"])
	elif not s.get("blocked", false):
		_hurt_player(s["dmg"])
		match s.get("effect", ""):
			"freeze":
				slow_t = 2.5
				_set_ice(player, true)
				_ice_burst(player.position + Vector3.UP * 2.0)
				flash("FROZEN!", 1.2)
			"napalm":
				burn_t = 3.0
				flash("BURNING!", 1.2)


func _hurt_player(d: float) -> void:
	if done:
		return
	player_hp -= d
	shake = maxf(shake, 0.35)
	if player_hp <= 0.0:
		player_hp = 0.0
		_explosion(player.position, 8.0, Color(1, 0.6, 0.2))
		player.visible = false
		if coop:
			# co-op: come back after a few seconds unless the friend is down too
			_flamethrower(false)
			firing = false
			dead_t = 6.0
			flash("TANK DOWN! RESPAWNING...", 3.0)
			if not guest and not ally_alive:
				_end(false)
		else:
			_end(false)


func _damage(u: Node3D, d: float) -> void:
	if not units.has(u):
		return
	if guest:
		var id: int = u.get_meta("id")
		dmg_sent[str(id)] = float(dmg_sent.get(str(id), 0.0)) + d
		_alert(u)
		return
	var hp: float = u.get_meta("hp") - d
	u.set_meta("hp", hp)
	_alert(u)
	if hp <= 0.0:
		_destroy(u)


func _destroy(u: Node3D) -> void:
	var k: Dictionary = KINDS[u.get_meta("kind")]
	units.erase(u)
	if not guest:
		score += int(k["pts"])
	var big: float = k["size"] * 0.5
	_explosion(u.position + Vector3.UP * 2.0, big, Color(1.0, 0.55, 0.15))
	shake = maxf(shake, clampf(big / 12.0, 0.3, 1.5))
	if k.has("boom") and not guest:
		# fuel tanks hurt everything near them
		var r: float = k["boom"]
		for o: Node3D in units.duplicate():
			if (o.position - u.position).length() < r:
				_damage(o, 150.0)
		if (player.position - u.position).length() < r:
			_hurt_player(15.0)
	if guest:
		pass
	elif k.has("drop"):
		_spawn_pickup(k["drop"], Vector2(u.position.x, u.position.z) + Vector2(0, -12))
	elif k.has("spd") and rng.randf() < 0.2:
		_spawn_pickup("health", Vector2(u.position.x, u.position.z))
	# leave smoking wreck for buildings, remove vehicles
	if k.has("spd"):
		u.queue_free()
	else:
		var tw := create_tween()
		tw.tween_property(u, "position:y", u.position.y - float(u.get_child(0).get_meta("height", 10.0)) * 0.6, 1.2)
		tw.tween_callback(func(): _smoke(u.position + Vector3.UP * 2.0))
	if u == hq and not guest:
		_end(true)
	elif u.get_meta("kind") == "factory":
		flash("FACTORY DESTROYED!", 2.0)


## The tank an enemy goes after: in co-op the closer of the two living tanks.
func _enemy_target(u: Node3D) -> Node3D:
	var me_ok := dead_t <= 0.0
	if ally == null or not ally_alive or not ally.visible:
		return player
	if not me_ok:
		return ally
	return ally if u.position.distance_squared_to(ally.position) < u.position.distance_squared_to(player.position) else player


func _update_units(dt: float) -> void:
	for u: Node3D in units:
		var kind: String = u.get_meta("kind")
		var k: Dictionary = KINDS[kind]
		if not k.has("rng"):
			continue
		var tnode := _enemy_target(u)
		var ppos := tnode.position
		var fz: float = u.get_meta("frozen")
		var slow := 1.0
		if fz > 0.0:
			fz -= dt
			u.set_meta("frozen", fz)
			if fz <= 0.0:
				_set_ice(u, false)
			else:
				continue
		var to := ppos - u.position
		var dist := Vector2(to.x, to.z).length()
		var spd: float = k["spd"] * slow
		# electrocuted: sparks crawl over it and it flees from the player, too dazed to shoot
		var sh: float = u.get_meta("shocked", 0.0)
		if sh > 0.0:
			sh -= dt
			u.set_meta("shocked", sh)
			if rng.randf() < dt * 6.0:
				var c := u.position + Vector3.UP * 2.0
				_bolt(c, c + Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1.2), rng.randf_range(-1, 1)).normalized() * 3.0, Game.WEAPONS["electric"]["color"])
			if spd > 0.0:
				var away := atan2(-to.x, -to.z) + sin(t * 7.0 + u.position.x) * 0.5
				u.rotation.y = lerp_angle(u.rotation.y, away, 1.0 - exp(-5.0 * dt))
				var ff := Vector3(sin(u.rotation.y), 0, cos(u.rotation.y))
				u.position += ff * spd * 1.3 * dt
				if not k.has("fly"):
					var up2 := _push_props(Vector2(u.position.x, u.position.z), float(k["r"]))
					u.position.x = up2.x
					u.position.z = up2.y
				var gy2 := height(u.position.x, u.position.z) + float(k.get("fly", 0.0))
				u.position.y = lerpf(u.position.y, gy2, 1.0 - exp(-8.0 * dt))
				u.set_meta("alert", true)
				continue
		var alert: bool = u.get_meta("alert", false)
		var parked: bool = u.get_meta("parked", false)
		# parked helicopters lift off when the player comes near the base
		if parked and Vector2(ppos.x, ppos.z).distance_to(BASE) < 85.0:
			_alert(u)
			parked = false
			alert = true
		if parked:
			u.set_meta("cd", 1.0)
			continue
		if not alert and dist < SIGHT:
			alert = true
			u.set_meta("alert", true)
		if spd > 0.0 and alert:
			var want := atan2(to.x, to.z)
			if k.has("fly") and dist < float(k["rng"]) * 0.7:
				want += 0.6   # helicopters circle around the player
			u.rotation.y = lerp_angle(u.rotation.y, want, 1.0 - exp(-2.5 * dt))
			# close in until well inside its own range, then fight
			if dist > float(k["rng"]) * 0.5 or k.has("fly"):
				var f := Vector3(sin(u.rotation.y), 0, cos(u.rotation.y))
				u.position += f * spd * dt
				if not k.has("fly"):
					var up := _push_props(Vector2(u.position.x, u.position.z), float(k["r"]))
					u.position.x = up.x
					u.position.z = up.y
		if spd > 0.0:
			var gy := height(u.position.x, u.position.z) + float(k.get("fly", 0.0))
			u.position.y = lerpf(u.position.y, gy, 1.0 - exp(-(3.0 if k.has("fly") else 8.0) * dt))
		if not alert:
			continue
		var cd: float = u.get_meta("cd") - dt * slow
		if cd <= 0.0 and dist < float(k["rng"]) and (k.has("fly") or _clear_line(u.position, ppos, u)):
			cd = float(k["rate"]) * rng.randf_range(0.8, 1.3)
			var muzzle := u.position + Vector3.UP * (2.5 if not k.has("fly") else 0.5)
			var aim := (ppos + Vector3.UP * 1.5 - muzzle).normalized()
			aim = aim.rotated(Vector3.UP, rng.randf_range(-0.06, 0.06))
			var w := {"dmg": float(k["dmg"]) * 0.6 * diff, "splash": 2.0, "color": Color(1.0, 0.25, 0.2), "speed": 45.0}
			var special: String = ""
			if kind in ["enemy_tank", "walker"] and stage >= 2 and rng.randf() < float([0.0, 0.3, 0.5][stage - 1]):
				special = ["napalm", "freeze", "electric", "missile"][rng.randi() % 4]
			_note_fire(u, tnode, special)
			if special == "electric":
				_bolt(muzzle, ppos + Vector3.UP * 1.5, Game.WEAPONS["electric"]["color"])
				_hurt_tank(tnode, w["dmg"] * 1.5)
			elif special != "":
				var sw: Dictionary = Game.WEAPONS[special]
				w["color"] = sw["color"]
				w["effect"] = special
				w["dmg"] = w["dmg"] * 1.3
				if special == "missile":
					_shot(muzzle + Vector3.UP, (aim + Vector3.UP * 0.6).normalized() * 32.0, w, false, tnode, 5.0)
				else:
					_shot(muzzle, aim * 42.0, w, false)
			elif k.get("homing", false):
				w["color"] = Color(1.0, 0.6, 0.1)
				_shot(muzzle + Vector3.UP, (aim + Vector3.UP * 0.6).normalized() * 30.0, w, false, tnode, 5.0)
			else:
				_shot(muzzle, aim * w["speed"], w, false)
		u.set_meta("cd", cd)
	# the factory keeps sending reinforcements
	if is_instance_valid(factory) and units.has(factory):
		spawn_cd -= dt
		var mobile := units.filter(func(o): return KINDS[o.get_meta("kind")].has("spd")).size()
		if spawn_cd <= 0.0 and mobile < 12:
			spawn_cd = 14.0 / diff
			var kind: String = ["scout_buggy", "enemy_tank", "scout_buggy", "missile_truck"][rng.randi() % 4]
			var r := _spawn(kind, Vector2(factory.position.x, factory.position.z - 16))
			if r:
				r.set_meta("alert", true)   # reinforcements come hunting


func _update_pickups(dt: float) -> void:
	for p: Node3D in pickups.duplicate():
		(p.get_child(p.get_child_count() - 1) as Node3D).position.y = 4.5 + sin(t * 3.0) * 0.5
		if (p.position - player.position).length() < 5.0:
			var kind: String = p.get_meta("kind")
			if kind == "health":
				player_hp = minf(player_max, player_hp + player_max * 0.2)
				flash("+20% HEALTH", 1.5)
			else:
				var w: Dictionary = Game.WEAPONS[kind]
				weapons[kind] = maxi(int(weapons.get(kind, 0)), 0) + int(w["ammo"])
				weapon = kind
				_update_weapon_label()
				flash(w["name"] + "!", 2.0)
			if guest:
				taken.append(int(p.get_meta("id")))
			pickups.erase(p)
			p.queue_free()


func _update_camera(dt: float) -> void:
	var target := player.position + CAM_OFFSET
	cam.position = cam.position.lerp(target, 1.0 - exp(-6.0 * dt)) if t > 0.1 else target
	cam.look_at(player.position + Vector3(0, 1.5, 6.0))
	if shake > 0.0:
		shake = maxf(0.0, shake - dt * 2.0)
		cam.position += Vector3(rng.randf_range(-1, 1), rng.randf_range(-1, 1), rng.randf_range(-1, 1)) * shake * 0.6


# ---------------------------------------------------------------- effects

func _explosion(p: Vector3, size: float, col: Color) -> void:
	var fire := CPUParticles3D.new()
	fire.one_shot = true
	fire.explosiveness = 0.95
	fire.amount = int(clampf(size * 6.0, 16, 90))
	fire.lifetime = 0.7 + size * 0.03
	fire.direction = Vector3.UP
	fire.spread = 180.0
	fire.gravity = Vector3(0, 2.0, 0)
	fire.initial_velocity_min = size * 1.2
	fire.initial_velocity_max = size * 2.6
	fire.damping_min = size * 1.5
	fire.damping_max = size * 2.5
	fire.scale_amount_min = size * 0.35
	fire.scale_amount_max = size * 0.75
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.6))
	curve.add_point(Vector2(0.3, 1.0))
	curve.add_point(Vector2(1, 0.0))
	fire.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 0.8))
	grad.add_point(0.25, col)
	grad.set_color(grad.get_point_count() - 1, Color(0.3, 0.1, 0.05, 0.0))
	fire.color_ramp = grad
	fire.mesh = _glow_quad(Color.WHITE)
	fire.position = p
	add_child(fire)
	fire.emitting = true
	var l := OmniLight3D.new()
	l.light_color = col
	l.light_energy = 6.0
	l.omni_range = size * 4.0
	l.position = p + Vector3.UP
	add_child(l)
	var tw := create_tween()
	tw.tween_property(l, "light_energy", 0.0, 0.5)
	tw.tween_callback(l.queue_free)
	get_tree().create_timer(fire.lifetime + 0.3).timeout.connect(fire.queue_free)


func _smoke(p: Vector3) -> void:
	var sm := CPUParticles3D.new()
	sm.amount = 18
	sm.lifetime = 3.0
	sm.direction = Vector3.UP
	sm.spread = 12.0
	sm.gravity = Vector3(0.6, 1.2, 0)
	sm.initial_velocity_min = 2.0
	sm.initial_velocity_max = 3.5
	sm.scale_amount_min = 3.0
	sm.scale_amount_max = 5.0
	var grad := Gradient.new()
	grad.set_color(0, Color(0.25, 0.22, 0.2, 0.7))
	grad.set_color(1, Color(0.4, 0.4, 0.4, 0.0))
	sm.color_ramp = grad
	var q := QuadMesh.new()
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	m.vertex_color_use_as_albedo = true
	m.albedo_texture = _soft_dot()
	q.material = m
	sm.mesh = q
	sm.position = p
	add_child(sm)


# ---------------------------------------------------------------- end of mission

func _end(won: bool, quit := false) -> void:
	if done and not quit:
		return
	done = true
	firing = false
	if coop and not guest:
		_coop_send(1 if won else 2)
	if quit:
		finished.emit(false)
		return
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	layer.add_child(dim)
	var box := VBoxContainer.new()
	box.set_anchors_preset(Control.PRESET_FULL_RECT)
	box.alignment = BoxContainer.ALIGNMENT_CENTER
	box.add_theme_constant_override("separation", 20)
	layer.add_child(box)
	var M = preload("res://scripts/main.gd")
	var final := won and stage >= Game.MAX_STAGE
	var title := "TANK DESTROYED"
	if won:
		title = "YOU WON THE WAR!" if final else "STAGE %d COMPLETE!" % stage
	box.add_child(M._label(title, 64, Color(0.4, 1, 0.5) if won else Color(1, 0.4, 0.3)))
	box.add_child(M._label("Score: %d" % score, 34, Color(1, 0.9, 0.4)))
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	box.add_child(row)
	var go := M.make_button(("PLAY AGAIN" if final else "NEXT STAGE") if won else "MENU", func(): finished.emit(won), Color(0.2, 0.65, 0.25))
	go.custom_minimum_size = Vector2(300, 80)
	row.add_child(go)
	if won and not Game.rated and Game.rate_asks < 3:
		Game.rate_asks += 1
		Game.save_data()
		box.add_child(M._label("★★★★★  Rate us on Google Play if you enjoyed the game!", 24, Color(0.9, 0.9, 1)))
		var rate := M.make_button("RATE NOW ★", Game.open_store_page, Color(0.95, 0.6, 0.1))
		rate.custom_minimum_size = Vector2(260, 70)
		var c := CenterContainer.new()
		c.add_child(rate)
		box.add_child(c)


# ---------------------------------------------------------------- co-op

func _coop_start() -> void:
	coop = load("res://scripts/coop.gd").new()
	add_child(coop)
	coop.setup(str(Game.coop["code"]), not guest)
	ally = Node3D.new()
	ally.add_child(Game.make_model("hover_tank", 7.0))
	var glow := OmniLight3D.new()
	glow.light_color = Color(0.3, 1.0, 0.5)
	glow.light_energy = 3.0
	glow.omni_range = 8.0
	glow.position = Vector3(0, 0.4, 0)
	ally.add_child(glow)
	var tag := Label3D.new()
	tag.text = "FRIEND"
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	tag.font_size = 110
	tag.outline_size = 24
	tag.modulate = Color(0.45, 1.0, 0.55)
	tag.position.y = 6.5
	tag.no_depth_test = true
	ally.add_child(tag)
	# the host starts on the left, the guest a little to the right
	var host_pos := Vector3(-20, 0, -170)
	var guest_pos := Vector3(-6, 0, -170)
	player.position = guest_pos if guest else host_pos
	ally.position = host_pos if guest else guest_pos
	ally_target = ally.position
	add_child(ally)
	flash("CO-OP: DESTROY THE HQ TOGETHER!", 3.5)


func _coop_tick(dt: float) -> void:
	var r: Dictionary = coop.remote
	if coop.last_heard > 15.0 and not done:
		if guest:
			flash("CONNECTION LOST", 3.0)
			_end(false)
			return
		elif ally.visible:
			ally.visible = false
			ally_alive = false
			flash("FRIEND DISCONNECTED", 3.0)
	if not r.is_empty():
		ally_target = Vector3(float(r.get("px", 0)), float(r.get("py", 0)), float(r.get("pz", 0)))
		ally_yaw = float(r.get("yaw", 0))
		ally_alive = int(r.get("alive", 1)) == 1
		ally.visible = ally_alive and coop.last_heard < 15.0
		if guest:
			_guest_apply(r)
		else:
			_host_apply(r)
	ally.position = ally.position.lerp(ally_target, 1.0 - exp(-10.0 * dt))
	ally.rotation.y = lerp_angle(ally.rotation.y, ally_yaw, 1.0 - exp(-10.0 * dt))
	if not done:
		_coop_send(0)


func _coop_send(end_flag: int) -> void:
	var st := {"px": snappedf(player.position.x, 0.05), "py": snappedf(player.position.y, 0.05),
		"pz": snappedf(player.position.z, 0.05), "yaw": snappedf(yaw, 0.01),
		"alive": 1 if dead_t <= 0.0 and player_hp > 0.0 else 0, "ev": fire_ev}
	if guest:
		var alive := {}
		for u: Node3D in units:
			alive[str(u.get_meta("id"))] = true
		for k in dmg_sent.keys():
			if not alive.has(k):
				dmg_sent.erase(k)
		st["d"] = dmg_sent
		st["tk"] = taken
	else:
		var mob: Array = []
		var still: Array = []
		for u: Node3D in units:
			var kd: String = u.get_meta("kind")
			if KINDS[kd].has("spd"):
				mob.append([u.get_meta("id"), kd, snappedf(u.position.x, 0.1), snappedf(u.position.y, 0.1),
					snappedf(u.position.z, 0.1), snappedf(u.rotation.y, 0.01), 1 if u.get_meta("shocked", 0.0) > 0.0 else 0])
			else:
				still.append(u.get_meta("id"))
		var pk: Array = []
		for p: Node3D in pickups:
			pk.append([p.get_meta("id"), p.get_meta("kind"), snappedf(p.position.x, 0.1), snappedf(p.position.z, 0.1)])
		st["u"] = mob
		st["st"] = still
		st["pk"] = pk
		st["gh"] = snappedf(guest_hurt, 0.1)
		st["sc"] = score
		st["end"] = end_flag
	coop.publish(st)
	if end_flag != 0:
		coop._send_t = 0.0
		coop._process(0.0)


func _unit_by_id(id: int) -> Node3D:
	for u: Node3D in units:
		if int(u.get_meta("id")) == id:
			return u
	return null


func _host_apply(r: Dictionary) -> void:
	var d = r.get("d", {})
	if typeof(d) == TYPE_DICTIONARY:
		for k in d.keys():
			var total := float(d[k])
			var delta := total - float(dmg_applied.get(k, 0.0))
			if delta > 0.0:
				dmg_applied[k] = total
				var u := _unit_by_id(int(k))
				if u:
					_damage(u, delta)
	var tk = r.get("tk", [])
	if typeof(tk) == TYPE_ARRAY and not tk.is_empty():
		for p: Node3D in pickups.duplicate():
			if tk.has(float(p.get_meta("id"))) or tk.has(int(p.get_meta("id"))):
				pickups.erase(p)
				p.queue_free()
	for e in r.get("ev", []):
		if typeof(e) != TYPE_ARRAY or e.size() < 5 or int(e[0]) <= ev_seen:
			continue
		ev_seen = int(e[0])
		var wk := str(e[1])
		var w: Dictionary = Game.WEAPONS.get(wk, Game.WEAPONS["shell"])
		var muzzle := ally.position + Vector3.UP * 2.2
		var tp := Vector3(float(e[2]), float(e[3]), float(e[4]))
		if wk == "electric":
			_bolt(muzzle, tp, w["color"])
		else:
			_shot(muzzle, (tp - muzzle).normalized() * float(w.get("speed", 80.0)), {"dmg": 0.0, "splash": 1.0, "color": w["color"]}, true, null, 1.2)
			shots[-1]["cosmetic"] = true
	if not ally_alive and dead_t > 0.0 and not done:
		_end(false)


func _guest_apply(r: Dictionary) -> void:
	remote_score = int(r.get("sc", remote_score))
	var gh := float(r.get("gh", 0.0))
	if gh > guest_hurt_seen:
		var delta := gh - guest_hurt_seen
		guest_hurt_seen = gh
		if dead_t <= 0.0:
			_hurt_player(delta)
	var alive := {}
	for row in r.get("u", []):
		var id := int(row[0])
		alive[id] = true
		var u := _unit_by_id(id)
		if u == null:
			u = _spawn(str(row[1]), Vector2(float(row[2]), float(row[4])))
			if u == null:
				continue
			u.set_meta("id", id)
			u.set_meta("alert", true)
		u.set_meta("tgt", Vector3(float(row[2]), float(row[3]), float(row[4])))
		u.set_meta("tgt_ry", float(row[5]))
		u.set_meta("shocked", 0.5 if int(row[6]) == 1 else 0.0)
	for id in r.get("st", []):
		alive[int(id)] = true
	if r.has("u"):
		for u: Node3D in units.duplicate():
			if not alive.has(int(u.get_meta("id"))):
				_destroy(u)
	var pk_alive := {}
	for row in r.get("pk", []):
		var id := int(row[0])
		pk_alive[id] = true
		if taken.has(id):
			continue
		var have := false
		for p: Node3D in pickups:
			if int(p.get_meta("id")) == id:
				have = true
				break
		if not have:
			_spawn_pickup(str(row[1]), Vector2(float(row[2]), float(row[3])))
			pickups[-1].set_meta("id", id)
	if r.has("pk"):
		for p: Node3D in pickups.duplicate():
			if not pk_alive.has(int(p.get_meta("id"))):
				pickups.erase(p)
				p.queue_free()
	for e in r.get("ev", []):
		if typeof(e) != TYPE_ARRAY or e.size() < 4 or int(e[0]) <= ev_seen:
			continue
		ev_seen = int(e[0])
		var u := _unit_by_id(int(e[1]))
		if u == null:
			continue
		var tgt := player if int(e[2]) == 1 else ally
		var muzzle := u.position + Vector3.UP * 2.5
		var col := Color(1.0, 0.25, 0.2)
		if str(e[3]) != "":
			col = Game.WEAPONS[str(e[3])]["color"]
		if str(e[3]) == "electric":
			_bolt(muzzle, tgt.position + Vector3.UP * 1.5, col)
		else:
			_shot(muzzle, (tgt.position + Vector3.UP * 1.5 - muzzle).normalized() * 45.0, {"dmg": 0.0, "splash": 2.0, "color": col}, false, null, 2.5)
			shots[-1]["cosmetic"] = true
	var ef := int(r.get("end", 0))
	if ef != 0 and not done:
		_end(ef == 1)


## Guest: enemies glide to where the host says they are (sparks if shocked).
func _guest_units(dt: float) -> void:
	for u: Node3D in units:
		if not u.has_meta("tgt"):
			continue
		var tp: Vector3 = u.get_meta("tgt")
		u.position = u.position.lerp(tp, 1.0 - exp(-8.0 * dt))
		u.rotation.y = lerp_angle(u.rotation.y, float(u.get_meta("tgt_ry")), 1.0 - exp(-8.0 * dt))
		if u.get_meta("shocked", 0.0) > 0.0 and rng.randf() < dt * 6.0:
			var c := u.position + Vector3.UP * 2.0
			_bolt(c, c + Vector3(rng.randf_range(-1, 1), rng.randf_range(0.2, 1.2), rng.randf_range(-1, 1)).normalized() * 3.0, Game.WEAPONS["electric"]["color"])


func _note_fire(u: Node3D, tnode: Node3D, special: String) -> void:
	if coop == null:
		return
	ev_seq += 1
	fire_ev.append([ev_seq, u.get_meta("id"), 1 if tnode == ally else 0, special])
	if fire_ev.size() > 10:
		fire_ev.pop_front()


func _hurt_tank(tnode: Node3D, d: float) -> void:
	if tnode == ally and ally != null:
		guest_hurt += d
	else:
		_hurt_player(d)


func _respawn_tick(dt: float) -> void:
	dead_t -= dt
	if dead_t <= 0.0:
		dead_t = 0.0
		player_hp = player_max * 0.6
		player.position = Vector3(-6 if guest else -20, 0, -170)
		player.visible = true
		flash("BACK IN THE FIGHT!", 2.0)


# ---------------------------------------------------------------- city

const ROAD_W := 14.0
const ROADS := [-200.0, -140.0, -80.0, -20.0, 40.0, 100.0, 160.0]
## city buildings: model size (largest side, metres) and whether it fills a whole block
const CITY := {
	"skyscraper": {"size": 24.0, "big": true}, "apartment": {"size": 26.0, "big": true},
	"hospital": {"size": 32.0, "big": true}, "garage": {"size": 28.0, "big": true},
	"shops": {"size": 22.0, "big": false}, "house": {"size": 16.0, "big": false},
	"gas_station": {"size": 20.0, "big": false}, "ruin": {"size": 18.0, "big": false},
	"water_tower": {"size": 11.0, "big": false},
}


func _tex_mat(path: String, tile: float) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_texture = load(path)
	m.uv1_scale = Vector3(tile, tile, 1)
	m.roughness = 0.95
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


func _build_city_ground() -> void:
	var size := MAP * 2.0 + 160.0
	var g := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(size, size)
	pm.material = _tex_mat("res://textures/sidewalk.jpg", size / 10.0)
	g.mesh = pm
	add_child(g)
	# military concrete under the enemy base
	var b := MeshInstance3D.new()
	var bm := PlaneMesh.new()
	bm.size = Vector2(150, 145)
	bm.material = _tex_mat("res://textures/concrete.jpg", 6.0)
	b.mesh = bm
	b.position = Vector3(0, 0.02, 112.5)
	add_child(b)
	var am := _tex_mat("res://textures/asphalt.jpg", 1.0)
	for r in ROADS:
		for vertical in [true, false]:
			var mi := MeshInstance3D.new()
			var rp := PlaneMesh.new()
			rp.size = Vector2(ROAD_W, size) if vertical else Vector2(size, ROAD_W)
			var m: StandardMaterial3D = am.duplicate()
			m.uv1_scale = Vector3(1, size / ROAD_W, 1) if vertical else Vector3(size / ROAD_W, 1, 1)
			rp.material = m
			mi.mesh = rp
			mi.position = Vector3(r, 0.03 if vertical else 0.04, 0) if vertical else Vector3(0, 0.04, r)
			add_child(mi)


func _in_base(x: float, z: float) -> bool:
	return absf(x) < 75.0 and z > 40.0 and z < 185.0


func _build_city() -> void:
	var avail_big: Array = []
	var avail_small: Array = []
	for k in CITY:
		if ResourceLoader.exists("res://models/%s.glb" % k):
			(avail_big if CITY[k]["big"] else avail_small).append(k)
	if avail_big.is_empty() and avail_small.is_empty():
		return
	for i in ROADS.size() - 1:
		for j in ROADS.size() - 1:
			var x0: float = ROADS[i] + ROAD_W * 0.5 + 3.0
			var x1: float = ROADS[i + 1] - ROAD_W * 0.5 - 3.0
			var z0: float = ROADS[j] + ROAD_W * 0.5 + 3.0
			var z1: float = ROADS[j + 1] - ROAD_W * 0.5 - 3.0
			var c := Vector2((x0 + x1) * 0.5, (z0 + z1) * 0.5)
			if _in_base(c.x, c.y) or c.distance_to(Vector2(-50, -170)) < 30.0:
				continue
			var face: float = [0.0, PI * 0.5, PI, PI * 1.5][rng.randi() % 4]
			if not avail_big.is_empty() and (avail_small.is_empty() or rng.randf() < 0.45):
				_prop(avail_big[rng.randi() % avail_big.size()], c, face)
			elif not avail_small.is_empty():
				var w := (x1 - x0) * 0.25
				_prop(avail_small[rng.randi() % avail_small.size()], c + Vector2(-w, -w), face)
				_prop(avail_small[rng.randi() % avail_small.size()], c + Vector2(w, w), face + PI)
	# street barricades = cover in the middle of the roads
	if ResourceLoader.exists("res://models/wreck.glb"):
		for n in 14:
			var r: float = ROADS[rng.randi() % ROADS.size()]
			var along := rng.randf_range(-180.0, 180.0)
			var p := Vector2(r, along) if rng.randf() < 0.5 else Vector2(along, r)
			if not _in_base(p.x, p.y) and p.distance_to(Vector2(-20, -170)) > 40.0:
				_prop("wreck", p, rng.randf() * TAU, 10.0)


func _prop(kind: String, pos: Vector2, face: float, size := -1.0) -> void:
	var sz: float = size if size > 0.0 else float(CITY[kind]["size"])
	var holder := Game.make_model(kind, sz, VIEW_DIST)
	holder.position = Vector3(pos.x, 0, pos.y)
	# keep buildings axis aligned so the collision box matches
	face = snappedf(face, PI * 0.5)
	holder.rotation.y = face
	var half: Vector2 = holder.get_meta("half")
	if absi(int(round(face / (PI * 0.5)))) % 2 == 1:
		half = Vector2(half.y, half.x)
	holder.set_meta("half", half * 0.92)
	holder.set_meta("h", float(holder.get_meta("height")))
	add_child(holder)
	props.append(holder)


## Pushes a 2D point (with radius r) out of every city building. Returns the new point.
func _push_props(p: Vector2, r: float) -> Vector2:
	for pr: Node3D in props:
		var half: Vector2 = pr.get_meta("half")
		var c := Vector2(pr.position.x, pr.position.z)
		var d := p - c
		var ox := half.x + r - absf(d.x)
		var oz := half.y + r - absf(d.y)
		if ox > 0.0 and oz > 0.0:
			if ox < oz:
				p.x += ox * signf(d.x if d.x != 0.0 else 1.0)
			else:
				p.y += oz * signf(d.y if d.y != 0.0 else 1.0)
	return p


func _inside_prop(p: Vector3) -> bool:
	for pr: Node3D in props:
		var half: Vector2 = pr.get_meta("half")
		if absf(p.x - pr.position.x) < half.x and absf(p.z - pr.position.z) < half.y and p.y < float(pr.get_meta("h")):
			return true
	return false


func _props_block(a: Vector3, b: Vector3) -> bool:
	var dist := Vector2(b.x - a.x, b.z - a.z).length()
	var steps := int(dist / 3.0)
	for i in range(1, steps):
		var p := a.lerp(b, float(i) / steps)
		p.y = 2.0
		if _inside_prop(p):
			return true
	return false
