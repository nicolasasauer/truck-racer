extends SceneTree
## Bilder der Menüs fürs Online-Fahren: -s tests/online_bild.gd -- praefix
func shot(n: String) -> void:
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0] + n + ".png")
func _initialize() -> void:
	var g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred(g)
func run(g) -> void:
	for i in 20: await process_frame
	g.hud.duo.emit(); await shot("_zuzweit")
	if g.hud.has_method("show_online"):
		g.hud.show_online("Eröffne einen Raum und schick den Code weiter. Oder gib den Code ein, den du bekommen hast."); await shot("_online")
		g.state = 1; g.net.online = true; g.net.code = "K7QFX"; g._wait_for_guest("Warte auf den zweiten Spieler …"); await shot("_raum")
	quit()
