extends SceneTree
## Renders a gallery of the 3D models to a PNG (look-dev aid).
## xvfb-run godot --path . -s tools/world_preview.gd -- --out=<file.png>

func _init() -> void:
	await process_frame
	var out := "user://world_preview.png"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="):
			out = a.substr(6)
	var vp := SubViewport.new()
	vp.size = Vector2i(1440, 1080)
	vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(vp)
	var w := Node3D.new()
	vp.add_child(w)
	var env := WorldEnvironment.new()
	var e := Environment.new()
	e.background_mode = Environment.BG_COLOR
	e.background_color = Toon.SKY
	e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	e.ambient_light_color = Color("#B8D4FF")
	e.ambient_light_energy = float(OS.get_environment("AMB") if OS.get_environment("AMB") != "" else "0.5")
	env.environment = e
	w.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-55, -30, 0)
	sun.light_energy = float(OS.get_environment("SUN") if OS.get_environment("SUN") != "" else "0.8")
	sun.light_color = Color("#FFF4E0")
	sun.shadow_enabled = true
	sun.shadow_opacity = 0.55
	sun.directional_shadow_max_distance = 120
	w.add_child(sun)
	Kit.ground(w, Vector2(80, 60), Toon.GRASS, Vector3.ZERO)
	Kit.ground(w, Vector2(80, 6), Toon.ROAD, Vector3(0, 0.02, 8), 0.1)
	for i in 10:
		Kit.ground(w, Vector2(1.6, 0.25), Toon.ROAD_LINE, Vector3(-36 + i * 8, 0.04, 8), 0.1)
	var items := [
		[Kit.garage_building(), Vector3(-14, 0, -2)],
		[Kit.gas_station(3), Vector3(-1, 0, -3)],
		[Kit.pumpjack(), Vector3(12, 0, -4)],
		[Kit.refinery(), Vector3(28, 0, -6)],
		[Kit.storage_tank(), Vector3(-9, 0, 3)],
		[Kit.car(Toon.CAR[0], 1), Vector3(-6, 0, 7)],
		[Kit.car(Toon.CAR[1], 2), Vector3(-2, 0, 9)],
		[Kit.car(Toon.CAR[2], 3), Vector3(2, 0, 7)],
		[Kit.tanker(), Vector3(9, 0, 8.5)],
		[Kit.person(1), Vector3(-6, 0, 3)],
		[Kit.person(2, Toon.BRAND, Toon.BRAND), Vector3(-5, 0, 3.6)],
		[Kit.dog(1), Vector3(-4, 0, 4)],
		[Kit.cow(1), Vector3(14, 0, 3)],
		[Kit.sheep(1), Vector3(17, 0, 3.5)],
		[Kit.chicken(1), Vector3(12, 0, 4.5)],
		[Kit.tree(1), Vector3(-18, 0, 4)],
		[Kit.tree(2), Vector3(-20, 0, 1)],
		[Kit.pine(3), Vector3(20, 0, 1)],
		[Kit.bush(4), Vector3(-12, 0, 4.5)],
		[Kit.flowers(5), Vector3(-11, 0, 5)],
		[Kit.rock(6), Vector3(19, 0, 4)],
		[Kit.house(1), Vector3(-24, 0, -4)],
		[Kit.lamp(), Vector3(4, 0, 5)],
		[Kit.cloud(1), Vector3(0, 14, -2)],
		[Kit.bird(1), Vector3(-2, 7, 2)],
		[Kit.depot(), Vector3(40, 0, -4)],
	]
	for it in items:
		it[0].position = it[1]
		w.add_child(it[0])
	var cam := Camera3D.new()
	cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = float(OS.get_environment("CSIZE") if OS.get_environment("CSIZE") != "" else "44")
	vp.add_child(cam)
	var focus := Vector3(float(OS.get_environment("FX") if OS.get_environment("FX") != "" else "8"), 0, float(OS.get_environment("FZ") if OS.get_environment("FZ") != "" else "0"))
	cam.position = focus + Vector3(40, 40, 40)
	cam.look_at(focus, Vector3.UP)
	cam.current = true
	print("cam ", cam.global_transform.origin, " cur=", cam.current, " vpcam=", vp.get_camera_3d())
	for i in 4:
		await process_frame
	await RenderingServer.frame_post_draw
	vp.get_texture().get_image().save_png(out)
	print("saved ", out)
	quit()
