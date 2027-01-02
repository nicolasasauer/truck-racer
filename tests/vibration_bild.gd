extends SceneTree
## Bilder von Lenkregler und Menü: -s tests/vibration_bild.gd -- praefix
func shot(n: String) -> void:
	RenderingServer.render_loop_enabled = true
	for i in 3: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + n + ".png")
	RenderingServer.render_loop_enabled = false
func _initialize() -> void:
	var g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred(g)
func run(g) -> void:
	RenderingServer.render_loop_enabled = false
	await process_frame
	g.hud.keys = false; g.truck_i = 0; g.map_i = 0; g._load_map(0); g._show_choice()
	if "vib_b" in g.hud: g.hud.vib_b.show()
	for i in 20: await physics_frame
	await shot("_menue")
	g._begin(); g.state = 3; g.hud.big_l.text = ""
	g.hud.gas = true; g.hud._steering = true; g.hud.steer = 0.6
	await shot("_lenken"); quit()
