extends Node
## Global settings, save data and helpers for Hover Strike.

const PACKAGE := "com.khaled.naughtytank"
const SUPPORT_EMAIL := "eng.khaled.musician@gmail.com"
const SAVE_PATH := "user://save.cfg"

## Weapons, in the order the player unlocks/cycles them.
## dmg = damage per hit, rate = seconds between shots, speed = projectile speed,
## splash = explosion radius, ammo = -1 for unlimited.
const WEAPONS := {
	"shell": {"name": "CANNON SHELL", "dmg": 22.0, "rate": 0.32, "speed": 95.0, "splash": 3.0, "ammo": -1, "color": Color(1.0, 0.8, 0.3)},
	"mgun": {"name": "MACHINE GUN", "dmg": 5.0, "rate": 0.07, "speed": 130.0, "splash": 0.8, "ammo": 400, "color": Color(1.0, 1.0, 0.6)},
	"napalm": {"name": "FIRE", "dmg": 6.0, "rate": 0.06, "speed": 40.0, "splash": 2.5, "ammo": 300, "color": Color(1.0, 0.4, 0.05)},
	"freeze": {"name": "FREEZE", "dmg": 10.0, "rate": 0.45, "speed": 70.0, "splash": 4.0, "ammo": 30, "color": Color(0.5, 0.85, 1.0)},
	"electric": {"name": "ELECTRIC", "dmg": 4.5, "rate": 0.12, "speed": 0.0, "splash": 0.0, "ammo": 160, "color": Color(0.6, 0.8, 1.0)},
	"missile": {"name": "MISSILES", "dmg": 45.0, "rate": 0.7, "speed": 55.0, "splash": 6.0, "ammo": 24, "color": Color(1.0, 0.55, 0.15)},
	"mega": {"name": "MEGA BOMB", "dmg": 400.0, "rate": 1.5, "speed": 45.0, "splash": 22.0, "ammo": 2, "color": Color(1.0, 0.9, 0.3)},
}
const WEAPON_ORDER := ["shell", "mgun", "napalm", "freeze", "electric", "missile", "mega"]

## Icon for a weapon or pickup (ui/w_<name>.png), or null while the art is missing.
func icon(name: String) -> Texture2D:
	var path := "res://ui/w_%s.png" % name
	return load(path) if ResourceLoader.exists(path) else null

const MAX_STAGE := 3
var level := 1
var best_level := 1
var rated := false
var rate_asks := 0
var sound_on := true
var music_vol := 0.8
var sfx_vol := 1.0
var coop := {}          # set while an online co-op mission is running: code, host, seed, stage


func _ready() -> void:
	load_data()
	# separate buses so the music can be turned down while battle sounds stay
	for bus in ["Music", "SFX"]:
		if AudioServer.get_bus_index(bus) == -1:
			AudioServer.add_bus()
			AudioServer.set_bus_name(AudioServer.bus_count - 1, bus)
			AudioServer.set_bus_send(AudioServer.bus_count - 1, "Master")
	apply_volumes()


func apply_volumes() -> void:
	for pair in [["Music", music_vol], ["SFX", sfx_vol]]:
		var i := AudioServer.get_bus_index(pair[0])
		if i != -1:
			AudioServer.set_bus_volume_db(i, linear_to_db(maxf(pair[1], 0.0001)))
			AudioServer.set_bus_mute(i, pair[1] <= 0.001)


func load_data() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE_PATH) != OK:
		return
	best_level = int(cf.get_value("game", "best_level", 1))
	level = clampi(best_level, 1, MAX_STAGE)
	rated = bool(cf.get_value("game", "rated", false))
	rate_asks = int(cf.get_value("game", "rate_asks", 0))
	sound_on = bool(cf.get_value("game", "sound_on", true))
	music_vol = float(cf.get_value("game", "music_vol", 0.8))
	sfx_vol = float(cf.get_value("game", "sfx_vol", 1.0))


func save_data() -> void:
	var cf := ConfigFile.new()
	cf.set_value("game", "best_level", best_level)
	cf.set_value("game", "rated", rated)
	cf.set_value("game", "rate_asks", rate_asks)
	cf.set_value("game", "sound_on", sound_on)
	cf.set_value("game", "music_vol", music_vol)
	cf.set_value("game", "sfx_vol", sfx_vol)
	cf.save(SAVE_PATH)


func open_store_page() -> void:
	rated = true
	save_data()
	if OS.get_name() == "Android":
		OS.shell_open("market://details?id=" + PACKAGE)
	else:
		OS.shell_open("https://play.google.com/store/apps/details?id=" + PACKAGE)


## Loads a GLB, scales it so its largest horizontal side is `size` metres,
## centres it and puts its lowest point at y = 0. Front of the models faces +Z.
func make_model(name: String, size: float, view_dist := 0.0) -> Node3D:
	var holder := Node3D.new()
	var m: Node3D = load("res://models/%s.glb" % name).instantiate()
	holder.add_child(m)
	var aabb := AABB()
	var first := true
	for mi in m.find_children("*", "MeshInstance3D", true, false):
		var xf := Transform3D.IDENTITY
		var n: Node = mi
		while n != null and n != holder:
			if n is Node3D:
				xf = (n as Node3D).transform * xf
			n = n.get_parent()
		var a: AABB = xf * (mi as MeshInstance3D).mesh.get_aabb()
		if view_dist > 0.0:
			(mi as MeshInstance3D).visibility_range_end = view_dist
		aabb = a if first else aabb.merge(a)
		first = false
	var s := size / maxf(maxf(aabb.size.x, aabb.size.z), 0.001)
	m.scale = Vector3.ONE * s
	var c := aabb.get_center()
	m.position = Vector3(-c.x * s, -aabb.position.y * s, -c.z * s)
	holder.set_meta("height", aabb.size.y * s)
	holder.set_meta("half", Vector2(aabb.size.x, aabb.size.z) * s * 0.5)
	return holder
