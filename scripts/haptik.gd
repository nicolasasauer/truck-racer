class_name Haptik extends RefCounted
## Vibration des Handys. Eine neue Vibration ersetzt auf Android die laufende, deshalb
## gibt es eine Rangfolge: Schwächeres wartet nicht, es fällt neben Stärkerem einfach weg.
enum { BODEN, RASTE, HINWEIS, SCHLAG }
# Stärke 0..1 und Dauer in ms. Hier nachstellen, wenn sich etwas falsch anfühlt.
const RASTE_AUSSEN := [0.45, 0.3, 0.4, 0.5, 0.9]   # Mitte, 25 %, 50 %, 75 %, Anschlag
const RASTE_MS := [16, 11, 12, 13, 28]

var on := true
var log: Array = []        # die letzten Vibrationen [Rang, ms, Stärke], für Tests
var _t := 0.0
var _until := 0.0
var _rank := 0
var _queue: Array = []     # [Zeitpunkt, Rang, ms, Stärke]
var _hit_at := -9.0
var _hit := 0.0
var _ground := 0.0
var _swung := false

func play(rank: int, ms: int, power: float) -> void:
	if not on or (_t < _until and rank < _rank):
		return
	_rank = rank
	_until = _t + ms / 1000.0
	log.append([rank, ms, power])
	if log.size() > 60:
		log.pop_front()
	if OS.has_feature("mobile"):
		Input.vibrate_handheld(ms, clampf(power, 0.05, 1.0))

func later(delay: float, rank: int, ms: int, power: float) -> void:
	_queue.append([_t + delay, rank, ms, power])

func stop() -> void:
	_queue.clear()
	_until = 0.0

func step(dt: float) -> void:
	_t += dt
	for q: Array in _queue.duplicate():
		if _t >= q[0]:
			_queue.erase(q)
			play(q[1], q[2], q[3])

## Raste des Lenkreglers: k = -4..4, außen kräftiger, Mitte und Anschlag deutlich
func notch(k: int) -> void:
	play(RASTE, RASTE_MS[absi(k)], RASTE_AUSSEN[absi(k)])

func count(n: int) -> void:
	if n > 0: play(HINWEIS, 30, 0.5)
	else: play(HINWEIS, 130, 0.85)

## Aufprall mit v m/s. Beim Entlangschrammen höchstens vier Stöße pro Sekunde.
func impact(v: float) -> void:
	if v < 1.2 or (_t - _hit_at < 0.25 and v < _hit * 1.3 + 0.5):
		return
	_hit_at = _t
	_hit = v
	if v < 2.0:
		play(HINWEIS, 22, 0.4)   # Pfosten, sachtes Anstoßen
	else:
		var k := clampf((v - 2.0) / 12.0, 0.0, 1.0)
		play(SCHLAG, int(lerpf(50, 170, k)), lerpf(0.5, 1.0, k))

## Ladung verloren: Doppelrumpeln nach dem Aufprall, der Milchtank platzt mit einem Schlag
func cargo_lost(burst: bool) -> void:
	if burst:
		later(0.2, SCHLAG, 190, 1.0)
	else:
		later(0.2, SCHLAG, 55, 0.7)
		later(0.34, SCHLAG, 75, 0.8)

## Untergrund und Anhänger, einmal pro Physikschritt
func ride(sim: TruckSim, dt: float) -> void:
	var v := absf(sim.speed)
	if sim.offroad and v > 3.0:
		_ground -= dt
		if _ground <= 0.0:
			_ground = randf_range(0.09, 0.2)
			play(BODEN, 15, lerpf(0.12, 0.3, clampf(v / 20.0, 0.0, 1.0)))
	# Der Auflieger kommt weit herum, gleich steht er quer
	var fold := absf(sim.fold())
	if fold > 0.87 and v > 5.0 and not _swung:
		_swung = true
		play(HINWEIS, 45, 0.7)
	elif fold < 0.6:
		_swung = false
