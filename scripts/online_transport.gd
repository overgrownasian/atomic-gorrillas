extends RefCounted

signal connected(is_host: bool)
signal packet_received(packet: Dictionary)
signal disconnected(reason: String)

const MAX_PACKET_LENGTH := 64 * 1024

var available := false
var _transport: JavaScriptObject
var _lobby: JavaScriptObject
var _callback: JavaScriptObject

func attach() -> void:
	if not OS.has_feature("web"):
		return
	_transport = JavaScriptBridge.get_interface("AtomicGorillasRTC")
	_lobby = JavaScriptBridge.get_interface("AtomicGorillasOnline")
	if _transport == null or _lobby == null or not _transport.supported():
		return
	_callback = JavaScriptBridge.create_callback(_receive)
	_transport.attach(_callback)
	available = true

func open_lobby() -> void:
	if available:
		_lobby.open()

func send_packet(packet: Dictionary) -> bool:
	return available and _transport.send(JSON.stringify(packet)) == true

func close() -> void:
	if available:
		_transport.close()

func _receive(args: Array) -> void:
	if args.size() != 2 or not args[1] is String:
		return
	# Finish the browser callback before entering Godot's match logic.
	call_deferred("_dispatch", str(args[0]), args[1])

func _dispatch(kind: String, data: String) -> void:
	match kind:
		"connected":
			if data in ["host", "guest"]:
				connected.emit(data == "host")
		"message":
			if data.length() <= MAX_PACKET_LENGTH:
				var packet: Variant = JSON.parse_string(data)
				if packet is Dictionary:
					packet_received.emit(packet)
		"disconnected":
			disconnected.emit(data)
