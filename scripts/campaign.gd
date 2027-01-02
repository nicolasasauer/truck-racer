class_name Campaign
extends RefCounted
## Kampagne: 5 kurze Kapitel mit je 3 Etappen, manche mit einer Zusatzetappe. Jede Etappe hat ein anderes Ziel,
## damit sich Strecken nicht abnutzen. Texte bleiben kurz und sind freiwillig.
## goal: zeit | ladung | leer (möglichst viel verlieren) | drift | duell | selbst (gegen die eigene beste Fahrt aus REKORD).  t = [3 Sterne, 2 Sterne]; Ankommen gibt immer 1.
## limit = Zeitlimit für Ladungsetappen, sonst könnte man einfach schleichen.
## Nummern: Kapitel * 3 + Etappe, ab 15 die Zusatzetappen. Daran hängen gespeicherte Sterne,
## Aufnahmen und das Spiel zu zweit, also nie umsortieren, Neues nur hinten anhängen.

const EXTRA: Array[int] = [3, 4, 4]   # Kapitel der Zusatzetappen 15, 16 …
const FINALE := 14
const REKORD := 16
const SELBST := 17   # dieselbe Strecke noch einmal
const AHEAD := 3.0   # s Vorsprung auf sich selbst für 3 Sterne
const NEED := 4   # Sterne im Kapitel, um das nächste zu öffnen

const CHAPTERS: Array[Dictionary] = [
	{year = "1978", title = "Der erste Stamm", text = "Oma Hilde kauft einen gebrauchten Holzlaster und gründet eine Spedition. Alle lachen. Noch.", stages = [
		{title = "Probefahrt", text = "„Kupplung kommt spät, Bremse kommt gar nicht. Fahr einfach.“ (Hilde)", map = 0, rev = false, sky = "klar", truck = 0, goal = "zeit"},
		{title = "Heile Fracht", text = "Das Sägewerk zahlt pro Stamm. Jeder, der im Graben liegt, geht vom Lohn ab.", map = 0, rev = true, sky = "klar", truck = 0, goal = "ladung"},
		{title = "Suppe am Morgen", text = "Dichter Nebel, und der Kunde wartet. Hilde sagt, sie kenne den Weg auswendig. Du nicht.", map = 0, rev = false, sky = "nebel", truck = 0, goal = "zeit"}]},
	{year = "1986", title = "Milch für die Wüste", text = "Ein Auftrag im Ausland: Milch quer durch den Canyon. Dort wartet Falk Brenner, dem bisher jede Straße gehörte.", stages = [
		{title = "Lange Geraden", text = "Die Langnase will laufen. Lass sie, aber denk früh genug ans Bremsen.", map = 1, rev = false, sky = "klar", truck = 1, goal = "zeit"},
		{title = "Nicht verschütten", text = "Vierzig Grad und zehntausend Liter Milch. Sanfte Hände, zügiger Fuß.", map = 1, rev = true, sky = "klar", truck = 1, goal = "ladung"},
		{title = "Brenner", text = "„Hübscher Laster, Hilde. Wer verliert, zahlt das Abendessen.“ (Falk Brenner)", map = 1, rev = false, sky = "abend", truck = 1, goal = "duell"}]},
	{year = "1994", title = "Steinreich", text = "Der Steinbruch sucht Fahrer mit Nerven. Mechaniker Tarek hat den Kipper gebaut und eine Schwäche für Querfahren.", stages = [
		{title = "Quer zum Steinbruch", text = "„Wenn der Hänger nicht überholt, bist du zu langsam.“ (Tarek)", map = 1, rev = false, sky = "klar", truck = 2, goal = "drift"},
		{title = "Landregen", text = "Seit drei Tagen Regen. Die Straße ist jetzt eher eine Empfehlung.", map = 0, rev = true, sky = "regen", truck = 2, goal = "zeit"},
		{title = "Revanche bei Nacht", text = "Brenner hat das Abendessen nie bezahlt. Er schlägt vor: doppelt oder nichts, ohne Straßenlaternen.", map = 0, rev = false, sky = "nacht", truck = 2, goal = "duell"}]},
	{year = "2005", title = "Kalter Fisch", text = "Hilde übergibt das Steuer an ihre Tochter. Erster Auftrag: frischer Fisch über den Winterpass.", stages = [
		{title = "Über den Pass", text = "Der Fisch ist fangfrisch. Er soll es bis ins Tal bleiben, und zwar im Laster.", map = 2, rev = false, sky = "klar", truck = 3, goal = "ladung"},
		{title = "Schneewalzer", text = "Die Straße ist gesperrt. Tarek sagt, dann stört ja niemand.", map = 2, rev = true, sky = "abend", truck = 3, goal = "drift"},
		{title = "Nachtschicht", text = "Drei Uhr früh, minus vierzehn Grad, Markt öffnet um fünf.", map = 2, rev = false, sky = "nacht", truck = 3, goal = "zeit"},
		{title = "Fisch von vorgestern", text = "Der Markt hatte zu, und der Fisch riecht. Hilde will davon nichts auf dem Hof sehen. Was unterwegs verschwindet, hat niemand gesehen.", map = 0, rev = true, sky = "abend", truck = 3, goal = "leer"}]},
	{year = "2026", title = "Familiensache", text = "Jetzt bist du dran. In der Halle steht noch immer der alte Holzlaster, und auf dem Hof parkt jemand namens Brenner junior.", stages = [
		{title = "Hildes Linie", text = "Hilde sitzt mit Stoppuhr und Kaffee am Rand. Die Uhr hat sie vergessen, sie will Drifts sehen.", map = 0, rev = false, sky = "abend", truck = 0, goal = "drift"},
		{title = "Mondmilch", text = "Dieselbe Milch wie 1986, derselbe Canyon. Nur diesmal bei Nacht.", map = 1, rev = true, sky = "nacht", truck = 1, goal = "ladung"},
		{title = "Doppelt oder nichts", text = "„Mein Vater schuldet deiner Oma zwei Abendessen. Fahren wir es aus?“ (Brenner junior)", map = 2, rev = true, sky = "regen", truck = 3, goal = "duell"},
		{title = "Alter Rekord", text = "„Mit dem alten Holzlaster durch den Canyon. Fahr eine Zeit, auf die du stolz bist. Du wirst ihr noch begegnen.“ (Hilde)", map = 1, rev = true, sky = "abend", truck = 0, goal = "zeit"},
		{title = "Du gegen dich", text = "Brenner hat bezahlt, die Straße ist frei. Nur einer ist noch vor dir: du selbst.", map = 1, rev = true, sky = "abend", truck = 0, goal = "selbst"}]},
]

## Aus Testfahrten des Autopiloten (tests/aufnahme.gd): je Etappe [3 Sterne, 2 Sterne, Zeitlimit]
static var targets: Dictionary = {}
static var record := 0.0   # eigene Bestzeit in REKORD, 0 = noch keine

## Wer die erste Etappe absichtlich verbummelt, hätte es in der zweiten leicht: Nötig sind dort 2 Sterne.
static func record_ok() -> bool:
	return record > 0.0 and record <= _t(REKORD)[1]

## Zeit, die es in SELBST zu schlagen gilt. Ohne eigene Fahrt (Gast zu zweit) die 2-Sterne-Zeit.
static func own() -> float:
	return record if record_ok() else float(_t(REKORD)[1])

static func load_targets() -> void:
	var f := FileAccess.open("res://ghosts/ziele.json", FileAccess.READ)
	if f:
		targets = JSON.parse_string(f.get_as_text())

static func count() -> int:
	return CHAPTERS.size() * 3 + EXTRA.size()

## Nummern aller Etappen eines Kapitels
static func of(c: int) -> Array[int]:
	var r: Array[int] = [c * 3, c * 3 + 1, c * 3 + 2]
	for k in EXTRA.size():
		if EXTRA[k] == c:
			r.append(CHAPTERS.size() * 3 + k)
	return r

static func stage(i: int) -> Dictionary:
	var n := CHAPTERS.size() * 3
	if i < n:
		return CHAPTERS[i / 3].stages[i % 3]
	var c := EXTRA[i - n]
	return CHAPTERS[c].stages[of(c).find(i)]

static func _t(i: int) -> Array:
	return targets.get(str(i), [150.0, 170.0, 200.0])

## late = so viel später kommt Brenner an, weil er angerempelt oder aufgehalten wurde
static func stars(i: int, time: float, cargo: float, drift: float, late := 0.0) -> int:
	var t := _t(i)
	match stage(i).goal:
		"zeit", "duell":
			return 3 if time <= t[0] else (2 if time <= t[1] + late else 1)
		"selbst":
			return 3 if time <= own() - AHEAD else (2 if time < own() else 1)
		"ladung":
			if time > t[2]:
				return 1
			return 3 if cargo >= t[0] else (2 if cargo >= t[1] else 1)
		"leer":
			if time > t[2]:
				return 1
			return 3 if cargo <= t[0] else (2 if cargo <= t[1] else 1)
	return 3 if drift >= t[0] else (2 if drift >= t[1] else 1)

static func goal_text(i: int) -> String:
	var t := _t(i)
	match stage(i).goal:
		"zeit":
			return "Zeit fahren\n3 Sterne: %s\n2 Sterne: %s" % [Hud.fmt(t[0]), Hud.fmt(t[1])]
		"duell":
			return "Duell gegen Brenner\n3 Sterne: %s\n2 Sterne: vor Brenner (%s)" % [Hud.fmt(t[0]), Hud.fmt(t[1])]
		"selbst":
			return "%s\n3 Sterne: %s\n2 Sterne: schneller als %s" % ["Gegen deine beste Fahrt aus „Alter Rekord“" if record_ok() else "Noch keine eigene Fahrt, es gilt die Zeit für 2 Sterne aus „Alter Rekord“", Hud.fmt(own() - AHEAD), Hud.fmt(own())]
		"ladung":
			return "Heil ankommen: Ladung geht nur bei Unfällen verloren, Limit %s\n3 Sterne: %d %%\n2 Sterne: %d %%" % [Hud.fmt(t[2]), t[0], t[1]]
		"leer":
			return "Ladung loswerden: Je härter der Aufprall, desto mehr fliegt raus, Limit %s\n3 Sterne: höchstens %d %%\n2 Sterne: höchstens %d %%" % [Hud.fmt(t[2]), t[0], t[1]]
	return "Driften\n3 Sterne: %d Punkte\n2 Sterne: %d Punkte" % [t[0], t[1]]

static func goal_name(i: int) -> String:
	return {"zeit": "Zeit", "duell": "Duell", "ladung": "Ladung", "leer": "Loswerden", "drift": "Drift", "selbst": "Eigene Zeit"}[stage(i).goal]
