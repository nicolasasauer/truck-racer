extends SceneTree
## Bilder ohne Anzeige für die Webseite: -s tests/web_bild.gd -- praefix
func _initialize() -> void:
	var g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred(g)
func run(g) -> void:
	RenderingServer.render_loop_enabled = false
	await process_frame
	g.hud.keys = false
	var i := 0
	for e in [[0, 0, 350.0], [1, 1, 420.0], [2, 3, 380.0], [0, 2, 700.0]]:
		g.map_i = e[0]; g._load_map(e[0]); g.truck_i = e[1]; g.paint_i = i; g._show_choice()
		g._begin(); g.state = 3; g.hud.big_l.text = ""
		var s = g.me.sim; var d: Vector2 = g.track.dir_at(e[2])
		s.place(g.track.point_at(e[2]), d.angle()); g.last_s = e[2]; g.progress = e[2]
		s.v1 = d * 19.0; s.v2 = s.v1; s.speed = 19.0; g._camera(1.0)
		g._args = {"--bot": "", "--grip": "7", "--drift": ""}
		var k := 0
		for n in 260:
			await physics_frame
			if absf(s.swing) > 6.0: k += 1
			if k == 34: break
		for c in g.hud.get_children(): if c is CanvasItem: c.hide()
		g.hud.visible = false
		RenderingServer.render_loop_enabled = true
		for n in 3: await process_frame
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("%s%d.png" % [OS.get_cmdline_user_args()[0], i])
		RenderingServer.render_loop_enabled = false
		g.hud.visible = true; g._args = {}; i += 1
	quit()
