extends RefCounted

var _bridge: JavaScriptObject
var _receive_action: JavaScriptObject
var _activate: Callable
var _set_aim: Callable
var _previous_controls: Array[Dictionary] = []
var _previous_size := Vector2.ZERO
var _previous_heading := ""
var _previous_status := ""

func attach(activate: Callable, set_aim: Callable) -> void:
	if not OS.has_feature("web"):
		return
	_bridge = JavaScriptBridge.get_interface("AtomicGorillasAccessibility")
	if _bridge == null:
		return
	_activate = activate
	_set_aim = set_aim
	_receive_action = JavaScriptBridge.create_callback(_on_action)
	_bridge.connectGame(_receive_action)

func css_scale() -> float:
	return 1.0 if _bridge == null else float(_bridge.cssScale())

func sync(view_size: Vector2, controls: Array[Dictionary], heading: String, status: String) -> void:
	if _bridge == null or view_size.x <= 0.0 or view_size.y <= 0.0:
		return
	if view_size == _previous_size and controls == _previous_controls and heading == _previous_heading and status == _previous_status:
		return
	_previous_size = view_size
	_previous_controls = controls.duplicate(true)
	_previous_heading = heading
	_previous_status = status
	var web_controls: Array[Dictionary] = []
	for control in controls:
		var web_control := control.duplicate()
		var bounds: Rect2 = web_control.rect
		web_control.rect = [bounds.position.x / view_size.x, bounds.position.y / view_size.y,
			bounds.size.x / view_size.x, bounds.size.y / view_size.y]
		web_controls.append(web_control)
	_bridge.renderGame(JSON.stringify({"controls": web_controls, "heading": heading, "status": status}))

func _on_action(args: Array) -> void:
	var key := str(args[0])
	if args.size() == 2:
		_set_aim.call(key, float(args[1]))
	else:
		_activate.call(key)
