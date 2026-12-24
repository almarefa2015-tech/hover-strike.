extends SceneTree
# Offline: retarget animations from a source rigged GLB onto target rigs (world-space delta method).
# usage: godot -s tools/retarget.gd -- src.glb "clipA=nameA,clipB=nameB" out_dir target1.glb target2.glb ...
const FPS := 30.0

func _skel(root: Node) -> Skeleton3D:
	return root.find_children("*", "Skeleton3D", true, false)[0]

func _anim(root: Node) -> AnimationPlayer:
	return root.find_children("*", "AnimationPlayer", true, false)[0]

func _order(sk: Skeleton3D) -> Array:
	var out := []
	var q := []
	for b in sk.get_bone_count():
		if sk.get_bone_parent(b) < 0: q.append(b)
	while q.size() > 0:
		var b: int = q.pop_front()
		out.append(b)
		for c in sk.get_bone_children(b): q.append(c)
	return out

func _track_for(a: Animation, bone: String, type: int) -> int:
	for i in a.get_track_count():
		if a.track_get_type(i) == type and String(a.track_get_path(i)).ends_with(":" + bone):
			return i
	return -1

var pin_xz := true   # we move the pet ourselves; keep the hips over the spot
func retarget(src_root: Node, a: Animation, dst_root: Node) -> Animation:
	var ss := _skel(src_root); var ds := _skel(dst_root)
	var sp := String(src_root.get_path_to(ss)); var dp := String(dst_root.get_path_to(ds))
	var s_order := _order(ss); var d_order := _order(ds)
	var s_rg := {}; var d_rg := {}
	for b in ss.get_bone_count(): s_rg[ss.get_bone_name(b)] = ss.get_bone_global_rest(b).basis.get_rotation_quaternion()
	for b in ds.get_bone_count(): d_rg[ds.get_bone_name(b)] = ds.get_bone_global_rest(b).basis.get_rotation_quaternion()
	var rtracks := {}
	for b in ss.get_bone_count():
		rtracks[ss.get_bone_name(b)] = _track_for(a, ss.get_bone_name(b), Animation.TYPE_ROTATION_3D)
	var hips := "Hips"
	var ptrack := _track_for(a, hips, Animation.TYPE_POSITION_3D)
	var out := Animation.new()
	out.length = a.length
	var dtr := {}
	for b in d_order:
		var n := ds.get_bone_name(b)
		if s_rg.has(n):
			var t := out.add_track(Animation.TYPE_ROTATION_3D)
			out.track_set_path(t, NodePath("%s:%s" % [dp, n]))
			dtr[n] = t
	var pt := -1
	var ratio := 1.0
	if ptrack >= 0 and ds.find_bone(hips) >= 0:
		pt = out.add_track(Animation.TYPE_POSITION_3D)
		out.track_set_path(pt, NodePath("%s:%s" % [dp, hips]))
		ratio = ds.get_bone_rest(ds.find_bone(hips)).origin.y / maxf(0.0001, ss.get_bone_rest(ss.find_bone(hips)).origin.y)
	var frames := int(ceil(a.length * FPS))
	for f in frames + 1:
		var t := minf(a.length, f / FPS)
		var sg := {}
		for b in s_order:
			var n := ss.get_bone_name(b)
			var lq: Quaternion = ss.get_bone_rest(b).basis.get_rotation_quaternion()
			if rtracks[n] >= 0:
				lq = a.rotation_track_interpolate(rtracks[n], t)
			var par := ss.get_bone_parent(b)
			sg[n] = (sg[ss.get_bone_name(par)] * lq) if par >= 0 else lq
		var dg := {}
		for b in d_order:
			var n := ds.get_bone_name(b)
			var par := ds.get_bone_parent(b)
			var pg: Quaternion = dg[ds.get_bone_name(par)] if par >= 0 else Quaternion.IDENTITY
			var g: Quaternion
			if sg.has(n):
				g = (sg[n] * s_rg[n].inverse()) * d_rg[n]
			else:
				g = pg * ds.get_bone_rest(b).basis.get_rotation_quaternion()
			dg[n] = g
			if dtr.has(n):
				out.rotation_track_insert_key(dtr[n], t, (pg.inverse() * g).normalized())
		if pt >= 0:
			var p: Vector3 = a.position_track_interpolate(ptrack, t)
			var sr: Vector3 = ss.get_bone_rest(ss.find_bone(hips)).origin
			var dr: Vector3 = ds.get_bone_rest(ds.find_bone(hips)).origin
			var np: Vector3 = dr + (p - sr) * ratio
			if pin_xz:
				np = Vector3(dr.x, np.y, dr.z)
			out.position_track_insert_key(pt, t, np)
	return out

func _init():
	var args := OS.get_cmdline_user_args()
	var src_root: Node = load(args[0]).instantiate()
	var sap := _anim(src_root)
	var map := {}
	for kv in args[1].split(","):
		var p := kv.split("=")
		map[p[0]] = p[1]
	var out_dir: String = args[2]
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(out_dir))
	for i in range(3, args.size()):
		var dst_root: Node = load(args[i]).instantiate()
		var lib := AnimationLibrary.new()
		for clip in map:
			var name: String = clip
			if not sap.has_animation(clip):
				for l in sap.get_animation_list():
					if l.ends_with(clip): name = l
			if not sap.has_animation(name):
				print("missing ", clip); continue
			var r := retarget(src_root, sap.get_animation(name), dst_root)
			r.compress()
			lib.add_animation(map[clip], r)
		var fn: String = out_dir + "/" + args[i].get_file().get_basename() + ".res"
		ResourceSaver.save(lib, fn)
		print("saved ", fn, " ", lib.get_animation_list().size())
		dst_root.free()
	quit()
