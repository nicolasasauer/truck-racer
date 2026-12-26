extends SceneTree
## Testbilder aller LKWs und Strecken: -s tests/bilder.gd -- ordner
func shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + "/" + n + ".png")
	RenderingServer.render_loop_enabled = false
func _initialize() -> void:
	var g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred(g)
func run(g) -> void:
	RenderingServer.render_loop_enabled = false
	g._args["--bot"] = ""
	for i in 4:
		g.truck_i = i; g.paint_i = [0, 1, 2, 3][i]; g.map_i = [0, 1, 2, 0][i]
		g._load_map(g.map_i); g._show_choice(); g._line_up(0.0, -22.0)
		g.orbit = g.me.sim.a1 + 0.75
		await shot("menu%d" % i)
	g.hud.show_panel("duo"); await shot("menu_duo")
	for m in 3:
		g.map_i = m; g.truck_i = [3, 1, 2][m]; g._load_map(m); g._show_choice(); g._begin()
		for t in [14, 22, 30]:
			while g.t_race < t: await physics_frame
			await shot("map%d_%d" % [m, t])
	quit()
