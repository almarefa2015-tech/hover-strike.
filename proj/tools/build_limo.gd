extends SceneTree
# Offline: turn the Hyper3D Limo rig into res://models/limo.scn (adds a JawX bone for talking,
# copies the 10 base clips from the panda) and writes res://anims/bN/limo.res for every move pack.
const RT := preload("res://tools/rt_lib.gd")
# env LIMO_SRC / LIMO_NAME build an outfit (e.g. res://models/outfits/limo_cap_src.glb, limo_cap)
var OUTFIT := OS.get_environment("LIMO_NAME") != ""

func _smooth(e0: float, e1: float, x: float) -> float:
	return clampf((x - e0) / (e1 - e0), 0.0, 1.0)

func add_jaw(root: Node) -> void:
	var sk: Skeleton3D = root.find_children("*", "Skeleton3D", true, false)[0]
	var mi: MeshInstance3D = root.find_children("*", "MeshInstance3D", true, false)[0]
	var head := sk.find_bone("Head")
	var hg := sk.get_bone_global_rest(head)
	var H := hg.origin
	var S := mi.get_aabb().size.y / 1.9
	var pivot := Vector3(H.x if OUTFIT else -0.07, H.y + 0.11 * S, H.z + 0.094 * S)
	var jb := sk.get_bone_count()
	sk.add_bone("JawX")
	sk.set_bone_parent(jb, head)
	var gl := Transform3D(Basis(), pivot)
	sk.set_bone_rest(jb, hg.affine_inverse() * gl)
	sk.reset_bone_pose(jb)
	var skin: Skin = mi.skin.duplicate()
	skin.add_named_bind("JawX", gl.affine_inverse())
	var bind_i := skin.get_bind_count() - 1
	mi.skin = skin
	var old: ArrayMesh = mi.mesh
	var arr := old.surface_get_arrays(0)
	var mat := old.surface_get_material(0)
	var v: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
	var bo: PackedInt32Array = arr[Mesh.ARRAY_BONES]
	var we: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
	var K := bo.size() / v.size()
	# the auto-rig tied the tail to the right hand: give those tail vertices to the hips
	var hips_i := -1
	for bi in skin.get_bind_count():
		if skin.get_bind_name(bi) == "Hips": hips_i = bi
	var tail_n := 0
	for i in v.size():
		var p := v[i]
		if p.z > -0.15 * S or p.y > 0.65 * S: continue
		var moved := false
		for k in K:
			var bn := String(skin.get_bind_name(bo[i*K+k]))
			if we[i*K+k] > 0.0 and (bn.contains("Hand") or bn.contains("Arm")):
				bo[i*K+k] = hips_i; moved = true
		if moved: tail_n += 1
	print("tail verts ", tail_n)
	# the auto-rig put the big head mostly on Spine2/shoulders: hand it to the Head bone
	var head_i := -1
	for bi in skin.get_bind_count():
		if skin.get_bind_name(bi) == "Head": head_i = bi
	var hn := 0
	for i in v.size():
		var p := v[i]
		var f := _smooth(H.y - 0.09 * S, H.y + 0.05 * S, p.y)
		if f <= 0.0: continue
		var armw := 0.0
		for k in K:
			var bn := String(skin.get_bind_name(bo[i*K+k]))
			if bn.contains("Hand") or bn.contains("Arm"): armw += we[i*K+k]
		if armw > 0.25 and (not OUTFIT or p.y < H.y + 0.18 * S): continue
		var slot := -1
		var lo := 0
		for k in K:
			we[i*K+k] *= (1.0 - f)
			if bo[i*K+k] == head_i and we[i*K+k] > 0.0: slot = k
			if we[i*K+k] < we[i*K+lo]: lo = k
		if slot < 0:
			slot = lo; we[i*K+slot] = 0.0; bo[i*K+slot] = head_i
		we[i*K+slot] += f
		var tot := 0.0
		for k in K: tot += we[i*K+k]
		for k in K: we[i*K+k] /= tot
		hn += 1
	print("head verts ", hn)
	var n := 0
	for i in v.size():
		var p := v[i]
		var w := _smooth(H.y + 0.115 * S, H.y + 0.085 * S, p.y) * _smooth(H.y - 0.06 * S, H.y, p.y) \
			* _smooth(0.24 * S, 0.15 * S, absf(p.x - pivot.x)) * _smooth(H.z + 0.144 * S, H.z + 0.244 * S, p.z)
		if w <= 0.001: continue
		n += 1
		var lo := 0
		for k in K:
			we[i*K+k] *= (1.0 - w)
			if we[i*K+k] < we[i*K+lo]: lo = k
		# put the jaw into the smallest slot, then renormalise
		var rest_w := 0.0
		for k in K:
			if k != lo: rest_w += we[i*K+k]
		bo[i*K+lo] = bind_i
		we[i*K+lo] = w
		var tot := rest_w + w
		for k in K: we[i*K+k] /= tot
	arr[Mesh.ARRAY_BONES] = bo
	arr[Mesh.ARRAY_WEIGHTS] = we
	var nm := ArrayMesh.new()
	nm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr, [], {}, Mesh.ARRAY_FLAG_USE_8_BONE_WEIGHTS if K == 8 else 0)
	if mat is StandardMaterial3D:
		mat = mat.duplicate()
		mat.metallic = 0.0; mat.metallic_texture = null; mat.roughness = 0.85; mat.roughness_texture = null
	nm.surface_set_material(0, mat)
	mi.mesh = nm
	print("jaw verts ", n)

# rotation per bone that turns the target's rest direction (bone -> child) into the source's
func make_corr(src: Node, dst: Node) -> Dictionary:
	var ss: Skeleton3D = src.find_children("*", "Skeleton3D", true, false)[0]
	var ds: Skeleton3D = dst.find_children("*", "Skeleton3D", true, false)[0]
	var out := {}
	var order := []
	var q := []
	for b in ds.get_bone_count():
		if ds.get_bone_parent(b) < 0: q.append(b)
	while q.size() > 0:
		var b: int = q.pop_front(); order.append(b)
		for c in ds.get_bone_children(b): q.append(c)
	for b in order:
		var n := ds.get_bone_name(b)
		var r := Quaternion.IDENTITY
		var par := ds.get_bone_parent(b)
		if par >= 0: r = out[ds.get_bone_name(par)]
		var sb := ss.find_bone(n)
		var limb := n.contains("Shoulder") or n.contains("Arm") or n.contains("Hand") or n.contains("Leg") or n.contains("Foot")
		if sb >= 0 and limb:
			for c in ds.get_bone_children(b):
				var cn := ds.get_bone_name(c)
				var sc := ss.find_bone(cn)
				if sc < 0 or cn == "JawX": continue
				var dd := (ds.get_bone_global_rest(c).origin - ds.get_bone_global_rest(b).origin).normalized()
				var sd := (ss.get_bone_global_rest(sc).origin - ss.get_bone_global_rest(sb).origin).normalized()
				if dd.length() > 0.5 and sd.length() > 0.5:
					r = Quaternion(dd, sd)
				break
		out[n] = r
	return out

func _own(n: Node, owner: Node) -> void:
	for c in n.get_children():
		c.owner = owner
		_own(c, owner)

func _init():
	var rt = RT.new()
	var root: Node3D = load(OS.get_environment("LIMO_SRC") if OUTFIT else "res://models/limo_src.glb").instantiate()
	add_jaw(root)
	var panda: Node = load("res://models/panda.glb").instantiate()
	var pap: AnimationPlayer = panda.find_children("*", "AnimationPlayer", true, false)[0]
	rt.corr = make_corr(panda, root)
	var ap := AnimationPlayer.new(); ap.name = "AnimationPlayer"
	root.add_child(ap)
	var lib := AnimationLibrary.new()
	for nm in pap.get_animation_list():
		if nm == "RESET": continue
		var r: Animation = rt.retarget(panda, pap.get_animation(nm), root)
		r.compress()
		lib.add_animation(nm, r)
	ap.add_animation_library("", lib)
	_own(root, root)
	var ps := PackedScene.new(); ps.pack(root)
	print("save scn ", ResourceSaver.save(ps, ("res://models/outfits/%s.scn" % OS.get_environment("LIMO_NAME")) if OUTFIT else "res://models/limo.scn"), " base clips ", lib.get_animation_list().size())
	for i in range(1, 11):
		var src := "res://anims/b%d/panda.res" % i
		if not ResourceLoader.exists(src): continue
		var sl: AnimationLibrary = load(src)
		var ol := AnimationLibrary.new()
		for nm in sl.get_animation_list():
			var r: Animation = rt.retarget(panda, sl.get_animation(nm), root)
			r.compress()
			ol.add_animation(nm, r)
		print("b", i, " ", ResourceSaver.save(ol, "res://anims/b%d/%s.res" % [i, OS.get_environment("LIMO_NAME") if OUTFIT else "limo"]), " ", ol.get_animation_list().size())
	quit()
