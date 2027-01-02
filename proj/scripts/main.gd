extends Node
## Talking Pets: a fox and a panda that live in a room.
## The child names the pet and teaches it its name by voice; calling the name
## brings the pet running to the front. The pet repeats what you say in a funny
## voice, reacts to taps, dances, and needs food, drink, sleep and a bath.

const NM = preload("res://scripts/name_match.gd")
const WARDROBE = preload("res://scripts/wardrobe.gd")

# kitchen: 4 shelves x 6 items; the last two of each shelf are "watch an ad" specials
const FOOD := {
	"breakfast": ["pancakes", "cereal", "croissant", "toast", "fruit_salad", "orange_juice"],
	"sweets": ["cake", "donut", "cupcake", "sundae", "lollipop", "cookies"],
	"fastfood": ["burger", "pizza", "fries", "spaghetti", "chicken_sandwich", "chicken_leg"],
	"fruit": ["apple", "banana", "watermelon", "grapes", "milk", "milkshake"],
}
const DRINKS := ["orange_juice", "milk", "milkshake"]
const FOOD_PRICE := [5, 5, 8, 8, 0, 0]
const SHIRT_COLORS := {"red": Color(0.9, 0.2, 0.25), "blue": Color(0.2, 0.45, 0.95), "yellow": Color(1, 0.82, 0.2),
	"green": Color(0.3, 0.8, 0.4), "pink": Color(1, 0.5, 0.75), "purple": Color(0.6, 0.35, 0.9)}
const SHIRT_PATTERNS := ["hibiscus", "palms", "waves", "pineapple", "flamingo", "shells"]
const HATS := ["crown", "straw_hat"]
# whole-body outfit models (the pet re-made in Hyper3D wearing it): id -> wardrobe tab
const COSTUMES := {"cap": "hats", "keffiyeh": "hats", "tshirt": "shirts", "glasses": "glasses"}
const GLASSES := ["heart_glasses", "star_glasses"]
const KITCHEN_POS := Vector3(0, 0.32, -3.3)
const SAVE_PATH := "user://save.json"
const PLAY_URL := "https://play.google.com/store/apps/details?id=com.khaled.talkingpets"
const SUPPORT_EMAIL := "eng.khaled.musician@gmail.com"

const PET_PITCH := 1.5
const SILENCE_END := 0.7
const MAX_REC := 6.0
const ENV_RATE := 30.0

# per pet: model, portrait and which animation in the GLB does what
const PETS := {
	"fox": {
		"title": "Fox", "model": "res://models/fox.glb", "portrait": "res://ui/fox_open.jpg",
		"anims": {"idle": "human_000027", "happy": "human_000000", "belly": "human_000003",
			"head": "human_000025", "jump": "human_000026", "sad": "human_000050",
			"dance": "human_000055", "sing": "human_000063", "walk": "", "run": "",
			"eat": "", "sleep": ""},
	},
	"panda": {
		"title": "Panda", "model": "res://models/panda.glb", "portrait": "res://ui/panda_open.jpg",
		"anims": STD_ANIMS,
	},
	"limo": {
		"title": "Limo", "model": "res://models/limo.scn", "portrait": "res://ui/limo_open.jpg",
		"anims": STD_ANIMS,
	},
}
const PET_ORDER := ["fox", "panda", "limo"]
const PET_COLOR := {"fox": Color(1, 0.6, 0.3), "panda": Color(0.7, 0.5, 1), "limo": Color(0.35, 0.95, 0.45)}

# Hyper3D clip ids for: Idle, Happy Idle, Big Stomach Hit, Head Hit, Joyful Jump,
# Sad Idle, Hip Hop Dancing, Singing, Walking, Jogging
const STD_ANIMS := {"idle": "human_000093", "happy": "human_000025", "belly": "human_000003",
	"head": "human_000026", "jump": "human_000030", "sad": "human_000050",
	"dance": "human_000055", "sing": "human_000027", "walk": "human_000089", "run": "human_000029",
	"eat": "", "sleep": ""}

# hours for a full meter to empty
const DECAY_H := {"food": 10.0, "drink": 8.0, "sleep": 16.0, "clean": 20.0}

# room layout (metres, camera looks down -Z)
const FRONT := Vector3(0, 0, -2.8)
const ROAM_MIN := Vector3(-0.8, 0, -5.4)
const ROAM_MAX := Vector3(0.8, 0, -3.7)
const PET_HEIGHT := 0.9

var save := {}
var pet_id := ""

var world: Node3D
var pet: Node3D
var skel: Skeleton3D
var anim: AnimationPlayer
var A := {}
var jaw := -1
var jaw_rest: Transform3D
var jaw_axis := Vector3.RIGHT
var jaw_open := 0.0
var jaw_deg := Vector2(-45.0, 2.0)
var chew_t := 0.0
var talk_t := 0.0
var cam: Camera3D
var shadow: MeshInstance3D

# behaviour
var mode := "front"        # front / roam / going_front / sleep / naming
var move_target := Vector3.ZERO
var move_speed := 0.0
var idle_front_t := 0.0
var roam_wait := 0.0
var busy_t := 0.0
var state := "listen"      # listen / record / talk / busy

# audio
var cap: AudioEffectCapture
var mic_player: AudioStreamPlayer
var voice: AudioStreamPlayer
var rec := PackedVector2Array()
var quiet_t := 0.0
var env_curve := PackedFloat32Array()
var mic_ok := false
var noise_floor := 0.003
var talk_threshold := 0.012
var name_templates: Array = []   # features of the child's recordings
var name_limit := 14.0

# ui
var ui: Control
var font: FontVariation
var status_lbl: Label
var name_lbl: Label
var meters := {}
var overlay: ColorRect
var zzz: Label
var popup_layer: Control
var bubbles: CPUParticles2D
var held_item: TextureRect
var room_bg: TextureRect
var bg_quad: MeshInstance3D
var table_fg: TextureRect
var coin_lbl: Label
var left_col: Control
var right_col: Control
var extra_btns: Control
var panel_layer: Control
var video_layer: CanvasLayer
var video: VideoStreamPlayer
var ads: Node
var ward: RefCounted
var food_sprite: TextureRect
var deaf_t := 0.0            # ignore the mic while our own sounds play
var sfx_cache := {}
var sfx_players: Array = []
var music: AudioStreamPlayer
var game_layer: CanvasLayer


func _ready() -> void:
	_load()
	font = FontVariation.new()
	var base := load("res://fonts/NotoSans-Bold.ttf") as FontFile
	base.fallbacks = [load("res://fonts/NotoSansArabic-Bold.ttf")]
	font.base_font = base
	var theme := Theme.new(); theme.default_font = font
	var intro: Control = load("res://scripts/intro.gd").new()
	var layer := CanvasLayer.new(); layer.layer = 20
	add_child(layer); layer.add_child(intro)
	ads = load("res://scripts/ads.gd").new()
	add_child(ads)
	_build_room()
	_build_ui(theme)
	intro.done.connect(func():
		layer.queue_free()
		_start_audio()
		if save.get("current", "") == "":
			_show_pet_picker()
		else:
			_switch_pet(save["current"])
			get_tree().create_timer(1.2).timeout.connect(_daily_gift))


# ================================================================= sounds
func _setting(k: String, def = true):
	return save.get("settings", {}).get(k, def)


func _set_setting(k: String, v) -> void:
	var st: Dictionary = save.get("settings", {})
	st[k] = v
	save["settings"] = st
	_save()


func _sfx(name: String, vol_db := 0.0) -> void:
	if not _setting("sound"):
		return
	if not sfx_cache.has(name):
		# a sound can have variants name_1, name_2 ... picked at random each time
		var list: Array = []
		for ext in ["ogg", "wav", "mp3"]:
			var path := "res://sfx/%s.%s" % [name, ext]
			if ResourceLoader.exists(path):
				list.append(load(path))
				break
		for i in range(1, 10):
			for ext in ["ogg", "wav", "mp3"]:
				var vp := "res://sfx/%s_%d.%s" % [name, i, ext]
				if ResourceLoader.exists(vp):
					list.append(load(vp))
					break
		sfx_cache[name] = list
	var variants: Array = sfx_cache[name]
	var stream: AudioStream = variants.pick_random() if variants.size() > 0 else null
	if stream == null:
		return
	var pl: AudioStreamPlayer = null
	for q in sfx_players:
		if not q.playing:
			pl = q
			break
	if pl == null:
		if sfx_players.size() >= 6:
			pl = sfx_players[0]
		else:
			pl = AudioStreamPlayer.new()
			add_child(pl)
			sfx_players.append(pl)
	pl.stream = stream
	# even out the loudness of the different sound files
	pl.volume_db = vol_db + float({"coin": -4.0, "giggle": -2.0, "eat": -2.0, "boing": 2.0, "oops": 1.5, "win": 0.0}.get(name, 0.0))
	pl.play()
	deaf_t = maxf(deaf_t, stream.get_length() + 0.35)


func _music(on: bool) -> void:
	if music == null:
		music = AudioStreamPlayer.new()
		music.volume_db = -8.0
		add_child(music)
	if on and _setting("music"):
		# pick one of the songs at random each time
		var songs: Array = []
		for i in range(0, 10):
			var nm := "music" if i == 0 else "music_%d" % i
			for ext in ["ogg", "mp3", "wav"]:
				if ResourceLoader.exists("res://sfx/%s.%s" % [nm, ext]):
					songs.append("res://sfx/%s.%s" % [nm, ext])
					break
		if songs.is_empty():
			return
		music.stream = load(songs.pick_random())
		music.play()
	else:
		music.stop()


# ================================================================= save
func _load() -> void:
	if FileAccess.file_exists(SAVE_PATH):
		var j = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if j is Dictionary:
			save = j
	if not save.has("pets"):
		save["pets"] = {}
	if not save.has("current"):
		save["current"] = ""


func _save() -> void:
	var f := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(save))


func _pd() -> Dictionary:
	if not save["pets"].has(pet_id):
		save["pets"][pet_id] = {"name": "", "voice": [], "food": 80.0, "drink": 80.0,
			"sleep": 80.0, "clean": 80.0, "t": Time.get_unix_time_from_system()}
	return save["pets"][pet_id]


func _decay_needs() -> void:
	var d := _pd()
	var now := Time.get_unix_time_from_system()
	var hrs := (now - float(d.get("t", now))) / 3600.0
	for k in DECAY_H:
		d[k] = clampf(float(d.get(k, 80.0)) - hrs * 100.0 / DECAY_H[k], 0.0, 100.0)
	d["t"] = now


# ================================================================= room
func _sync_bg() -> void:
	# fill the camera view with the room picture (keep aspect, cover)
	if bg_quad == null or cam == null:
		return
	var tex: Texture2D = room_bg.texture
	(bg_quad.material_override as StandardMaterial3D).albedo_texture = tex
	var vs := get_viewport().get_visible_rect().size
	var a := vs.x / maxf(1.0, vs.y)
	var dist := 60.0
	var h := 2.0 * dist * tan(deg_to_rad(cam.fov) * 0.5)
	var w := h * a
	var ta := float(tex.get_width()) / maxf(1.0, float(tex.get_height())) if tex else a
	var size := Vector2(h * ta, h) if ta > a else Vector2(w, w / ta)
	(bg_quad.mesh as QuadMesh).size = size
	bg_quad.position = Vector3(0, 0, -dist)


func _build_room() -> void:
	var bg_layer := CanvasLayer.new(); bg_layer.layer = -1; add_child(bg_layer)
	room_bg = TextureRect.new()
	room_bg.texture = load("res://ui/room.jpg")
	room_bg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	room_bg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	room_bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg_layer.add_child(room_bg)

	var fg_layer := CanvasLayer.new(); fg_layer.layer = 0; add_child(fg_layer)
	table_fg = TextureRect.new()
	table_fg.texture = load("res://ui/kitchen_table.png")
	table_fg.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	table_fg.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	table_fg.set_anchors_preset(Control.PRESET_FULL_RECT)
	table_fg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	table_fg.visible = false
	fg_layer.add_child(table_fg)
	video_layer = CanvasLayer.new(); video_layer.layer = 30; add_child(video_layer)
	video = VideoStreamPlayer.new()
	video.set_anchors_preset(Control.PRESET_FULL_RECT)
	video.expand = true
	video.visible = false
	video_layer.add_child(video)

	world = Node3D.new(); add_child(world)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	# the room picture is a quad far behind the pet: a canvas background turns off the
	# depth buffer in the compatibility renderer, which breaks layered models (keffiyeh)
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.85, 0.8, 0.9)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(1.0, 0.95, 1.0)
	env.ambient_light_energy = 0.6
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-35, 30, 0)
	sun.light_energy = 0.75
	world.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -150, 0)
	fill.light_energy = 0.25
	world.add_child(fill)

	cam = Camera3D.new()
	cam.fov = 50
	world.add_child(cam)
	cam.position = Vector3(0, 1.3, 0)
	cam.rotation_degrees = Vector3(-3, 0, 0)
	room_bg.visible = false
	bg_quad = MeshInstance3D.new()
	bg_quad.mesh = QuadMesh.new()
	var bm := StandardMaterial3D.new()
	bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	bm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	bg_quad.material_override = bm
	bg_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cam.add_child(bg_quad)
	get_viewport().size_changed.connect(_sync_bg)
	_sync_bg()

	# soft round contact shadow under the pet
	shadow = MeshInstance3D.new()
	var q := QuadMesh.new(); q.size = Vector2(0.8, 0.8)
	shadow.mesh = q
	shadow.rotation_degrees.x = -90
	var sm := StandardMaterial3D.new()
	sm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	var g := Gradient.new()
	g.set_color(0, Color(0.2, 0.1, 0.25, 0.45)); g.set_color(1, Color(0.2, 0.1, 0.25, 0.0))
	var gt := GradientTexture2D.new(); gt.gradient = g
	gt.fill = GradientTexture2D.FILL_RADIAL
	gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(0.5, 0.0)
	sm.albedo_texture = gt
	shadow.material_override = sm
	world.add_child(shadow)


func _switch_pet(id: String) -> void:
	if not PETS.has(id) or not ResourceLoader.exists(PETS[id]["model"]):
		id = "fox"
	pet_id = id
	save["current"] = id
	_decay_needs()
	_save()
	var costume := _costume()
	A = (STD_ANIMS if costume != "" else PETS[id]["anims"]).duplicate()
	if pet:
		pet.queue_free()
	pet = load(_costume_path(id, costume) if costume != "" else PETS[id]["model"]).instantiate()
	world.add_child(pet)
	# normalise size so every pet is the same height
	var aabb := AABB()
	var first := true
	for m in pet.find_children("*", "MeshInstance3D", true, false):
		var bb: AABB = (m as MeshInstance3D).get_aabb()
		aabb = bb if first else aabb.merge(bb)
		first = false
	var s := PET_HEIGHT / maxf(0.01, aabb.size.y)
	pet.scale = Vector3.ONE * s
	skel = pet.find_children("*", "Skeleton3D", true, false)[0]
	anim = pet.find_children("*", "AnimationPlayer", true, false)[0]
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	_load_extra_anims(costume)
	for k in ["idle", "happy", "dance", "sing", "sad", "walk", "run", "sleep", "eat"]:
		if A[k] != "" and anim.has_animation(A[k]):
			anim.get_animation(A[k]).loop_mode = Animation.LOOP_LINEAR
	for k in ["walk", "run", "dance", "jump", "happy"]:
		_strip_root_motion(A.get(k, ""))
	jaw = skel.find_bone("Jaw")
	jaw_deg = Vector2(-45.0, 2.0)
	if jaw < 0:
		jaw = skel.find_bone("JawX")   # added by our script
		jaw_deg = Vector2(0.0, 20.0)
		if id == "limo":
			jaw_deg = Vector2(-8.0, 16.0)   # his model smiles with the mouth a little open
	if jaw >= 0:
		jaw_rest = skel.get_bone_rest(jaw)
		jaw_axis = (skel.get_bone_global_rest(jaw).basis.inverse() * Vector3.RIGHT).normalized()
	anim.animation_finished.connect(func(_n): _play("idle"))
	pet.position = FRONT
	pet.rotation.y = 0.0
	mode = "front"; idle_front_t = 0.0; state = "listen"
	_play("idle")
	ward = WARDROBE.new()
	ward.setup(pet, skel)
	if id == "fox" and costume == "":
		ward.hat_mul = 0.82
	if id == "panda" and costume == "":
		ward.hat_zf = -0.1; ward.hat_yf = 0.35
	if id == "limo":   # his head box includes the big ears
		ward.hat_mul = 0.68; ward.hat_yf = -0.05; ward.glasses_mul = 0.66; ward.eye_f = 0.52
	_apply_outfit()
	_load_voice_name()
	_refresh_ui()
	if str(_pd().get("name", "")) == "":
		_show_naming()


## walking clips move the hips forward; we move the pet ourselves, so pin X/Z
func _strip_root_motion(aname: String) -> void:
	if aname == "" or not anim.has_animation(aname):
		return
	var an := anim.get_animation(aname)
	for t in an.get_track_count():
		if an.track_get_type(t) != Animation.TYPE_POSITION_3D:
			continue
		if not str(an.track_get_path(t)).ends_with(":Hips"):
			continue
		if an.track_get_key_count(t) == 0:
			continue
		var p0: Vector3 = an.track_get_key_value(t, 0)
		for k in an.track_get_key_count(t):
			var v: Vector3 = an.track_get_key_value(t, k)
			an.track_set_key_value(t, k, Vector3(p0.x, v.y, p0.z))


# extra moves retargeted from the Hyper3D library (tools/retarget.gd -> res://anims/bN/<model>.res)
const EX_LOOP := ["dance2", "dance3", "dance4", "dance5", "dance6", "dance7", "dance8",
	"walk2", "tiptoe", "goofy_run", "sit_shake", "sit_floor", "sit_chair",
	"flare", "naruto_run", "sprint", "side_run", "sneak", "run_back", "swim",
	"chicken_dance", "disco", "dance9", "sleep1", "sleep2", "sleep3", "sit2", "sit3", "sit4",
	"old_walk", "swagger", "carry_run", "swim_idle", "ball_balance", "piano",
	"power_walk", "walk3", "walk4", "sneak2", "swim2", "zombie", "knee_slide", "reading"]
const EX_VARIANTS := {
	"dance": ["dance2", "dance3", "dance4", "dance5", "dance6", "dance7", "dance8", "flare",
		"chicken_dance", "disco", "dance9"],
	"jump": ["jump_big", "spin_jump", "leap", "jump_fwd", "jump_place", "roll_jump", "vault", "land_roll"],
	"walk": ["walk2", "tiptoe", "sneak", "old_walk", "swagger", "power_walk", "walk3", "walk4", "sneak2"],
	"run": ["goofy_run", "naruto_run", "sprint", "carry_run"],
}
const FIDGETS := ["stretch", "idle2", "idle3", "look", "point", "salute", "show_off", "spin",
	"throw", "frisbee", "kick", "golf", "fishing", "batter", "goalie_throw",
	"armpit", "piano", "ball_balance", "gaze", "horse", "flying_kick", "kick2", "throw2", "swim_idle", "boxing",
	"reading", "magic_chant", "magic", "touch", "push_button", "carry_bag", "zombie"]
var EX := {}            # move name -> "bN/name"
var cut_t := 0.0        # >0: go back to idle when it runs out
var next_fidget := 8.0
var last_idle_t := 0.0
var napping := false
var tap_n := 0
var tap_zone := ""
var tap_last := 0.0

func _load_extra_anims(costume: String) -> void:
	EX.clear()
	var base := pet_id if costume == "" else "%s_%s" % [pet_id, costume]
	for b in ["b1", "b2", "b3", "b4", "b5", "b6", "b7", "b8", "b9", "b10"]:
		var p := "res://anims/%s/%s.res" % [b, base]
		if not ResourceLoader.exists(p):
			continue
		var lib: AnimationLibrary = load(p)
		if anim.has_animation_library(b):
			anim.remove_animation_library(b)
		anim.add_animation_library(b, lib)
		for n in lib.get_animation_list():
			EX[n] = "%s/%s" % [b, n]
			if n in EX_LOOP:
				lib.get_animation(n).loop_mode = Animation.LOOP_LINEAR


## play one of the extra moves; max_t > 0 cuts it short and goes back to idle
func _play_ex(n: String, blend := 0.2, max_t := 0.0) -> float:
	if not EX.has(n) or not anim or not anim.has_animation(EX[n]):
		return 0.0
	anim.play(EX[n], blend)
	var l := anim.get_animation(EX[n]).length
	cut_t = minf(l, max_t) if max_t > 0.0 else 0.0
	return l if max_t <= 0.0 else minf(l, max_t)


func _is_busy_loop() -> bool:
	var c := String(anim.current_animation)
	if c in [A.get("dance"), A.get("sing"), A.get("eat")]:
		return true
	for n in EX_LOOP:
		if EX.get(n, "~") == c:
			return true
	return false


## fall over, then flip back up
func _fall_combo() -> void:
	var l := _play_ex("fall", 0.1)
	if l <= 0.0:
		_play("sad", 0.2); state = "busy"; busy_t = 2.5
		return
	state = "busy"; busy_t = l + 2.2
	_sfx("oops")
	get_tree().create_timer(l - 0.15).timeout.connect(func():
		if mode == "front" and state == "busy":
			var k := _play_ex("kipup", 0.15)
			if k > 0.0:
				busy_t = k + 0.1)


func _play(key: String, blend := 0.25) -> void:
	cut_t = 0.0
	if EX_VARIANTS.has(key):
		var opts: Array = []
		if A.get(key, "") != "":
			opts.append(A[key])
		for n in EX_VARIANTS[key]:
			if EX.has(n):
				opts.append(EX[n])
		# keep the usual walk most of the time
		if key in ["walk", "run"] and A.get(key, "") != "" and randf() < 0.6:
			opts = [A[key]]
		if opts.size() > 0:
			var pick: String = opts.pick_random()
			if anim and anim.has_animation(pick):
				anim.play(pick, blend)
				return
	var a: String = A.get(key, "")
	if a == "" and key in ["walk", "run"]:
		a = A.get("happy", "")
	if a == "":
		a = A.get("idle", "")
	if a != "" and anim and anim.has_animation(a):
		anim.play(a, blend)


func _has_anim(key: String) -> bool:
	return A.get(key, "") != "" and anim.has_animation(A[key])


# ================================================================= ui
func _neon_box(col: Color, pressed := false) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.08, 0.06, 0.14, 0.88) if not pressed else Color(0.18, 0.12, 0.3, 0.95)
	sb.set_corner_radius_all(30)
	sb.border_color = col.lightened(0.15)
	sb.set_border_width_all(6)
	sb.shadow_color = Color(col.r, col.g, col.b, 0.85)
	sb.shadow_size = 18
	return sb


func _icon_btn(icon: String, label: String, col: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.custom_minimum_size = Vector2(128, 128)
	b.text = label
	b.icon = load(icon) if icon != "" else null
	b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
	b.add_theme_constant_override("icon_max_width", 74)
	b.add_theme_font_size_override("font_size", 20 if icon != "" else 32)
	b.add_theme_stylebox_override("normal", _neon_box(col))
	b.add_theme_stylebox_override("hover", _neon_box(col))
	b.add_theme_stylebox_override("focus", _neon_box(col))
	b.add_theme_stylebox_override("pressed", _neon_box(col, true))
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_outline_color", Color(0.1, 0.0, 0.2))
	b.add_theme_constant_override("outline_size", 6)
	b.pressed.connect(func(): _sfx("tap"))
	b.pressed.connect(cb)
	# soft breathing glow so the buttons look lit
	var tw := b.create_tween().set_loops()
	tw.tween_property(b, "self_modulate", Color(1.25, 1.25, 1.25), 1.1).set_trans(Tween.TRANS_SINE)
	tw.tween_property(b, "self_modulate", Color(1, 1, 1), 1.1).set_trans(Tween.TRANS_SINE)
	return b


func _img_btn(path: String, cb: Callable) -> TextureButton:
	var b := TextureButton.new()
	b.texture_normal = load(path)
	b.ignore_texture_size = true
	b.stretch_mode = TextureButton.STRETCH_KEEP_ASPECT_CENTERED
	b.custom_minimum_size = Vector2(136, 136)
	b.pivot_offset = Vector2(68, 68)
	b.button_down.connect(func(): b.scale = Vector2(0.9, 0.9))
	b.button_up.connect(func(): b.scale = Vector2.ONE)
	b.pressed.connect(func(): _sfx("tap"))
	b.pressed.connect(cb)
	var tw := b.create_tween().set_loops()
	tw.tween_property(b, "self_modulate", Color(1.3, 1.3, 1.3), 1.0).set_trans(Tween.TRANS_SINE)
	tw.tween_property(b, "self_modulate", Color(1, 1, 1), 1.0).set_trans(Tween.TRANS_SINE)
	return b


func _build_ui(theme: Theme) -> void:
	var layer := CanvasLayer.new(); add_child(layer)
	ui = Control.new(); ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.theme = theme
	layer.add_child(ui)

	# needs meters across the top
	var top := HBoxContainer.new()
	top.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top.offset_top = 24; top.offset_bottom = 100; top.offset_left = 16; top.offset_right = -16
	top.alignment = BoxContainer.ALIGNMENT_CENTER
	top.add_theme_constant_override("separation", 10)
	top.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(top)
	var cols := {"food": Color(1, 0.35, 0.35), "drink": Color(0.35, 0.7, 1), "sleep": Color(0.75, 0.55, 1), "clean": Color(1, 0.55, 0.85)}
	var icons := {"food": "res://ui/ic_food.png", "drink": "res://ui/ic_drink.png", "sleep": "res://ui/ic_sleep.png", "clean": "res://ui/ic_bath.png"}
	for k in ["food", "drink", "sleep", "clean"]:
		var box := HBoxContainer.new(); box.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var ic := TextureRect.new(); ic.texture = load(icons[k])
		ic.custom_minimum_size = Vector2(52, 52)
		ic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		ic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		box.add_child(ic)
		var bar := ProgressBar.new(); bar.show_percentage = false
		bar.custom_minimum_size = Vector2(92, 22)
		bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		var fg := StyleBoxFlat.new(); fg.bg_color = cols[k]; fg.set_corner_radius_all(11)
		var bgs := StyleBoxFlat.new(); bgs.bg_color = Color(1, 1, 1, 0.55); bgs.set_corner_radius_all(11)
		bgs.border_color = Color(1, 1, 1); bgs.set_border_width_all(2)
		bar.add_theme_stylebox_override("fill", fg); bar.add_theme_stylebox_override("background", bgs)
		box.add_child(bar)
		top.add_child(box)
		meters[k] = bar

	# pet name + status
	name_lbl = Label.new()
	name_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	name_lbl.offset_top = 112; name_lbl.offset_bottom = 172
	name_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	name_lbl.add_theme_font_size_override("font_size", 40)
	name_lbl.add_theme_color_override("font_color", Color(1, 0.95, 0.6))
	name_lbl.add_theme_color_override("font_outline_color", Color(0.35, 0.1, 0.45))
	name_lbl.add_theme_constant_override("outline_size", 12)
	ui.add_child(name_lbl)
	status_lbl = Label.new()
	status_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	status_lbl.offset_top = 170; status_lbl.offset_bottom = 220
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_lbl.add_theme_font_size_override("font_size", 28)
	status_lbl.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.4))
	status_lbl.add_theme_constant_override("outline_size", 10)
	ui.add_child(status_lbl)

	# small corner buttons: switch pet, help
	var sw := _icon_btn("", "Pets", Color(0.4, 1.0, 0.5), _show_pet_picker)
	sw.add_theme_font_size_override("font_size", 24)
	sw.custom_minimum_size = Vector2(110, 58); sw.size = Vector2(110, 58)
	sw.position = Vector2(18, 232)
	ui.add_child(sw)
	var hb := _icon_btn("", "Menu", Color(0.4, 0.85, 1.0), _show_help)
	hb.add_theme_font_size_override("font_size", 24)
	hb.custom_minimum_size = Vector2(110, 58); hb.size = Vector2(110, 58)
	hb.position = Vector2(720 - 128, 232)
	ui.add_child(hb)
	var mv := _icon_btn("", "Moves", Color(1.0, 0.55, 0.85), _show_moves)
	mv.add_theme_font_size_override("font_size", 24)
	mv.custom_minimum_size = Vector2(130, 58); mv.size = Vector2(130, 58)
	mv.position = Vector2(295, 304)
	ui.add_child(mv)

	# side columns of glowing buttons (care on the left, play on the right)
	# coins counter
	var cbox := HBoxContainer.new()
	cbox.position = Vector2(270, 236); cbox.size = Vector2(180, 56)
	cbox.alignment = BoxContainer.ALIGNMENT_CENTER
	cbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(cbox)
	var cic := TextureRect.new(); cic.texture = load("res://ui/coin.png")
	cic.custom_minimum_size = Vector2(48, 48)
	cic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	cic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cbox.add_child(cic)
	coin_lbl = Label.new()
	coin_lbl.add_theme_font_size_override("font_size", 36)
	coin_lbl.add_theme_color_override("font_color", Color(1, 0.9, 0.35))
	coin_lbl.add_theme_color_override("font_outline_color", Color(0.4, 0.2, 0.0))
	coin_lbl.add_theme_constant_override("outline_size", 10)
	cbox.add_child(coin_lbl)

	var left := VBoxContainer.new()
	left_col = left
	left.position = Vector2(10, 310); left.size = Vector2(136, 600)
	left.add_theme_constant_override("separation", 10)
	ui.add_child(left)
	for spec in [["food", "food"], ["drink", "drink"], ["sleep", "sleep"], ["bath", "clean"]]:
		left.add_child(_img_btn("res://ui/b_%s.png" % spec[0], func(): _care(spec[1])))
	# toilet + wardrobe (use the glowing art when it exists)
	extra_btns = HBoxContainer.new()
	extra_btns.position = Vector2(170, 1150); extra_btns.size = Vector2(380, 110)
	extra_btns.alignment = BoxContainer.ALIGNMENT_CENTER
	extra_btns.add_theme_constant_override("separation", 90)
	ui.add_child(extra_btns)
	extra_btns.position = Vector2(20, 1122); extra_btns.size = Vector2(680, 140)
	extra_btns.add_theme_constant_override("separation", 30)
	for spec in [["toilet", "Toilet", Color(1, 0.85, 0.2)], ["game", "Game", Color(0.3, 1, 0.6)], ["wardrobe", "Clothes", Color(0.7, 0.4, 1)]]:
		var cb := func(): _care(spec[0])
		var b: Control
		if ResourceLoader.exists("res://ui/b_%s.png" % spec[0]):
			b = _img_btn("res://ui/b_%s.png" % spec[0], cb)
			b.custom_minimum_size = Vector2(210, 128)
			b.pivot_offset = Vector2(105, 64)
		else:
			b = _icon_btn("", spec[1], spec[2], cb)
			b.custom_minimum_size = Vector2(150, 110)
			b.size_flags_vertical = Control.SIZE_SHRINK_CENTER
			b.add_theme_font_size_override("font_size", 26)
		extra_btns.add_child(b)
	var right := VBoxContainer.new()
	right_col = right
	right.position = Vector2(720 - 146, 310); right.size = Vector2(136, 600)
	right.add_theme_constant_override("separation", 10)
	ui.add_child(right)
	for spec in [["dance", 6.0], ["sing", 4.0], ["jump", 0.0], ["call", 0.0]]:
		right.add_child(_img_btn("res://ui/b_%s.png" % spec[0], func(): _action(spec[0], spec[1])))

	# sleep darkness, zzz, bath bubbles, item in hand
	overlay = ColorRect.new(); overlay.color = Color(0.03, 0.02, 0.12, 0.0)
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(overlay)
	zzz = Label.new(); zzz.text = "Z z z"
	zzz.add_theme_font_size_override("font_size", 64)
	zzz.add_theme_color_override("font_color", Color(1, 1, 0.7))
	zzz.visible = false
	ui.add_child(zzz)
	bubbles = CPUParticles2D.new()
	bubbles.emitting = false
	bubbles.amount = 60; bubbles.lifetime = 2.2
	bubbles.emission_shape = CPUParticles2D.EMISSION_SHAPE_RECTANGLE
	bubbles.emission_rect_extents = Vector2(170, 40)
	bubbles.direction = Vector2(0, -1); bubbles.spread = 30
	bubbles.gravity = Vector2(0, -40)
	bubbles.initial_velocity_min = 60; bubbles.initial_velocity_max = 140
	bubbles.scale_amount_min = 6; bubbles.scale_amount_max = 18
	var bg2 := Gradient.new()
	bg2.set_color(0, Color(1, 0.85, 0.95, 0.9)); bg2.set_color(1, Color(0.8, 0.9, 1, 0.0))
	bubbles.color_ramp = bg2
	ui.add_child(bubbles)
	held_item = TextureRect.new()
	held_item.custom_minimum_size = Vector2(110, 110); held_item.size = Vector2(110, 110)
	held_item.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	held_item.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	held_item.visible = false
	held_item.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(held_item)

	food_sprite = TextureRect.new()
	food_sprite.custom_minimum_size = Vector2(170, 170)
	food_sprite.size = Vector2(170, 170)
	food_sprite.pivot_offset = Vector2(85, 150)
	food_sprite.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	food_sprite.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	food_sprite.mouse_filter = Control.MOUSE_FILTER_IGNORE
	food_sprite.visible = false
	ui.add_child(food_sprite)
	panel_layer = Control.new(); panel_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	panel_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(panel_layer)

	popup_layer = Control.new(); popup_layer.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(popup_layer)


func _refresh_ui() -> void:
	if pet_id == "":
		return
	var d := _pd()
	for k in meters:
		meters[k].value = float(d.get(k, 0.0))
	name_lbl.text = str(d.get("name", ""))
	coin_lbl.text = str(int(save.get("coins", 50)))


# ---------------------------------------------------------------- popups
func _panel(h: float) -> PanelContainer:
	for c in popup_layer.get_children():
		c.queue_free()
	popup_layer.mouse_filter = Control.MOUSE_FILTER_STOP
	var dim := ColorRect.new(); dim.color = Color(0, 0, 0, 0.55)
	dim.set_anchors_preset(Control.PRESET_FULL_RECT)
	popup_layer.add_child(dim)
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.13, 0.09, 0.24, 0.97)
	sb.set_corner_radius_all(34); sb.border_color = Color(0.45, 0.85, 1.0); sb.set_border_width_all(5)
	sb.shadow_color = Color(0.75, 0.35, 1.0, 0.8); sb.shadow_size = 22
	sb.content_margin_left = 30; sb.content_margin_right = 30
	sb.content_margin_top = 26; sb.content_margin_bottom = 26
	p.add_theme_stylebox_override("panel", sb)
	p.position = Vector2(50, (1280 - h) * 0.5)
	p.custom_minimum_size = Vector2(620, h)
	popup_layer.add_child(p)
	return p


# names shown on the Moves panel (anything missing gets a name made from its id)
const MOVE_NAMES := {
	"dance2": "Hip Hop 2", "dance3": "Salsa", "dance4": "Snake Dance", "dance5": "Swing Dance",
	"dance6": "Moonwalk", "dance7": "Twist", "dance8": "Party Dance", "dance9": "Groove",
	"flare": "Breakdance", "chicken_dance": "Chicken Dance", "disco": "Disco", "spin": "Spin",
	"show_off": "Show Off", "jump_big": "Big Jump", "spin_jump": "Spin Jump", "leap": "Leap",
	"jump_fwd": "Hop", "jump_place": "Bounce", "roll_jump": "Jump & Roll", "jump_far": "Long Jump",
	"fall": "Fall Down", "kipup": "Flip Up", "stretch": "Stretch", "salute": "Salute", "point": "Point",
	"look": "Look Around", "gaze": "Daydream", "idle2": "Chill", "idle3": "Relax", "idle4": "Wait",
	"dizzy": "Dizzy", "sit_shake": "Sit & Swing", "sit_floor": "Sit Down", "sit_chair": "Sit on Chair",
	"sit2": "Sit 2", "sit3": "Sit 3", "sit4": "Sit 4", "situps": "Sit-ups", "sleep1": "Sleep",
	"sleep2": "Nap", "sleep3": "Curl Up", "piano": "Play Piano", "ball_balance": "Balance Ball",
	"armpit": "Smelly!", "horse": "Horse Ride", "throw": "Throw", "throw2": "Throw 2",
	"frisbee": "Frisbee", "goalie_throw": "Goalie", "kick": "Kick", "kick2": "Kick 2",
	"flying_kick": "Flying Kick", "boxing": "Boxing", "golf": "Golf", "fishing": "Fishing",
	"batter": "Baseball", "swim": "Swim", "swim_idle": "Float", "slide": "Slide", "roll": "Roll",
	"crawl": "Crawl", "crawl_back": "Crawl Back", "walk2": "Walk", "tiptoe": "Tiptoe",
	"sneak": "Sneak", "old_walk": "Grandpa Walk", "swagger": "Cool Walk", "walk_look": "Explore",
	"goofy_run": "Goofy Run", "naruto_run": "Ninja Run", "sprint": "Sprint", "carry_run": "Carry Run",
	"side_run": "Side Run", "run_back": "Run Back", "run_look": "Look Back", "turn_run": "Turn & Run",
	"stagger": "Wobble", "stumble": "Stumble", "turn": "Turn Around",
	"reading": "Read a Book", "magic_chant": "Magic Spell", "magic": "Magic Fire", "carry_bag": "Heavy Bag",
	"swim2": "Swim 2", "vault": "Vault", "spin_run": "Spin Run", "zombie": "Zombie Walk",
	"power_walk": "Fast Walk", "knee_slide": "Knee Slide", "land_roll": "Land & Roll", "touch": "Touch",
	"push_button": "Push Button", "walk3": "Stroll", "walk4": "Walk 2", "sneak2": "Creep",
}
const MOVE_HIDE := ["kipup", "jump_far", "turn", "climb", "climb_idle"]

func _show_moves() -> void:
	if mode == "naming" or popup_layer.mouse_filter == Control.MOUSE_FILTER_STOP:
		return
	if mode == "sleep":
		_wake()
		return
	if mode != "front":
		_call_pet()
		return
	var p := _panel(1040)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	v.add_child(_lbl("Moves", 40, Color(1, 0.95, 0.6)))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 800)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 24
	v.add_child(sc)
	var g := GridContainer.new(); g.columns = 3
	g.add_theme_constant_override("h_separation", 10); g.add_theme_constant_override("v_separation", 10)
	g.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sc.add_child(g)
	var names: Array = EX.keys()
	names.sort_custom(func(a, b): return str(MOVE_NAMES.get(a, a)) < str(MOVE_NAMES.get(b, b)))
	var cols := [Color(1, 0.55, 0.85), Color(0.45, 0.85, 1), Color(1, 0.85, 0.3), Color(0.5, 1, 0.6), Color(0.75, 0.6, 1)]
	var i := 0
	for n in names:
		if n in MOVE_HIDE:
			continue
		var label: String = MOVE_NAMES.get(n, String(n).replace("_", " ").capitalize())
		var b := _icon_btn("", label, cols[i % cols.size()], func(): _do_move(n))
		b.custom_minimum_size = Vector2(176, 70)
		b.add_theme_font_size_override("font_size", 21)
		g.add_child(b)
		i += 1
	var ok := _icon_btn("", "Close", Color(0.5, 1, 0.6), _close_popup)
	ok.custom_minimum_size = Vector2(0, 72)
	ok.add_theme_font_size_override("font_size", 28)
	v.add_child(ok)


func _do_move(n: String) -> void:
	_close_popup()
	if mode != "front":
		return
	napping = false
	idle_front_t = 0.0
	if n == "fall":
		_fall_combo()
		return
	var l := _play_ex(n, 0.2, 6.0 if n in EX_LOOP else 9.0)
	if l > 0.0:
		state = "busy"; busy_t = l


func _close_popup() -> void:
	for c in popup_layer.get_children():
		c.queue_free()
	popup_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE


func _lbl(t: String, size := 34, col := Color.WHITE) -> Label:
	var l := Label.new(); l.text = t
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	return l


func _show_pet_picker() -> void:
	if mode == "naming":
		return
	var p := _panel(620)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 20)
	p.add_child(v)
	v.add_child(_lbl("Choose your pet", 42, Color(1, 0.95, 0.6)))
	var row := HBoxContainer.new(); row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	v.add_child(row)
	var ids := []
	for id in PET_ORDER:
		if ResourceLoader.exists(PETS[id]["model"]):
			ids.append(id)
	if ids.size() > 2:
		row.add_theme_constant_override("separation", 14)
	for id in ids:
		var b := Button.new()
		b.custom_minimum_size = Vector2(260, 420) if ids.size() <= 2 else Vector2(196, 360)
		b.icon = load(PETS[id]["portrait"]); b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		b.vertical_icon_alignment = VERTICAL_ALIGNMENT_TOP
		var nm := str(save["pets"].get(id, {}).get("name", ""))
		b.text = nm if nm != "" else PETS[id]["title"]
		b.add_theme_font_size_override("font_size", 32)
		var col: Color = PET_COLOR.get(id, Color(0.7, 0.5, 1))
		for st in ["normal", "hover", "focus"]:
			var sb := _neon_box(col); sb.bg_color = Color(1, 1, 1, 0.95)
			b.add_theme_stylebox_override(st, sb)
		b.add_theme_stylebox_override("pressed", _neon_box(col, true))
		b.add_theme_color_override("font_color", Color(0.3, 0.15, 0.45))
		b.pressed.connect(func():
			_close_popup()
			_switch_pet(id))
		row.add_child(b)


func _show_privacy() -> void:
	var p := _panel(860)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 14)
	p.add_child(v)
	v.add_child(_lbl("Privacy", 40, Color(1, 0.95, 0.6)))
	var t := _lbl("Talking Pets is made for children by Nile Safe Studio.\n\n"
		+ "• The microphone is used only so your pet can repeat what it hears. Sound is processed on the phone and is never recorded, saved or sent anywhere.\n"
		+ "• We do not ask for names, emails, photos or location. Your pet's name stays on this phone.\n"
		+ "• Ads are child-safe (no dating or adult ads) and shown by Google AdMob under its Families rules.\n"
		+ "• Questions: " + SUPPORT_EMAIL, 24)
	t.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	t.custom_minimum_size = Vector2(560, 0)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	v.add_child(t)
	var ok := _icon_btn("", "OK", Color(0.4, 0.85, 1), _close_popup)
	ok.custom_minimum_size = Vector2(0, 80)
	v.add_child(ok)


func _show_help() -> void:
	var p := _panel(900)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 16)
	p.add_child(v)
	v.add_child(_lbl("How to play", 40, Color(1, 0.95, 0.6)))
	v.add_child(_lbl("Talk and your pet repeats it in a funny voice.\nCall its name and it comes running!\nTap its head or tummy.\nKeep it fed, happy, rested and clean.", 26))
	var row := HBoxContainer.new(); row.add_theme_constant_override("separation", 14)
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row)
	var snd := _icon_btn("", "Sound: " + ("On" if _setting("sound") else "Off"), Color(1, 0.8, 0.3), func(): pass)
	snd.custom_minimum_size = Vector2(270, 76)
	snd.add_theme_font_size_override("font_size", 26)
	snd.pressed.connect(func():
		_set_setting("sound", not _setting("sound"))
		snd.text = "Sound: " + ("On" if _setting("sound") else "Off"))
	row.add_child(snd)
	var mus := _icon_btn("", "Music: " + ("On" if _setting("music") else "Off"), Color(1, 0.5, 0.8), func(): pass)
	mus.custom_minimum_size = Vector2(270, 76)
	mus.add_theme_font_size_override("font_size", 26)
	mus.pressed.connect(func():
		_set_setting("music", not _setting("music"))
		mus.text = "Music: " + ("On" if _setting("music") else "Off"))
	row.add_child(mus)
	var row2 := HBoxContainer.new(); row2.add_theme_constant_override("separation", 14)
	row2.alignment = BoxContainer.ALIGNMENT_CENTER
	v.add_child(row2)
	var rate := _icon_btn("", "Rate us", Color(1, 0.9, 0.3), func(): OS.shell_open(PLAY_URL))
	rate.custom_minimum_size = Vector2(270, 76)
	rate.add_theme_font_size_override("font_size", 26)
	row2.add_child(rate)
	var mail := _icon_btn("", "Contact us", Color(0.5, 0.9, 1), func(): OS.shell_open("mailto:" + SUPPORT_EMAIL + "?subject=Talking%20Pets"))
	mail.custom_minimum_size = Vector2(270, 76)
	mail.add_theme_font_size_override("font_size", 26)
	row2.add_child(mail)
	var priv := _icon_btn("", "Privacy", Color(0.75, 0.6, 1), func():
		_close_popup()
		_show_privacy())
	priv.custom_minimum_size = Vector2(0, 70)
	priv.add_theme_font_size_override("font_size", 24)
	v.add_child(priv)
	v.add_child(_lbl("Support: " + SUPPORT_EMAIL, 20, Color(0.7, 0.9, 1)))
	var retrain := _icon_btn("", "Teach my name again", Color(0.55, 1, 0.3), func():
		_close_popup()
		_show_naming(true))
	retrain.custom_minimum_size = Vector2(0, 80)
	v.add_child(retrain)
	var ok := _icon_btn("", "OK", Color(0.4, 0.85, 1), _close_popup)
	ok.custom_minimum_size = Vector2(0, 80)
	v.add_child(ok)


# ---------------------------------------------------------------- naming
var naming_step := 0
var naming_feats: Array = []
var naming_lbl: Label
var naming_name := ""


func _show_naming(keep_name := false) -> void:
	mode = "naming"
	_go_front_instant()
	var p := _panel(560)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 20)
	p.add_child(v)
	v.add_child(_lbl("Give your pet a name!", 40, Color(1, 0.95, 0.6)))
	var le := LineEdit.new()
	le.text = str(_pd().get("name", "")) if keep_name else ""
	le.placeholder_text = "Type a name"
	le.alignment = HORIZONTAL_ALIGNMENT_CENTER
	le.max_length = 16
	le.custom_minimum_size = Vector2(0, 90)
	le.add_theme_font_size_override("font_size", 44)
	v.add_child(le)
	var ok := _icon_btn("", "Next", Color(0.55, 1, 0.3), func():
		var n := le.text.strip_edges()
		if n == "":
			return
		naming_name = n
		_naming_voice_step())
	ok.custom_minimum_size = Vector2(0, 90)
	v.add_child(ok)


func _naming_voice_step() -> void:
	naming_step = 0
	naming_feats = []
	var p := _panel(520)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 20)
	p.add_child(v)
	v.add_child(_lbl("Teach %s its name" % naming_name, 38, Color(1, 0.95, 0.6)))
	naming_lbl = _lbl("", 32)
	v.add_child(naming_lbl)
	var skip := _icon_btn("", "Skip", Color(0.6, 0.6, 0.8), func(): _finish_naming())
	skip.custom_minimum_size = Vector2(0, 76)
	v.add_child(skip)
	_naming_prompt()
	state = "listen"; rec = PackedVector2Array()


func _naming_prompt() -> void:
	if naming_lbl:
		naming_lbl.text = "Say \"%s\" out loud\n(%d of 2)" % [naming_name, naming_step + 1] if mic_ok else "Microphone is off - tap Skip"


func _naming_got(samples: PackedFloat32Array) -> void:
	var f := NM.features(NM.prepare(samples, AudioServer.get_mix_rate()))
	if f.size() < 12:
		naming_lbl.text = "Didn't catch that, say \"%s\" again" % naming_name
		return
	naming_feats.append(f)
	naming_step += 1
	_play("happy", 0.1)
	if naming_step >= 2:
		_finish_naming()
	else:
		_naming_prompt()


func _finish_naming() -> void:
	var d := _pd()
	d["name"] = naming_name if naming_name != "" else str(d.get("name", PETS[pet_id]["title"]))
	if naming_feats.size() == 2:
		var vv := []
		for f in naming_feats:
			var arr := []
			for fr in f:
				arr.append(Array(fr))
			vv.append(arr)
		d["voice"] = vv
	_save()
	_load_voice_name()
	_close_popup()
	mode = "front"; idle_front_t = 0.0; state = "listen"
	_refresh_ui()
	_play("happy", 0.1)


func _load_voice_name() -> void:
	name_templates = []
	for t in _pd().get("voice", []):
		var f := []
		for fr in t:
			f.append(PackedFloat32Array(fr))
		name_templates.append(f)
	if name_templates.size() == 2:
		var d := NM.dtw(name_templates[0], name_templates[1])
		name_limit = clampf(d * 2.0, 10.0, 18.0)


# ================================================================= behaviour
func _action(key: String, dur: float) -> void:
	if mode == "naming" or popup_layer.mouse_filter == Control.MOUSE_FILTER_STOP:
		return
	if mode == "sleep":
		_wake()
		return
	if key == "call":
		_call_pet()
		return
	if mode != "front":
		_call_pet()
		return
	if state == "talk":
		return
	idle_front_t = 0.0
	_play(key, 0.15)
	if key == "jump":
		_sfx("boing")
	if dur > 0.0:
		state = "busy"; busy_t = dur


func _call_pet() -> void:
	if mode == "roam":
		mode = "going_front"
		move_target = FRONT
		move_speed = 0.8
		_play("run", 0.2)
		anim.speed_scale = 1.7
	elif mode == "front":
		_play("happy", 0.15); state = "busy"; busy_t = 1.5


func _go_front_instant() -> void:
	if pet:
		pet.position = FRONT; pet.rotation.y = 0.0
		mode = "front"; _play("idle")


func _start_roam() -> void:
	mode = "roam"
	roam_wait = 0.0
	_pick_roam_target()


func _pick_roam_target() -> void:
	move_target = Vector3(randf_range(ROAM_MIN.x, ROAM_MAX.x), 0, randf_range(ROAM_MIN.z, ROAM_MAX.z))
	move_speed = 0.38
	_play("walk", 0.3)


func _open_game() -> void:
	if mode != "front" or popup_layer.mouse_filter == Control.MOUSE_FILTER_STOP:
		return
	mode = "game"
	game_layer = CanvasLayer.new(); game_layer.layer = 35
	add_child(game_layer)
	var g = load("res://scripts/catch_game.gd").new()
	g.main = self
	g.portrait = load(PETS[pet_id]["portrait"])
	game_layer.add_child(g)
	_music(true)
	g.finished.connect(func(score: int):
		_music(false)
		game_layer.queue_free(); game_layer = null
		mode = "front"; state = "listen"; idle_front_t = 0.0
		if score < 0:
			return
		var coins := score
		var p := _panel(520)
		var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 18)
		p.add_child(v)
		v.add_child(_lbl("Great job!" if score >= 15 else "Nice try!", 46, Color(1, 0.95, 0.6)))
		v.add_child(_lbl("You caught %d foods" % score, 32))
		v.add_child(_lbl("+%d coins" % coins, 40, Color(1, 0.85, 0.3)))
		var ok := _icon_btn("", "Collect", Color(0.4, 1, 0.5), func():
			_close_popup()
			_add_coins(coins)
			if score < 15 or _play_ex(["spin_jump", "show_off", "spin", "flare"].pick_random(), 0.15, 3.0) <= 0.0:
				_play("happy", 0.2)
			ads.maybe_interstitial()
			if score >= 15 and not save.get("rated_prompt", false):
				save["rated_prompt"] = true
				_save()
				get_tree().create_timer(1.5).timeout.connect(_show_rating))
		ok.custom_minimum_size = Vector2(0, 86)
		v.add_child(ok)
		if score >= 15:
			_sfx("win"))


func _daily_gift() -> void:
	var today := Time.get_date_string_from_system()
	if save.get("gift_day", "") == today or popup_layer.mouse_filter == Control.MOUSE_FILTER_STOP or mode == "naming":
		return
	var yesterday := Time.get_date_string_from_unix_time(int(Time.get_unix_time_from_system()) - 86400)
	var streak: int = int(save.get("gift_streak", 0)) + 1 if save.get("gift_day", "") == yesterday else 1
	var amount := mini(20 + (streak - 1) * 5, 50)
	var p := _panel(560)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 16)
	p.add_child(v)
	v.add_child(_lbl("Daily gift!", 46, Color(1, 0.95, 0.6)))
	var c := TextureRect.new(); c.texture = load("res://ui/coin.png")
	c.custom_minimum_size = Vector2(0, 150)
	c.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	c.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	v.add_child(c)
	v.add_child(_lbl("Day %d  •  +%d coins" % [streak, amount], 32, Color(1, 0.85, 0.3)))
	var ok := _icon_btn("", "Collect", Color(0.4, 1, 0.5), func():
		save["gift_day"] = today
		save["gift_streak"] = streak
		_close_popup()
		_add_coins(amount)
		if _play_ex("jump_big", 0.15) <= 0.0:
			_play("happy", 0.2))
	ok.custom_minimum_size = Vector2(0, 86)
	v.add_child(ok)
	var tw := c.create_tween().set_loops()
	tw.tween_property(c, "scale", Vector2(1.08, 1.08), 0.5)
	tw.tween_property(c, "scale", Vector2.ONE, 0.5)


func _care(k: String) -> void:
	if mode == "naming" or popup_layer.mouse_filter == Control.MOUSE_FILTER_STOP:
		return
	if mode == "kitchen" or mode == "wardrobe" or mode == "video":
		return
	if mode == "sleep":
		_wake()
		return
	if mode != "front":
		_call_pet()
		return
	if state == "talk":
		return
	idle_front_t = 0.0
	match k:
		"food":
			_open_kitchen("breakfast")
		"drink":
			_open_kitchen("fruit")
		"game":
			_open_game()
		"sleep", "clean", "toilet":
			_play_scene({"sleep": "sleep", "clean": "bath", "toilet": "toilet"}[k])
		"wardrobe":
			_open_wardrobe("shirts")


func _add_coins(n: int) -> void:
	save["coins"] = maxi(0, int(save.get("coins", 50)) + n)
	_save()
	_refresh_ui()
	if n > 0:
		_sfx("coin")
		var f := _lbl("+%d" % n, 40, Color(1, 0.9, 0.3))
		f.position = Vector2(330, 290); f.size = Vector2(100, 50)
		ui.add_child(f)
		var tw := f.create_tween()
		tw.tween_property(f, "position:y", 220.0, 0.9)
		tw.parallel().tween_property(f, "modulate:a", 0.0, 0.9)
		tw.tween_callback(f.queue_free)


func _set_main_ui(on: bool) -> void:
	left_col.visible = on
	right_col.visible = on
	extra_btns.visible = on


# ---------------------------------------------------------------- videos
func _play_scene(kind: String) -> void:
	var path := "res://video/%s_%s.ogv" % [pet_id, kind]
	if not ResourceLoader.exists(path):
		return
	mode = "video"
	state = "busy"
	video.stream = load(path)
	video.visible = true
	video.play()
	var skip := _icon_btn("", "Skip", Color(0.6, 0.6, 0.8), func(): video.stop(); _scene_done(kind))
	skip.custom_minimum_size = Vector2(120, 64); skip.size = Vector2(120, 64)
	skip.position = Vector2(720 - 140, 40)
	skip.name = "SkipBtn"
	video_layer.add_child(skip)
	if not video.finished.is_connected(_on_video_finished):
		video.finished.connect(_on_video_finished)
	video.set_meta("kind", kind)


func _on_video_finished() -> void:
	_scene_done(video.get_meta("kind", ""))


func _scene_done(kind: String) -> void:
	if mode != "video":
		return
	video.visible = false
	for c in video_layer.get_children():
		if c.name == "SkipBtn":
			c.queue_free()
	mode = "front"; state = "listen"; idle_front_t = 0.0
	var d := _pd()
	match kind:
		"bath": d["clean"] = 100.0
		"sleep": d["sleep"] = 100.0
	if kind == "sleep" and EX.has("stretch"):
		_play_ex("stretch", 0.3, 4.5)
	else:
		_play("happy", 0.2)
	_add_coins(10)
	_refresh_ui()
	_check_rating()
	ads.maybe_interstitial()


# ---------------------------------------------------------------- kitchen
var kitchen_tab := "breakfast"

func _open_kitchen(tab: String) -> void:
	mode = "kitchen"
	kitchen_tab = tab
	_sfx("whoosh")
	room_bg.texture = load("res://ui/kitchen.jpg")
	_sync_bg()
	table_fg.visible = true
	pet.position = KITCHEN_POS
	pet.rotation.y = 0.0
	pet.scale *= 1.25
	shadow.visible = false
	_play("idle")
	_set_main_ui(false)
	_build_food_panel()


func _close_kitchen() -> void:
	for c in panel_layer.get_children():
		c.queue_free()
	panel_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	food_sprite.visible = false
	room_bg.texture = load("res://ui/room.jpg")
	_sync_bg()
	table_fg.visible = false
	pet.scale /= 1.25
	shadow.visible = true
	_set_main_ui(true)
	mode = "front"; state = "listen"; idle_front_t = 0.0
	_go_front_instant()


func _shelf_panel(h: float) -> PanelContainer:
	for c in panel_layer.get_children():
		c.queue_free()
	var p := PanelContainer.new()
	var sb := StyleBoxFlat.new(); sb.bg_color = Color(0.13, 0.09, 0.24, 0.93)
	sb.set_corner_radius_all(30); sb.border_color = Color(0.45, 0.85, 1.0); sb.set_border_width_all(4)
	sb.shadow_color = Color(0.75, 0.35, 1.0, 0.7); sb.shadow_size = 16
	sb.content_margin_left = 16; sb.content_margin_right = 16
	sb.content_margin_top = 12; sb.content_margin_bottom = 12
	p.add_theme_stylebox_override("panel", sb)
	p.position = Vector2(14, 1280 - h - 14)
	p.custom_minimum_size = Vector2(692, h); p.size = Vector2(692, h)
	panel_layer.add_child(p)
	return p


func _tab_row(tabs: Array, current: String, cb: Callable, close_cb: Callable) -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 10)
	for t in tabs:
		var b := Button.new()
		b.custom_minimum_size = Vector2(96, 70)
		b.icon = load(t[1]); b.expand_icon = true
		b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
		var col := Color(1, 0.8, 0.3) if t[0] == current else Color(0.45, 0.85, 1.0)
		for st in ["normal", "hover", "focus", "pressed"]:
			var sb := _neon_box(col, t[0] == current)
			sb.shadow_size = 6; sb.set_border_width_all(3); sb.set_corner_radius_all(18)
			b.add_theme_stylebox_override(st, sb)
		b.pressed.connect(func(): cb.call(t[0]))
		row.add_child(b)
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(sp)
	var x := _icon_btn("", "X", Color(1, 0.4, 0.4), close_cb)
	x.custom_minimum_size = Vector2(70, 70)
	row.add_child(x)
	return row


func _item_cell(icon: Texture2D, badge: String, owned: bool, cb: Callable) -> Control:
	var v := VBoxContainer.new()
	v.add_theme_constant_override("separation", 2)
	var b := Button.new()
	b.custom_minimum_size = Vector2(150, 120)
	b.icon = icon; b.expand_icon = true
	b.icon_alignment = HORIZONTAL_ALIGNMENT_CENTER
	for st in ["normal", "hover", "focus"]:
		var sb := StyleBoxFlat.new(); sb.bg_color = Color(1, 1, 1, 0.12); sb.set_corner_radius_all(18)
		sb.border_color = Color(1, 0.85, 0.4) if owned else Color(1, 1, 1, 0.25); sb.set_border_width_all(2)
		b.add_theme_stylebox_override(st, sb)
	b.pressed.connect(cb)
	v.add_child(b)
	var l := Label.new()
	l.text = badge
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 24)
	l.add_theme_color_override("font_color", Color(0.5, 1, 0.5) if badge == "AD" else Color(1, 0.9, 0.35))
	v.add_child(l)
	return v


func _build_food_panel() -> void:
	panel_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var p := _shelf_panel(300)
	var vb := VBoxContainer.new(); vb.add_theme_constant_override("separation", 8)
	p.add_child(vb)
	var tabs := [["breakfast", "res://ui/food/pancakes.png"], ["sweets", "res://ui/food/cake.png"],
		["fastfood", "res://ui/food/burger.png"], ["fruit", "res://ui/food/apple.png"]]
	vb.add_child(_tab_row(tabs, kitchen_tab, func(t): kitchen_tab = t; _build_food_panel(), _close_kitchen))
	var fsc := ScrollContainer.new()
	fsc.custom_minimum_size = Vector2(0, 175)
	fsc.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	vb.add_child(fsc)
	var grid := HBoxContainer.new()
	grid.add_theme_constant_override("separation", 10)
	fsc.add_child(grid)
	var items: Array = FOOD[kitchen_tab]
	for i in items.size():
		var it: String = items[i]
		var price: int = FOOD_PRICE[i]
		var badge := "AD" if price == 0 else "%d" % price
		grid.add_child(_item_cell(load("res://ui/food/%s.png" % it), badge, false, func(): _buy_food(it, price)))


func _buy_food(item: String, price: int) -> void:
	if food_sprite.visible:
		return
	if price == 0:
		ads.show_rewarded(func(ok): if ok: _serve_food(item, true))
		return
	if int(save.get("coins", 50)) < price:
		_toast("Not enough coins!")
		return
	_add_coins(-price)
	_serve_food(item, false)


func _serve_food(item: String, special: bool) -> void:
	food_sprite.texture = load("res://ui/food/%s.png" % item)
	food_sprite.visible = true
	food_sprite.scale = Vector2.ONE
	food_sprite.position = Vector2(360 - 85, 1280 * 0.62 - 150)
	food_sprite.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(food_sprite, "modulate:a", 1.0, 0.25)
	for bite in 3:
		tw.tween_callback(func(): chew_t = 0.9; _play("happy", 0.15); _sfx("drink" if item in DRINKS else "eat"))
		tw.tween_interval(0.9)
		tw.tween_property(food_sprite, "scale", Vector2.ONE * (1.0 - 0.3 * (bite + 1)), 0.15)
	tw.tween_property(food_sprite, "modulate:a", 0.0, 0.2)
	tw.tween_callback(func():
		food_sprite.visible = false
		var d := _pd()
		var key := "drink" if item in DRINKS else "food"
		d[key] = minf(100.0, float(d[key]) + (45.0 if special else 30.0))
		_save(); _refresh_ui(); _check_rating()
		_add_coins(2)
		ads.maybe_interstitial())


func _toast(t: String) -> void:
	var l := _lbl(t, 32, Color(1, 0.8, 0.8))
	l.position = Vector2(60, 600); l.size = Vector2(600, 60)
	ui.add_child(l)
	var tw := l.create_tween()
	tw.tween_interval(1.2)
	tw.tween_property(l, "modulate:a", 0.0, 0.5)
	tw.tween_callback(l.queue_free)


# ---------------------------------------------------------------- wardrobe
var ward_tab := "shirts"

func _open_wardrobe(tab: String) -> void:
	if mode != "wardrobe":
		_sfx("whoosh")
	mode = "wardrobe"
	ward_tab = tab
	_set_main_ui(false)
	pet.position = Vector3(0, 0.62, -3.0)
	pet.rotation.y = 0.0
	shadow.visible = false
	_play("idle")
	_build_wardrobe_panel()


func _close_wardrobe() -> void:
	for c in panel_layer.get_children():
		c.queue_free()
	_set_main_ui(true)
	shadow.visible = true
	mode = "front"; state = "listen"; idle_front_t = 0.0
	_go_front_instant()


func _owned(id: String) -> bool:
	return id in save.get("owned", [])


func _build_wardrobe_panel() -> void:
	var p := _shelf_panel(380)
	var vb := VBoxContainer.new(); vb.add_theme_constant_override("separation", 8)
	p.add_child(vb)
	var tabs := [["shirts", "res://ui/shirts/hibiscus.jpg"], ["hats", "res://ui/acc_crown.png"], ["glasses", "res://ui/acc_heart_glasses.png"]]
	vb.add_child(_tab_row(tabs, ward_tab, func(t): ward_tab = t; _build_wardrobe_panel(), _close_wardrobe))
	var sc := ScrollContainer.new()
	sc.custom_minimum_size = Vector2(0, 260)
	sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	sc.scroll_deadzone = 24
	vb.add_child(sc)
	var grid := GridContainer.new(); grid.columns = 4
	grid.add_theme_constant_override("h_separation", 10); grid.add_theme_constant_override("v_separation", 4)
	sc.add_child(grid)
	var outfit: Dictionary = _pd().get("outfit", {})
	for cid in COSTUMES:
		if COSTUMES[cid] == ward_tab and ResourceLoader.exists(_costume_path(pet_id, cid)):
			var cbadge := "OK" if _owned("costume_" + cid) else "40"
			grid.add_child(_item_cell(load("res://ui/costume_%s_%s.png" % [pet_id, cid]), cbadge, _costume() == cid, func(): _wear_costume(cid, 40)))
	match ward_tab:
		"shirts":
			grid.add_child(_item_cell(null, "None", outfit.get("shirt", "") == "", func(): _wear("shirt", "", 0)))
			var ci := 0
			for c in SHIRT_COLORS:
				var img := Image.create(64, 64, false, Image.FORMAT_RGBA8); img.fill(SHIRT_COLORS[c])
				var id: String = "color_" + str(c)
				grid.add_child(_item_cell(ImageTexture.create_from_image(img), "OK" if _owned(id) else "10", outfit.get("shirt", "") == id, func(): _wear("shirt", id, 10)))
				ci += 1
			for i in SHIRT_PATTERNS.size():
				var pat: String = SHIRT_PATTERNS[i]
				var id := "pattern_" + pat
				var price := 0 if i >= 4 else 20
				var badge := "OK" if _owned(id) else ("AD" if price == 0 else "20")
				grid.add_child(_item_cell(load("res://ui/shirts/%s.jpg" % pat), badge, outfit.get("shirt", "") == id, func(): _wear("shirt", id, price)))
		"hats", "glasses":
			var slot := "hat" if ward_tab == "hats" else "glasses"
			var list: Array = HATS if slot == "hat" else GLASSES
			grid.add_child(_item_cell(null, "None", outfit.get(slot, "") == "", func(): _wear(slot, "", 0)))
			for i in list.size():
				var id: String = list[i]
				var price := 0 if i == 0 else 30
				var badge := "OK" if _owned(id) else ("AD" if price == 0 else "30")
				if not ResourceLoader.exists("res://models/acc/%s.glb" % id):
					badge = "soon"
				grid.add_child(_item_cell(load("res://ui/acc_%s.png" % id), badge, outfit.get(slot, "") == id, func(): _wear(slot, id, price)))


func _costume() -> String:
	return str(_pd().get("outfit", {}).get("costume", ""))


func _costume_path(pid: String, cid: String) -> String:
	var scn := "res://models/outfits/%s_%s.scn" % [pid, cid]   # built offline (Limo's outfits)
	if ResourceLoader.exists(scn):
		return scn
	return "res://models/outfits/%s_%s.glb" % [pid, cid]


func _wear_costume(cid: String, price: int) -> void:
	var key := "costume_" + cid
	if not _owned(key):
		if int(save.get("coins", 50)) < price:
			_toast("Not enough coins!")
			return
		_add_coins(-price)
		var o: Array = save.get("owned", [])
		o.append(key); save["owned"] = o
	var d := _pd()
	var outfit: Dictionary = d.get("outfit", {})
	# a costume is the whole pet, so it replaces the other clothes
	outfit = {"costume": "" if outfit.get("costume", "") == cid else cid}
	d["outfit"] = outfit
	_save()
	_reload_in_wardrobe()


func _reload_in_wardrobe() -> void:
	var tab := ward_tab
	_close_wardrobe()
	_switch_pet(pet_id)
	_open_wardrobe(tab)
	_play("happy", 0.15)


func _wear(slot: String, id: String, price: int) -> void:
	if id != "" and slot != "shirt" and not ResourceLoader.exists("res://models/acc/%s.glb" % id):
		_toast("Coming soon!")
		return
	if id != "" and not _owned(id):
		if price == 0:
			ads.show_rewarded(func(ok): if ok: _unlock_and_wear(slot, id))
			return
		if int(save.get("coins", 50)) < price:
			_toast("Not enough coins!")
			return
		_add_coins(-price)
	_unlock_and_wear(slot, id)


func _unlock_and_wear(slot: String, id: String) -> void:
	if id != "" and not _owned(id):
		var o: Array = save.get("owned", [])
		o.append(id); save["owned"] = o
	var d := _pd()
	var outfit: Dictionary = d.get("outfit", {})
	var had_costume: bool = outfit.get("costume", "") != ""
	outfit[slot] = id
	outfit["costume"] = ""
	d["outfit"] = outfit
	_save()
	if had_costume:
		_reload_in_wardrobe()
		return
	_apply_outfit()
	_play("happy", 0.15)
	_build_wardrobe_panel()


func _apply_outfit() -> void:
	if ward == null:
		return
	var outfit: Dictionary = _pd().get("outfit", {})
	var sh: String = outfit.get("shirt", "")
	if sh.begins_with("color_"):
		ward.set_shirt("color", SHIRT_COLORS.get(sh.substr(6), Color.WHITE))
	elif sh.begins_with("pattern_"):
		ward.set_shirt("pattern", load("res://ui/shirts/%s.jpg" % sh.substr(8)))
	else:
		ward.set_shirt("", null)
	for slot in ["hat", "glasses"]:
		var id: String = outfit.get(slot, "")
		var path := "res://models/acc/%s.glb" % id
		ward.set_accessory(slot, load(path) if id != "" and ResourceLoader.exists(path) else null, id)


func _wake() -> void:
	if mode != "sleep":
		return
	mode = "front"; state = "listen"; idle_front_t = 0.0
	anim.speed_scale = 1.0
	zzz.visible = false
	create_tween().tween_property(overlay, "color:a", 0.0, 0.6)
	_play("happy", 0.3)
	_save()


func _check_rating() -> void:
	if save.get("rated_prompt", false):
		return
	var d := _pd()
	for k in DECAY_H:
		if float(d.get(k, 0.0)) < 90.0:
			return
	save["rated_prompt"] = true
	_save()
	get_tree().create_timer(3.5).timeout.connect(_show_rating)


func _show_rating() -> void:
	if popup_layer.mouse_filter == Control.MOUSE_FILTER_STOP:
		return
	var p := _panel(520)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 18)
	p.add_child(v)
	v.add_child(_lbl("%s is super happy!" % str(_pd().get("name", "")), 38, Color(1, 0.95, 0.6)))
	v.add_child(_lbl("★★★★★", 72, Color(1, 0.82, 0.2)))
	v.add_child(_lbl("قيّمنا في جوجل إذا أعجبك التطبيق", 30))
	var rb := _icon_btn("", "Rate us", Color(1, 0.8, 0.2), func():
		OS.shell_open(PLAY_URL); _close_popup())
	rb.custom_minimum_size = Vector2(0, 84)
	v.add_child(rb)
	var later := _icon_btn("", "Later", Color(0.6, 0.6, 0.8), _close_popup)
	later.custom_minimum_size = Vector2(0, 70)
	v.add_child(later)


# ================================================================= frame
func _process(delta: float) -> void:
	if not anim:
		return
	anim.advance(delta)
	_update_audio(delta)
	_update_move(delta)
	_update_jaw(delta)
	shadow.position = Vector3(pet.position.x, 0.005, pet.position.z)
	if mode == "sleep":
		var d := _pd()
		d["sleep"] = minf(100.0, float(d["sleep"]) + delta * 12.0)
		meters["sleep"].value = d["sleep"]
		zzz.modulate.a = 0.6 + 0.4 * sin(Time.get_ticks_msec() * 0.004)
		if d["sleep"] >= 100.0:
			_wake(); _check_rating()
	if state == "busy" and mode == "front":
		busy_t -= delta
		if busy_t <= 0.0:
			state = "listen"
			if _is_busy_loop():
				_play("idle")
	if cut_t > 0.0:
		cut_t -= delta
		if cut_t <= 0.0 and mode == "front" and state != "talk":
			_play("idle", 0.35)
	# front pet wanders off if nobody plays with it for a while
	if mode == "front" and state == "listen" and popup_layer.mouse_filter != Control.MOUSE_FILTER_STOP and panel_layer.get_child_count() == 0:
		if idle_front_t < last_idle_t:
			next_fidget = randf_range(6.0, 9.0)
			napping = false
		idle_front_t += delta
		last_idle_t = idle_front_t
		if idle_front_t > next_fidget and cut_t <= 0.0:
			if idle_front_t > 16.0:
				var pick: String = ["sit_shake", "sit_floor", "sit_chair", "situps", "sit2", "sit3", "sit4",
					"sleep1", "sleep2", "sleep3"].pick_random()
				napping = pick.begins_with("sleep")
				# a nap lasts until he's touched (or about a minute)
				_play_ex(pick, 0.6, 0.0 if napping else 25.0 - idle_front_t)
				next_fidget = 999.0
			else:
				_play_ex(FIDGETS.pick_random(), 0.35, 5.0)
				next_fidget = idle_front_t + randf_range(6.0, 9.0)
		if idle_front_t > (75.0 if napping else 25.0):
			cut_t = 0.0
			napping = false
			_start_roam()
	var nm := str(_pd().get("name", "pet")) if pet_id != "" else ""
	match mode:
		"roam": status_lbl.text = "Call \"%s\"!" % nm
		"going_front": status_lbl.text = ""
		"sleep": status_lbl.text = "Shh... sleeping (tap to wake)"
		"kitchen": status_lbl.text = "Pick something yummy!"
		"wardrobe": status_lbl.text = "Dress me up!"
		"video": status_lbl.text = ""
		"naming": status_lbl.text = ""
		_:
			match state:
				"listen": status_lbl.text = "Talk to me!" if mic_ok else ""
				"record": status_lbl.text = "Listening..."
				_: status_lbl.text = ""
	# gentle reminders when a need is low
	_decay_live(delta)


var _decay_acc := 0.0
func _decay_live(delta: float) -> void:
	_decay_acc += delta
	if _decay_acc < 5.0 or pet_id == "":
		return
	_decay_acc = 0.0
	_decay_needs()
	_refresh_ui()
	for k in meters:
		meters[k].modulate = Color(1, 0.6, 0.6) if meters[k].value < 25.0 else Color.WHITE


func _update_move(delta: float) -> void:
	if mode != "roam" and mode != "going_front":
		return
	var to := move_target - pet.position; to.y = 0
	var dist := to.length()
	if dist < 0.05:
		if mode == "going_front":
			anim.speed_scale = 1.0
			mode = "front"; idle_front_t = 0.0; state = "busy"; busy_t = 1.6
			pet.rotation.y = 0.0
			_play("happy", 0.2)
		else:
			if roam_wait <= 0.0:
				roam_wait = randf_range(2.0, 5.0)
				_play("idle", 0.3)
			roam_wait -= delta
			if roam_wait <= 0.0:
				_pick_roam_target()
		return
	var dir := to / dist
	pet.position += dir * minf(dist, move_speed * delta)
	var yaw := atan2(dir.x, dir.z)
	pet.rotation.y = lerp_angle(pet.rotation.y, yaw, minf(1.0, delta * 8.0))


func _update_jaw(delta: float) -> void:
	if jaw < 0:
		return
	var target := 0.0
	if state == "talk" and voice and voice.playing and env_curve.size() > 0:
		talk_t += delta * PET_PITCH
		var i := int(talk_t * ENV_RATE)
		if i < env_curve.size():
			target = env_curve[i]
	if chew_t > 0.0:
		chew_t -= delta
		target = 0.5 + 0.5 * sin(chew_t * 18.0)
	var spd := 25.0 if target > jaw_open else 14.0
	jaw_open = lerpf(jaw_open, target, minf(1.0, delta * spd))
	# fully closed at -45 deg, open at +2 deg around the jaw hinge
	var ang := deg_to_rad(lerpf(jaw_deg.x, jaw_deg.y, jaw_open))
	var pose := jaw_rest * Transform3D(Basis(jaw_axis, ang), Vector3.ZERO)
	skel.set_bone_pose_rotation(jaw, pose.basis.get_rotation_quaternion())


# ================================================================= touch
func _unhandled_input(event: InputEvent) -> void:
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed:
		pos = event.position
	else:
		return
	if not pet or mode in ["naming", "kitchen", "wardrobe", "video"]:
		return
	if mode == "sleep":
		_wake(); return
	if mode == "roam":
		_call_pet(); return
	if state == "talk" or mode != "front":
		return
	var head := _bone_screen("Head")
	var belly := _bone_screen("Spine1")
	var feet := (_bone_screen("LeftFoot") + _bone_screen("RightFoot")) * 0.5
	var scale_px := absf(head.y - feet.y)
	idle_front_t = 0.0
	if napping:
		# woken from a nap: stretch first
		napping = false
		idle_front_t = 0.0
		_play_ex("stretch", 0.3, 4.5); state = "busy"; busy_t = 4.0
		return
	var zone := ""
	if pos.distance_to(head) < scale_px * 0.3: zone = "head"
	elif pos.distance_to(belly) < scale_px * 0.28: zone = "belly"
	elif pos.distance_to(feet) < scale_px * 0.2: zone = "feet"
	if zone == "":
		return
	var now := Time.get_ticks_msec() / 1000.0
	tap_n = tap_n + 1 if zone == tap_zone and now - tap_last < 1.6 else 1
	tap_zone = zone; tap_last = now
	match zone:
		"head":
			if tap_n >= 3:
				tap_n = 0
				_fall_combo()
			else:
				_sfx("oops")
				if tap_n == 2 and EX.has("dizzy"):
					_play_ex("dizzy", 0.1, 3.0); state = "busy"; busy_t = 3.0
				else:
					_play("head", 0.1); state = "busy"; busy_t = 2.0
		"belly":
			_sfx("giggle")
			if tap_n >= 4:
				tap_n = 0
				_fall_combo()
				_sfx("giggle")
			else:
				_play("belly", 0.1); state = "busy"; busy_t = 2.0
		"feet":
			var r := randf()
			if r < 0.3 and EX.has("slide"):
				_play_ex("slide", 0.15); state = "busy"; busy_t = 1.6
				_sfx("whoosh")
			elif r < 0.6 and EX.has("sit_floor"):
				_play_ex("sit_floor", 0.25, 3.0); state = "busy"; busy_t = 3.0
			else:
				_play("sad", 0.2); state = "busy"; busy_t = 2.5


func _bone_screen(bname: String) -> Vector2:
	var b := skel.find_bone(bname)
	if b < 0:
		return Vector2(-9999, -9999)
	var p := skel.global_transform * skel.get_bone_global_pose(b).origin
	return cam.unproject_position(p)


# ================================================================= audio
func _start_audio() -> void:
	if OS.get_name() == "Android":
		get_tree().on_request_permissions_result.connect(func(perm: String, granted: bool):
			if granted and "RECORD_AUDIO" in perm and mic_player:
				mic_player.stop(); mic_player.play())
		OS.request_permissions()
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, "Mic")
	AudioServer.set_bus_volume_db(idx, -80.0)
	AudioServer.set_bus_send(idx, "Master")
	cap = AudioEffectCapture.new()
	cap.buffer_length = 0.5
	AudioServer.add_bus_effect(idx, cap)
	mic_player = AudioStreamPlayer.new()
	mic_player.stream = AudioStreamMicrophone.new()
	mic_player.bus = "Mic"
	add_child(mic_player)
	mic_player.play()
	voice = AudioStreamPlayer.new()
	voice.pitch_scale = PET_PITCH
	add_child(voice)
	voice.finished.connect(func():
		state = "listen"; cap.clear_buffer(); _play("idle"))
	mic_ok = true
	_naming_prompt()


func _listening() -> bool:
	if mode == "naming":
		return naming_lbl != null and is_instance_valid(naming_lbl)
	return mode in ["front", "roam", "kitchen", "wardrobe"] and popup_layer.mouse_filter != Control.MOUSE_FILTER_STOP


func _update_audio(delta: float) -> void:
	if not mic_ok:
		return
	var n := cap.get_frames_available()
	if n <= 0:
		return
	var buf := cap.get_buffer(n)
	if deaf_t > 0.0:
		deaf_t -= delta
		return
	if state == "talk" or (state == "busy" and mode != "naming") or not _listening():
		if state == "record":
			state = "listen"
		return
	var s := 0.0
	for f in buf:
		s += f.x * f.x
	var rms := sqrt(s / max(1, buf.size()))
	if state == "listen":
		noise_floor = lerpf(noise_floor, rms, 0.02) if rms < noise_floor * 3.0 else noise_floor
		talk_threshold = clampf(noise_floor * 3.0, 0.006, 0.05)
		if rms > talk_threshold:
			state = "record"; rec = PackedVector2Array(); quiet_t = 0.0
			rec.append_array(buf)
	elif state == "record":
		rec.append_array(buf)
		quiet_t = quiet_t + delta if rms < talk_threshold * 0.6 else 0.0
		var secs := rec.size() / AudioServer.get_mix_rate()
		if quiet_t > SILENCE_END or secs > MAX_REC:
			state = "listen"
			if secs - quiet_t > 0.25:
				_on_utterance()


func _mono(keep: int) -> PackedFloat32Array:
	var m := PackedFloat32Array(); m.resize(keep)
	for i in keep:
		m[i] = rec[i].x
	return m


func _on_utterance() -> void:
	var rate := AudioServer.get_mix_rate()
	var keep := clampi(int(rec.size() - quiet_t * rate * 0.7), 1, rec.size())
	if mode == "naming":
		_naming_got(_mono(keep))
		return
	var heard_name := false
	if name_templates.size() == 2 and keep / rate < 2.5:
		var f := NM.features(NM.prepare(_mono(keep), rate))
		var d := minf(NM.dtw(f, name_templates[0]), NM.dtw(f, name_templates[1]))
		heard_name = d < name_limit
	if mode == "roam":
		if heard_name:
			_call_pet()
		return
	if mode == "video":
		return
	if heard_name:
		idle_front_t = 0.0
	_talk_back(keep)


func _talk_back(keep: int) -> void:
	var rate := AudioServer.get_mix_rate()
	var data := PackedByteArray(); data.resize(keep * 2)
	var peak := 0.001
	for i in keep:
		peak = maxf(peak, absf(rec[i].x))
	var gain := minf(0.9 / peak, 6.0)
	env_curve = PackedFloat32Array()
	var step := int(rate / ENV_RATE)
	var acc := 0.0
	for i in keep:
		var v := clampf(rec[i].x * gain, -1.0, 1.0)
		data.encode_s16(i * 2, int(v * 32767))
		acc += v * v
		if (i + 1) % step == 0:
			env_curve.append(sqrt(acc / step)); acc = 0.0
	var emax := 0.0001
	for e in env_curve:
		emax = maxf(emax, e)
	for k in env_curve.size():
		env_curve[k] = clampf((env_curve[k] / emax - 0.12) / 0.55, 0.0, 1.0)
	var wav := AudioStreamWAV.new()
	wav.format = AudioStreamWAV.FORMAT_16_BITS
	wav.mix_rate = int(rate)
	wav.stereo = false
	wav.data = data
	voice.stream = wav
	state = "talk"
	talk_t = 0.0
	idle_front_t = 0.0
	_play("happy", 0.2)
	voice.play()
