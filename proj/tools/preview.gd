extends SceneTree
func _init():
	await process_frame
	var vp := SubViewport.new(); vp.size = Vector2i(200, 260); vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	vp.own_world_3d = true
	get_root().add_child(vp)
	var cam := Camera3D.new(); vp.add_child(cam)
	var l := DirectionalLight3D.new(); l.rotation_degrees = Vector3(-40, 30, 0); vp.add_child(l)
	var env := WorldEnvironment.new(); env.environment = Environment.new(); env.environment.background_mode = Environment.BG_COLOR; env.environment.background_color = Color(0.85,0.85,0.9); env.environment.ambient_light_color = Color.WHITE; env.environment.ambient_light_energy = 0.6; env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; vp.add_child(env)
	for b in ["b1","b2","b3"]:
		var m: Node3D = load("res://tools/src/%s.glb" % b).instantiate(); vp.add_child(m)
		var ap: AnimationPlayer = m.find_children("*","AnimationPlayer",true,false)[0]
		ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
		var aabb := AABB(); var first := true
		for mi in m.find_children("*","MeshInstance3D",true,false):
			aabb = mi.get_aabb() if first else aabb.merge(mi.get_aabb()); first = false
		m.scale = Vector3.ONE / aabb.size.y
		cam.position = Vector3(2.2, 0.6, 2.2); cam.look_at(Vector3(0, 0.45, 0))
		cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = 2.0
		for an in ap.get_animation_list():
			if an == "RESET": continue
			var len := ap.get_animation(an).length
			var imgs := []
			for k in 6:
				ap.play(an); ap.seek(len * (k + 0.5) / 6.0, true); ap.advance(0)
				await process_frame; await process_frame
				imgs.append(vp.get_texture().get_image())
			var out := Image.create(200 * 6, 260, false, imgs[0].get_format())
			for k in 6: out.blit_rect(imgs[k], Rect2i(0,0,200,260), Vector2i(200*k, 0))
			out.save_jpg("/tmp/anz/prev_%s_%s_%.1fs.jpg" % [b, an, len])
		m.queue_free()
	quit()
