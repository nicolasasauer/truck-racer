class_name Catalog
extends RefCounted
## Alle LKWs, Farben und Strecken. Neue Einträge erscheinen automatisch im Menü.

const PAINTS: Array[Color] = [Color("c0452c"), Color("2f78a0"), Color("e0a52c"), Color("3d8a5f"), Color("7a4f93"), Color("e9e4d8")]

## Maße in Metern: front/rear = Achsen ab Schwerpunkt, hitch = Kupplung,
## power = Leistung (Endtempo), pull = Zugkraft (Antritt), grip = Halt.
## Nach Änderungen tests/balance.gd laufen lassen: Kein LKW soll überall gewinnen.
## pin/axle = Königszapfen und Achsen des Aufliegers ab dessen Schwerpunkt.
## units/cargo/oops = Ladung: Anzahl Teile, Name, Spruch beim Verlieren.
## bars = Tempo, Antritt, Wendigkeit, Halt (0..1, aus Messfahrten).
const TRUCKS: Array[Dictionary] = [
	{name = "Tannenbär", text = "Holzlaster. Ausgewogen, verzeiht viel.", front = 1.5, rear = 2.3, hitch = 1.9, pin = 4.0, axle = 2.2,
		m2 = 11000.0, power = 600000.0, pull = 74000.0, drag = 8.0, steer = 1.0, grip = 1.0, units = 14, cargo = "Stämme", oops = "Baum fällt!", bars = [0.42, 0.55, 0.6, 0.4]},
	{name = "Langnase", text = "Tankzug mit Haube. Mit Abstand am schnellsten, auf Schnee zickig.", front = 2.3, rear = 2.4, hitch = 2.0, pin = 4.2, axle = 2.4,
		m2 = 11300.0, power = 1000000.0, pull = 98000.0, drag = 7.5, steer = 1.0, grip = 0.98, units = 10, cargo = "Milch", oops = "Tank geplatzt!", bars = [1.0, 1.0, 0.3, 0.3]},
	{name = "Kiesel", text = "Kurzer Kipper. Wendig und flott aus der Kurve, wenig Endtempo.", front = 1.4, rear = 2.0, hitch = 1.65, pin = 3.1, axle = 1.5,
		m2 = 8500.0, power = 580000.0, pull = 82000.0, drag = 11.0, steer = 1.08, grip = 0.97, units = 50, cargo = "Schotter", oops = "Steinschlag!", bars = [0.3, 0.7, 0.95, 0.8]},
	{name = "Polarfuchs", text = "Kühlzug. Klebt auf der Straße, kommt aber schwer in Fahrt.", front = 1.5, rear = 2.4, hitch = 2.0, pin = 4.3, axle = 2.4,
		m2 = 10800.0, power = 500000.0, pull = 60000.0, drag = 4.0, steer = 0.95, grip = 1.13, units = 40, cargo = "Fisch", oops = "Fliegende Fische!", bars = [0.4, 0.3, 0.47, 0.95]},
]

const MAPS: Array[Dictionary] = [
	{id = "strecke1", name = "Schwarzwald", text = "Schotter durch den Herbstwald", seed = 7, hills = 26.0, grip = 0.95, theme = "wald",
		road = "c4a887", rut = "9e8266", verge = "a8a66b", grass = "a3ab62", grass2 = "bdb56e", wood = "6f8557",
		sun = Vector3(-38, -52, 0), sun_col = "ffdfb0", sun_e = 1.0, amb = "9fb4c8", amb_e = 0.95, sky = "d8cfc4", dust = "cba77b",
		points = [Vector2(-100, 220), Vector2(60, 225), Vector2(200, 200), Vector2(290, 130), Vector2(250, 50),
			Vector2(150, 40), Vector2(110, -20), Vector2(170, -80), Vector2(280, -90), Vector2(330, -170),
			Vector2(250, -240), Vector2(120, -220), Vector2(40, -150), Vector2(-20, -60), Vector2(-100, -30),
			Vector2(-160, -90), Vector2(-130, -190), Vector2(-220, -250), Vector2(-320, -190), Vector2(-310, -80),
			Vector2(-230, 0), Vector2(-290, 90), Vector2(-320, 180), Vector2(-230, 235)]},
	{id = "canyon", name = "Roter Canyon", text = "Schnelle Bögen zwischen Tafelbergen", seed = 31, hills = 15.0, grip = 0.9, theme = "canyon",
		road = "cfb196", rut = "ab8a70", verge = "c49a7c", grass = "bf9074", grass2 = "cba385", wood = "ad7c64",
		sun = Vector3(-44, 38, 0), sun_col = "fff0d0", sun_e = 0.95, amb = "c3aeb4", amb_e = 0.85, sky = "f0d3b0", dust = "d59a6c",
		points = [Vector2(-150, 212), Vector2(20, 235), Vector2(190, 215), Vector2(310, 140), Vector2(315, 15),
			Vector2(220, -50), Vector2(120, -5), Vector2(35, 70), Vector2(-65, 50), Vector2(-75, -55), Vector2(30, -120),
			Vector2(170, -125), Vector2(300, -165), Vector2(270, -245), Vector2(140, -230), Vector2(0, -215), Vector2(-160, -240),
			Vector2(-300, -190), Vector2(-315, -60), Vector2(-215, 10), Vector2(-215, 95), Vector2(-305, 140), Vector2(-270, 215)]},
	{id = "winterpass", name = "Winterpass", text = "Serpentinen auf Schnee, wenig Halt", seed = 77, hills = 34.0, grip = 0.68, theme = "winter",
		road = "a9b8c6", rut = "8497aa", verge = "d3dee8", grass = "e4ebf1", grass2 = "d6e1ec", wood = "c3d2df",
		sun = Vector3(-27, -118, 0), sun_col = "ffc7a3", sun_e = 0.95, amb = "8ba6d2", amb_e = 0.95, sky = "b9c6dc", dust = "f3f7fb",
		points = [Vector2(-60, 232), Vector2(100, 232), Vector2(260, 232), Vector2(335, 180), Vector2(255, 125), Vector2(90, 130),
			Vector2(15, 70), Vector2(45, -20), Vector2(5, -105),
			Vector2(85, -165), Vector2(235, -145), Vector2(335, -192), Vector2(250, -262), Vector2(80, -245),
			Vector2(-120, -235), Vector2(-270, -250), Vector2(-335, -170), Vector2(-240, -110), Vector2(-120, -100),
			Vector2(-85, -25), Vector2(-175, 25), Vector2(-300, 15), Vector2(-335, 95), Vector2(-240, 125), Vector2(-150, 165)]},
]
