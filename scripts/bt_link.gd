class_name BtLink
extends RefCounted
## Zugang zur Java-Klasse android_bt/.../BtLink.java. Auf Geräten ohne
## Bluetooth-Unterstützung (PC, Android vor 12) meldet ready() einfach NO.
## Tests setzen Net.bt auf eine Nachbildung mit denselben Methoden (tests/funk.gd).

enum { OK, NO, PERMISSION, OFF }                      # ready()
enum { IDLE, WAITING, CONNECTING, CONNECTED, LOST }   # state()

var _java: Object

func _init() -> void:
	if not OS.has_feature("android") or not Engine.has_singleton("AndroidRuntime"):
		return
	var act: Object = Engine.get_singleton("AndroidRuntime").getActivity()
	if act == null:
		return
	_java = JavaClassWrapper.wrap("eu.nicolasiot.holzlaster.BtLink")
	if _java:
		_java.init(act)

func ready() -> int:
	return _java.ready() if _java else NO

func ask(what: int) -> void:
	if _java and what == PERMISSION:
		_java.askPermission()
	elif _java and what == OFF:
		_java.askEnable()

func host(id: int) -> void:
	if _java:
		_java.host(id, BuildInfo.NET)

func scan(id: int) -> void:
	if _java:
		_java.scan(id, BuildInfo.NET)

func stop() -> void:
	if _java:
		_java.stop()

func state() -> int:
	return _java.state() if _java else IDLE

func info() -> String:
	return str(_java.info()) if _java else ""

func send(data: PackedByteArray, droppable: bool) -> void:
	if _java:
		_java.send(data, droppable)

func take() -> PackedByteArray:
	return _java.take() if _java else PackedByteArray()
