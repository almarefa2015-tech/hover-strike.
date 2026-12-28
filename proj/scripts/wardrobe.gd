extends RefCounted
## Dresses a rigged pet: painted-on shirts (shader) and hats / glasses (attached to the head bone).

const TORSO := ["Spine", "Spine1", "Spine2", "LeftShoulder", "RightShoulder", "LeftArm", "RightArm"]
const HEAD := ["Head", "Jaw", "HeadTop_End"]

const SHADER := """
shader_type spatial;
uniform sampler2D base_tex : source_color, filter_linear_mipmap;
uniform sampler2D shirt_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform vec4 shirt_color : source_color = vec4(1.0);
uniform float shirt_on = 0.0;
uniform float pattern_on = 0.0;
uniform float tiles = 2.5;
void fragment() {
	vec3 b = texture(base_tex, UV).rgb;
	float m = smoothstep(0.45, 0.7, COLOR.r) * shirt_on;
	vec3 s = shirt_color.rgb;
	if (pattern_on > 0.5) {
		s = texture(shirt_tex, UV2 * tiles).rgb;
	}
	float lum = dot(b, vec3(0.3, 0.59, 0.11));
	vec3 cloth = s * (0.6 + 0.6 * lum);
	ALBEDO = mix(b, cloth, m);
	ROUGHNESS = mix(0.85, 0.7, m);
}
"""

var skel: Skeleton3D
var mats: Array = []
var head_bone := -1
var hat_zf := 0.3
var hat_mul := 1.0
var hat_yf := 0.0
var glasses_mul := 1.0
var eye_f := 0.40
var head_box := AABB()     # head size in model rest space
var acc_node: Node3D


func setup(pet_root: Node3D, skeleton: Skeleton3D) -> void:
	skel = skeleton
	head_bone = skel.find_bone("Head")
	var sh := Shader.new()
	sh.code = SHADER
	var first_head := true
	for mi: MeshInstance3D in pet_root.find_children("*", "MeshInstance3D", true, false):
		var mesh := mi.mesh as ArrayMesh
		if mesh == null or mi.skin == null:
			continue
		var bind_bone := []
		for b in mi.skin.get_bind_count():
			var bb := mi.skin.get_bind_bone(b)
			if bb < 0:
				bb = skel.find_bone(mi.skin.get_bind_name(b))
			bind_bone.append(bb)
		var torso_ids := {}
		var head_ids := {}
		var hips_ids := {}
		var leg_b := skel.find_bone("LeftUpLeg")
		var hips_b := skel.find_bone("Hips")
		var leg_y := skel.get_bone_global_rest(leg_b).origin.y if leg_b >= 0 else -1e9
		var hip_y := skel.get_bone_global_rest(hips_b).origin.y if hips_b >= 0 else leg_y
		for i in bind_bone.size():
			var nm := skel.get_bone_name(bind_bone[i]) if bind_bone[i] >= 0 else ""
			if nm in TORSO:
				torso_ids[i] = 1.0 if not nm.ends_with("Arm") else 0.8
			if nm in HEAD or _under_head(bind_bone[i]):
				head_ids[i] = true
			if nm == "Hips":
				hips_ids[i] = true
		var new_mesh := ArrayMesh.new()
		var aabb := mesh.get_aabb()
		var height := maxf(0.01, aabb.size.y)
		for s in mesh.get_surface_count():
			var arr := mesh.surface_get_arrays(s)
			var verts: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
			var bones: PackedInt32Array = arr[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arr[Mesh.ARRAY_WEIGHTS]
			var per: int = bones.size() / maxi(1, verts.size())
			var cols := PackedColorArray(); cols.resize(verts.size())
			var uv2 := PackedVector2Array(); uv2.resize(verts.size())
			for v in verts.size():
				var t := 0.0
				var h := 0.0
				for k in per:
					var bi: int = bones[v * per + k]
					var w: float = weights[v * per + k]
					t += w * float(torso_ids.get(bi, 0.0))
					if hips_ids.has(bi):
						# belly part of the hips (above the legs) is covered too
						var f := clampf((verts[v].y - leg_y) / maxf(0.001, (hip_y - leg_y) * 1.2), 0.0, 1.0)
						t += w * f
					if head_ids.has(bi):
						h += w
				cols[v] = Color(clampf(t, 0.0, 1.0), 0, 0, 1)
				var p := verts[v]
				uv2[v] = Vector2((p.x - aabb.position.x) / height, 1.0 - (p.y - aabb.position.y) / height)
				if h > 0.6:
					if first_head:
						head_box = AABB(p, Vector3.ZERO); first_head = false
					else:
						head_box = head_box.expand(p)
			arr[Mesh.ARRAY_COLOR] = cols
			arr[Mesh.ARRAY_TEX_UV2] = uv2
			var fmt := mesh.surface_get_format(s) | Mesh.ARRAY_FORMAT_COLOR | Mesh.ARRAY_FORMAT_TEX_UV2
			new_mesh.add_surface_from_arrays(mesh.surface_get_primitive_type(s), arr, [], {}, fmt)
			var old := mesh.surface_get_material(s)
			if old == null:
				old = mi.get_active_material(s)
			var sm := ShaderMaterial.new()
			sm.shader = sh
			if old is BaseMaterial3D and old.albedo_texture:
				sm.set_shader_parameter("base_tex", old.albedo_texture)
			new_mesh.surface_set_material(s, sm)
			mats.append(sm)
		mi.mesh = new_mesh
		mi.material_override = null
	# convert the head box from mesh space into skeleton (model) space
	var mi0: MeshInstance3D = pet_root.find_children("*", "MeshInstance3D", true, false)[0]
	var to_skel := skel.global_transform.affine_inverse() * mi0.global_transform
	head_box = to_skel * head_box


func _under_head(b: int) -> bool:
	# true for the head bone and every bone below it (ears, eyes, jaw...)
	var guard := 0
	while b >= 0 and guard < 64:
		if skel.get_bone_name(b) == "Head":
			return true
		b = skel.get_bone_parent(b)
		guard += 1
	return false


func set_shirt(kind: String, value) -> void:
	for m: ShaderMaterial in mats:
		m.set_shader_parameter("shirt_on", 0.0 if kind == "" else 1.0)
		if kind == "color":
			m.set_shader_parameter("pattern_on", 0.0)
			m.set_shader_parameter("shirt_color", value)
		elif kind == "pattern":
			m.set_shader_parameter("pattern_on", 1.0)
			m.set_shader_parameter("shirt_tex", value)


## kind: "hat" or "glasses"; scene: PackedScene of the accessory (or null to remove)
var attached := {}
func set_accessory(kind: String, scene: PackedScene, id: String = "") -> void:
	if attached.has(kind) and is_instance_valid(attached[kind]):
		attached[kind].queue_free()
	attached.erase(kind)
	if scene == null or head_bone < 0:
		return
	var holder := BoneAttachment3D.new()
	holder.bone_name = "Head"
	skel.add_child(holder)
	var model: Node3D = scene.instantiate()
	var inner := Node3D.new()
	inner.add_child(model)
	holder.add_child(inner)
	# measure the accessory
	var ab := AABB()
	var first := true
	for mi: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var b: AABB = mi.transform * mi.mesh.get_aabb()
		ab = b if first else ab.merge(b)
		first = false
	var hw := maxf(0.01, head_box.size.x)
	var target := Transform3D.IDENTITY
	if kind == "hat":
		var is_cap := id == "cap"
		# a cap's brim sticks out in front: size and centre it on the dome
		var s := hat_mul * hw * (0.78 if is_cap else 1.12) / maxf(0.01, ab.size.x if is_cap else maxf(ab.size.x, ab.size.z))
		var cz := ab.get_center().z - (ab.size.z * 0.13 if is_cap else 0.0)
		# the weighted head box can lean to the face; keep hats centred over the skull (head bone)
		var hz := lerpf(skel.get_bone_global_rest(head_bone).origin.z, head_box.get_center().z, hat_zf)
		var top := Vector3(head_box.get_center().x, head_box.end.y - head_box.size.y * ((0.1 if is_cap else 0.12) - hat_yf), hz)
		target = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), top - Vector3(ab.get_center().x, ab.position.y, cz) * s)
	else:
		var s := glasses_mul * hw * 0.92 / maxf(0.01, ab.size.x)
		var eyes := Vector3(head_box.get_center().x, head_box.end.y - head_box.size.y * eye_f, head_box.end.z - head_box.size.z * 0.08)
		target = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * s), eyes - Vector3(ab.get_center().x, ab.get_center().y, ab.end.z) * s)
	# holder sits on the head bone (rest pose); express target in that bone's space
	var bone_rest := skel.get_bone_global_rest(head_bone)
	inner.transform = bone_rest.affine_inverse() * target
	attached[kind] = holder
