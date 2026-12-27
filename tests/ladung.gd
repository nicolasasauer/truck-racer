extends SceneTree
## Vergleicht jeden LKW voll, halb voll und leer: Antritt, Bremsweg, Ausschlag des Anhängers.
## godot --headless -s tests/ladung.gd      (Exitcode = Zahl der Fehler)
class Flat extends Track:
	func locate(_p): return Vector2(0, 0)
	func height(_p): return 0.0
var fl := Flat.new()
var bad := 0
func sim(t: Dictionary, k: float, v := 0.0) -> TruckSim:
	var s := TruckSim.new(); s.track = fl; s.configure(t); s.set_cargo(k); s.place(Vector2.ZERO, 0)
	s.v1 = Vector2(v, 0); s.v2 = s.v1; s.speed = v
	return s
func check(name: String, good: bool) -> void:
	if not good: bad += 1; print("FEHLER ", name)
func measure(t: Dictionary, k: float) -> Array:
	var a := sim(t, k); var n := 0
	while a.speed < 70 / 3.6 and n < 3000: a.step(1 / 60.0, 1, 0, 0); n += 1
	var b := sim(t, k, 22.0)
	while b.speed > 0.5: b.step(1 / 60.0, 0, 1, 0)
	var c := sim(t, k)
	for i in 5400: c.step(1 / 60.0, 1, 0, 0)
	# Schneller Spurwechsel ohne Drift: Schwingt sich der Anhänger wieder ein?
	var d := sim(t, k, 20.0); var wag := 0.0; var rest := 0.0
	for i in 300:
		d.step(1 / 60.0, clampf(20.5 - d.speed, 0, 1), 0, 0.7 if i < 30 else (-0.7 if i < 60 else 0.0))
		wag = maxf(wag, absf(d.swing))
		if i > 240: rest = maxf(rest, absf(d.fold()))
	# Drift: lang gehalten, dann losgelassen
	var e := sim(t, k, 20.0); var out := 0.0; var fold := 0.0; var after := 0.0
	for i in 360:
		e.drift = i < 110
		e.step(1 / 60.0, 1.0 if i < 110 else 0.3, 0, 0.9 if i < 110 else 0.0)
		out = maxf(out, absf(e.swing)); fold = maxf(fold, absf(e.fold()))
		if i > 300: after = maxf(after, absf(e.fold()))
	return [n / 60.0, b.p1.x, c.speed * 3.6, wag, rad_to_deg(rest), out, rad_to_deg(fold), rad_to_deg(after)]
func _initialize() -> void:
	fl.grip = 0.95
	for t in Catalog.TRUCKS:
		var r := []
		for k: float in [1.0, 0.5, 0.0]:
			var m := measure(t, k); r.append(m)
			print("%-10s %3d %%  0-70 %4.1f s  Bremsweg %4.1f m  Spitze %3.0f km/h  Spurwechsel quer %.2f m/s (Rest %.1f°)  Drift quer %4.1f m/s, Knick %2.0f° (danach %.1f°)" % ([t.name, roundi(k * 100)] + m))
		for i in 2:
			check(t.name + " leichter beschleunigt besser", r[i + 1][0] < r[i][0])
			check(t.name + " leichter bremst kürzer", r[i + 1][1] < r[i][1])
			check(t.name + " leichter ist schneller", r[i + 1][2] > r[i][2])
			check(t.name + " leichter schlägt mehr aus", r[i + 1][3] > r[i][3] and r[i + 1][5] > r[i][5])
		for m in r:
			check(t.name + " Anhänger fängt sich wieder", m[4] < 4.0 and m[7] < 6.0)
	print("Alles in Ordnung" if bad == 0 else "%d Fehler" % bad)
	quit(bad)
