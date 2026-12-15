extends Node
## Talking Pets (test build): the fox repeats what you say in a funny voice,
## reacts to taps on head and belly, and dances.

const PET_PITCH := 1.5
var TALK_THRESHOLD := 0.012      # RMS level that counts as speech (adapts to room noise)
var noise_floor := 0.003
var level_bar: ProgressBar
const SILENCE_END := 0.7         # seconds of quiet that end a sentence
const MAX_REC := 6.0

# animation indices inside the GLB (identified from renders)
const A_IDLE := "human_000027"
const A_HAPPY := "human_000000"
const A_BELLY := "human_000003"
const A_HEAD := "human_000025"
const A_JUMP := "human_000026"
const A_SAD := "human_000050"
const A_DANCE := "human_000055"
const A_SING := "human_000063"

var world: Node3D
var pet: Node3D
var skel: Skeleton3D
var anim: AnimationPlayer
var jaw := -1
var jaw_rest: Transform3D
var jaw_axis := Vector3.RIGHT
var jaw_open := 0.0
var talk_t := 0.0
var cam: Camera3D
var ui: Control
var status_lbl: Label

# audio
var cap: AudioEffectCapture
var mic_player: AudioStreamPlayer
var voice: AudioStreamPlayer
var state := "listen"   # listen / record / talk / busy
var rec := PackedVector2Array()
var quiet_t := 0.0
var env_curve := PackedFloat32Array()
const ENV_RATE := 30.0
var mic_ok := false
var busy_t := 0.0


func _ready() -> void:
	var intro: Control = load("res://scripts/intro.gd").new()
	var layer := CanvasLayer.new(); layer.layer = 10
	add_child(layer); layer.add_child(intro)
	_build_world()
	_build_ui()
	intro.done.connect(func():
		layer.queue_free()
		_start_audio())


# ---------------------------------------------------------------- world
func _build_world() -> void:
	world = Node3D.new(); add_child(world)
	var we := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var sm := ProceduralSkyMaterial.new()
	sm.sky_top_color = Color(0.45, 0.72, 0.98)
	sm.sky_horizon_color = Color(0.85, 0.93, 1.0)
	sm.ground_horizon_color = Color(0.85, 0.93, 1.0)
	sm.ground_bottom_color = Color(0.6, 0.8, 0.6)
	sky.sky_material = sm
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.95, 0.95, 1.0)
	env.ambient_light_energy = 0.55
	we.environment = env
	world.add_child(we)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-40, 25, 0)
	sun.light_energy = 0.75
	sun.shadow_enabled = true
	world.add_child(sun)
	var fill := DirectionalLight3D.new()
	fill.rotation_degrees = Vector3(-15, -150, 0)
	fill.light_energy = 0.25
	world.add_child(fill)
	# soft floor disc
	var floor_mi := MeshInstance3D.new()
	var cyl := CylinderMesh.new(); cyl.top_radius = 1.4; cyl.bottom_radius = 1.4; cyl.height = 0.04
	floor_mi.mesh = cyl
	var fmat := StandardMaterial3D.new(); fmat.albedo_color = Color(0.55, 0.78, 0.5)
	floor_mi.material_override = fmat
	floor_mi.position.y = -0.02
	world.add_child(floor_mi)

	pet = load("res://models/fox.glb").instantiate()
	world.add_child(pet)
	skel = pet.find_children("*", "Skeleton3D", true, false)[0]
	anim = pet.find_children("*", "AnimationPlayer", true, false)[0]
	anim.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	for a in [A_IDLE, A_HAPPY, A_DANCE, A_SING, A_SAD]:
		if anim.has_animation(a):
			anim.get_animation(a).loop_mode = Animation.LOOP_LINEAR
	jaw = skel.find_bone("Jaw")
	if jaw >= 0:
		jaw_rest = skel.get_bone_rest(jaw)
		jaw_axis = (skel.get_bone_global_rest(jaw).basis.inverse() * Vector3.RIGHT).normalized()
	anim.animation_finished.connect(func(_n): _play(A_IDLE))
	_play(A_IDLE)

	cam = Camera3D.new()
	cam.fov = 40
	world.add_child(cam)
	cam.position = Vector3(0, 1.0, 5.4)
	cam.look_at(Vector3(0, 0.85, 0))


func _play(a: String, blend := 0.25) -> void:
	if anim.has_animation(a):
		anim.play(a, blend)


# ---------------------------------------------------------------- ui
func _btn(text: String, col: Color, cb: Callable) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(150, 110)
	b.add_theme_font_size_override("font_size", 30)
	for st in ["normal", "hover", "pressed", "focus"]:
		var sb := StyleBoxFlat.new()
		sb.bg_color = col.darkened(0.15 if st == "pressed" else 0.0)
		sb.set_corner_radius_all(28)
		sb.border_color = Color(0.35, 0.85, 1.0)
		sb.set_border_width_all(4)
		sb.shadow_color = Color(0.7, 0.3, 1.0, 0.75)
		sb.shadow_size = 12
		b.add_theme_stylebox_override(st, sb)
	b.add_theme_color_override("font_color", Color.WHITE)
	b.add_theme_color_override("font_outline_color", Color(0.15, 0.05, 0.3))
	b.add_theme_constant_override("outline_size", 8)
	b.pressed.connect(cb)
	return b


func _build_ui() -> void:
	var layer := CanvasLayer.new(); add_child(layer)
	ui = Control.new(); ui.set_anchors_preset(Control.PRESET_FULL_RECT)
	ui.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(ui)
	status_lbl = Label.new()
	status_lbl.set_anchors_preset(Control.PRESET_TOP_WIDE)
	status_lbl.offset_top = 40; status_lbl.offset_bottom = 110
	status_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	status_lbl.add_theme_font_size_override("font_size", 34)
	status_lbl.add_theme_color_override("font_outline_color", Color(0.1, 0.2, 0.4))
	status_lbl.add_theme_constant_override("outline_size", 10)
	ui.add_child(status_lbl)
	level_bar = ProgressBar.new()
	level_bar.set_anchors_preset(Control.PRESET_TOP_WIDE)
	level_bar.offset_top = 115; level_bar.offset_bottom = 135
	level_bar.offset_left = 200; level_bar.offset_right = -200
	level_bar.show_percentage = false
	ui.add_child(level_bar)
	var row := HBoxContainer.new()
	row.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	row.offset_top = -170; row.offset_bottom = -40
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", 24)
	ui.add_child(row)
	row.add_child(_btn("Dance", Color(0.95, 0.4, 0.7), func(): _do(A_DANCE, 6.0)))
	row.add_child(_btn("Sing", Color(0.4, 0.6, 1.0), func(): _do(A_SING, 4.0)))
	row.add_child(_btn("Jump", Color(1.0, 0.65, 0.2), func(): _do(A_JUMP, 0.0)))


func _do(a: String, dur: float) -> void:
	if state == "talk":
		return
	_play(a, 0.15)
	if dur > 0.0:
		state = "busy"; busy_t = dur


# ---------------------------------------------------------------- touch
func _unhandled_input(event: InputEvent) -> void:
	var pos := Vector2.ZERO
	if event is InputEventScreenTouch and event.pressed:
		pos = event.position
	elif event is InputEventMouseButton and event.pressed:
		pos = event.position
	else:
		return
	if state == "talk":
		return
	# figure out which body part was tapped using bone screen positions
	var head := _bone_screen("Head")
	var belly := _bone_screen("Spine1")
	var feet := (_bone_screen("LeftFoot") + _bone_screen("RightFoot")) * 0.5
	var scale_px := absf(head.y - feet.y)
	if pos.distance_to(head) < scale_px * 0.28:
		_play(A_HEAD, 0.1); state = "busy"; busy_t = 0.0
	elif pos.distance_to(belly) < scale_px * 0.25:
		_play(A_BELLY, 0.1); state = "busy"; busy_t = 0.0
	elif pos.distance_to(feet) < scale_px * 0.2:
		_play(A_SAD, 0.2); state = "busy"; busy_t = 2.5


func _bone_screen(name: String) -> Vector2:
	var b := skel.find_bone(name)
	if b < 0:
		return Vector2(-9999, -9999)
	var p := skel.global_transform * skel.get_bone_global_pose(b).origin
	return cam.unproject_position(p)


# ---------------------------------------------------------------- audio
func _start_audio() -> void:
	if OS.get_name() == "Android":
		get_tree().on_request_permissions_result.connect(func(perm: String, granted: bool):
			if granted and "RECORD_AUDIO" in perm and mic_player:
				mic_player.stop(); mic_player.play())
		OS.request_permissions()
	var idx := AudioServer.bus_count
	AudioServer.add_bus(idx)
	AudioServer.set_bus_name(idx, "Mic")
	# keep the bus processing (a muted bus may skip its effects); just make it silent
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
		state = "listen"; cap.clear_buffer(); _play(A_IDLE))
	mic_ok = true


func _process(delta: float) -> void:
	anim.advance(delta)
	_update_audio(delta)
	_update_jaw(delta)
	if state == "busy":
		busy_t -= delta
		if busy_t <= 0.0 and not anim.current_animation in [A_HEAD, A_BELLY, A_JUMP]:
			state = "listen"
			_play(A_IDLE)
		elif busy_t <= 0.0 and not anim.is_playing():
			state = "listen"
	match state:
		"listen": status_lbl.text = "Talk to me!" if mic_ok else ""
		"record": status_lbl.text = "Listening..."
		"talk": status_lbl.text = ""
		_: status_lbl.text = ""


func _update_audio(delta: float) -> void:
	if not mic_ok:
		return
	var n := cap.get_frames_available()
	if n <= 0:
		return
	var buf := cap.get_buffer(n)
	if state == "talk" or state == "busy":
		return
	var s := 0.0
	for f in buf:
		s += f.x * f.x
	var rms := sqrt(s / max(1, buf.size()))
	if state == "listen":
		noise_floor = lerpf(noise_floor, rms, 0.02) if rms < noise_floor * 3.0 else noise_floor
		TALK_THRESHOLD = clampf(noise_floor * 3.0, 0.006, 0.05)
	if level_bar:
		level_bar.value = clampf(rms / 0.08, 0.0, 1.0) * 100.0
	if state == "listen":
		if rms > TALK_THRESHOLD:
			state = "record"; rec = PackedVector2Array(); quiet_t = 0.0
			rec.append_array(buf)
	elif state == "record":
		rec.append_array(buf)
		quiet_t = quiet_t + delta if rms < TALK_THRESHOLD * 0.6 else 0.0
		var secs := rec.size() / AudioServer.get_mix_rate()
		if quiet_t > SILENCE_END or secs > MAX_REC:
			if secs - quiet_t > 0.25:
				_talk_back()
			else:
				state = "listen"


func _talk_back() -> void:
	var rate := AudioServer.get_mix_rate()
	var keep := int(rec.size() - quiet_t * rate * 0.7)
	keep = clampi(keep, 1, rec.size())
	var data := PackedByteArray(); data.resize(keep * 2)
	# normalise volume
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
	# normalise the mouth curve: loud syllables open fully, pauses close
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
	_play(A_HAPPY, 0.2)
	voice.play()


func _update_jaw(delta: float) -> void:
	if jaw < 0:
		return
	var target := 0.0
	if state == "talk" and voice.playing and env_curve.size() > 0:
		talk_t += delta * PET_PITCH
		var i := int(talk_t * ENV_RATE)
		if i < env_curve.size():
			target = env_curve[i]
	# open fast, close a bit slower so syllables read clearly
	var spd := 25.0 if target > jaw_open else 14.0
	jaw_open = lerpf(jaw_open, target, minf(1.0, delta * spd))
	# fully closed at -45 deg, open at +2 deg around the jaw hinge
	var ang := deg_to_rad(lerpf(-45.0, 2.0, jaw_open))
	var pose := jaw_rest * Transform3D(Basis(jaw_axis, ang), Vector3.ZERO)
	skel.set_bone_pose_rotation(jaw, pose.basis.get_rotation_quaternion())
