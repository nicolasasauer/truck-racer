extends SceneTree
## ... -s tests/qr.gd -- schreiben ordner | lesen ordner
func _initialize() -> void:
	var a := OS.get_cmdline_user_args()
	if a[0] == "schreiben":
		for t: Array in [["10.123.45.6"], ["192.168.43.1", "10.0.0.17"], ["192.168.178.254"]]:
			var s := QR.pack(0xA7, PackedStringArray(t))
			var m := QR.encode(s)
			var im := Image.create(29, 29, false, Image.FORMAT_L8); im.fill(Color.WHITE)
			for y in 21: for x in 21: if m[y * 21 + x]: im.set_pixel(x + 4, y + 4, Color.BLACK)
			im.save_png(a[1] + "/" + s + ".png")
	else:
		var ok := {}; var n := {}; var us := 0
		for f in DirAccess.get_files_at(a[1]):
			var im := Image.load_from_file(a[1] + "/" + f); im.convert(Image.FORMAT_L8)
			var t := Time.get_ticks_usec()
			var s := QR.decode(im.get_data(), im.get_width(), im.get_height()); us += Time.get_ticks_usec() - t
			var g := f.get_slice("_", 0)
			n[g] = n.get(g, 0) + 1
			if s == f.get_slice("_", 1): ok[g] = ok.get(g, 0) + 1
			elif s != "": print("FALSCH GELESEN ", f, " ", s)
		for g in n: print("%s: %d von %d gelesen" % [g, ok.get(g, 0), n[g]])
		print("Mittel %d ms je Bild" % (us / 1000 / DirAccess.get_files_at(a[1]).size()))
		print(QR.unpack("B0A7C0A82B010A000011"))
	quit()
