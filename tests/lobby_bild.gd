extends SceneTree
## Bild der wartenden Lobby: -s tests/lobby_bild.gd -- ziel.png
func _initialize() -> void:
	var g = load("res://main.tscn").instantiate(); root.add_child(g); run.call_deferred(g)
func run(g) -> void:
	await process_frame
	g._host(); g.net.bt_id = 0xA7
	g.net.bt_note = "bereit"; g._wait_for_guest("Warte auf den zweiten Spieler …")
	for i in 5:
		await process_frame
		g.set_process(false)
		if g.hud.get("lobby_bt"): g.hud.lobby_bt.visible = true; g.hud.lobby_bt.text = "Bluetooth: bereit"
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(OS.get_cmdline_user_args()[0]); quit()
