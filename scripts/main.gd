extends Node2D

const Duel = preload("res://scripts/duel.gd")
const Arena = preload("res://scripts/arena.gd")
const CITY := preload("res://assets/city.webp")
const MASCOT := preload("res://assets/mascot.webp")
const DISPLAY := preload("res://assets/display.ttf")
const UI := preload("res://assets/ui.ttf")
const PIXEL := preload("res://assets/pixel.ttf")
const INK := Color("#100c1b")
const PANEL := Color("#1f1630")
const LINE := Color("#4a355e")
const MUTED := Color("#c3b1d3")
const CREAM := Color("#fff4dc")
const GOLD := Color("#ffda46")
const PINK := Color("#ff398c")
const CYAN := Color("#57eddf")
const DIFFICULTIES := ["Easy", "Normal", "Hard"]
const DESCRIPTIONS := ["Long aim guide and looser CPU throws.", "Balanced aim and a sharper rival.", "Short aim guide and a precise CPU."]
const FEATURES := [
	["×2", "SPLIT GATES", "Fly through to double your bananas."],
	["+", "POWER UPS", "Hit a crate to upgrade your next throw."],
	[">>", "BULLET TIME", "Watch near hits in slow motion."]
]

var duel := Duel.new()
var arena := Arena.new()
var feed := SubViewport.new()
var screen := Vector2(1200, 820)
var ui_scale := 1.0
var compact := false
var page := "menu"
var dialog := ""
var mode := 0
var difficulty := 1
var sound_enabled := true
var reduced_motion := false
var buttons: Dictionary = {}
var sliders: Dictionary = {}
var battlefield := Rect2()
var pointer := Vector2(-100, -100)
var active_touch := -1
var drag := ""
var drag_start := Vector2.ZERO
var audio: Dictionary = {}
var dot_pattern: ImageTexture

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	texture_repeat = CanvasItem.TEXTURE_REPEAT_ENABLED
	var tile := Image.create_empty(15, 15, false, Image.FORMAT_RGBA8)
	tile.fill(INK)
	tile.fill_rect(Rect2i(5, 5, 2, 2), Color("#231a32"))
	dot_pattern = ImageTexture.create_from_image(tile)
	feed.size = Vector2i(Duel.SIZE)
	feed.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(feed)
	arena.duel = duel
	feed.add_child(arena)
	duel.cue.connect(_play)
	_load_settings()
	_build_audio()
	get_viewport().size_changed.connect(_resize)
	_resize()

func _resize() -> void:
	var viewport_size := get_viewport_rect().size
	compact = viewport_size.x / maxf(1, viewport_size.y) < 1.14
	ui_scale = viewport_size.x / (420.0 if compact else 1200.0)
	if not compact:
		ui_scale = minf(ui_scale, viewport_size.y / 760.0)
	screen = viewport_size / ui_scale
	queue_redraw()

func _process(delta: float) -> void:
	if page == "duel" and dialog.is_empty():
		duel.advance(minf(delta, 0.05))
	queue_redraw()

func _draw() -> void:
	buttons.clear()
	sliders.clear()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * ui_scale)
	var width := minf(screen.x - 28, 1120.0) if not compact else screen.x - 28
	var left := (screen.x - width) * 0.5
	draw_texture_rect(dot_pattern, Rect2(Vector2.ZERO, screen), true)
	_header(left, width)
	if page == "menu":
		_menu(left, width)
	else:
		_match(left, width)
	if not dialog.is_empty():
		_overlay()

func _header(left: float, width: float) -> void:
	var top := 20.0 if compact else 27.0
	draw_rect(Rect2(left, top, 40, 38), GOLD)
	_label("AG", Vector2(left + 5, top + 27), 26, INK, DISPLAY)
	_label("ATOMIC GORILLAS", Vector2(left + 51, top + 23), 27, CREAM, DISPLAY)
	_label("OVERGROWNASIAN STUDIOS", Vector2(left + 52, top + 37), 7, MUTED, PIXEL)
	var right := left + width
	_button("help", Rect2(right - 136, top, 72, 38), "HOW TO", PANEL, CREAM, 17)
	_button("settings", Rect2(right - 57, top, 57, 38), "SET", PANEL, CREAM, 17)
	draw_rect(Rect2(left, top + 54, width, 1), LINE)

func _menu(left: float, width: float) -> void:
	var y := 91.0 if compact else 107.0
	var hero_height := clampf(screen.y * 0.335, 222, 324) if compact else clampf(screen.y - 255.0, 508, 570)
	var hero_width := width if compact else width - 366.0
	var hero := Rect2(left, y, hero_width, hero_height)
	_hero(hero)
	var card := Rect2(left, hero.end.y + 12, width, 294) if compact else Rect2(hero.end.x + 18, y, width - hero_width - 18, hero_height)
	_menu_card(card)
	var after := maxf(hero.end.y, card.end.y) + (13.0 if compact else 20.0)
	_feature_strip(left, width, after)
	if not compact:
		draw_rect(Rect2(left, after + 105, width, 1), LINE)
		_label("OVERGROWNASIAN STUDIOS", Vector2(left, after + 129), 8, MUTED, PIXEL)
		_right("BUILT IN GODOT", Vector2(left + width, after + 129), 8, MUTED, PIXEL)

func _hero(rect: Rect2) -> void:
	var x := rect.position.x
	var y := rect.position.y
	var w := rect.size.x
	var h := rect.size.y
	draw_texture_rect(CITY, rect, false)
	draw_rect(rect, Color(0.06, 0.025, 0.13, 0.19))
	for i in 15:
		var left_side := x + (w * 0.63 / 15.0) * i
		draw_rect(Rect2(left_side, y, w * 0.63 / 15.0 + 1, h), Color(0.08, 0.038, 0.15, 0.54 * (1.0 - i / 15.0)))
	var mascot_h := h * (0.77 if compact else 0.75)
	var mascot_w := mascot_h * float(MASCOT.get_width()) / MASCOT.get_height()
	mascot_w = minf(mascot_w, w * 0.64)
	var mascot_rect := Rect2(rect.end.x - mascot_w - w * 0.018, y + h * 0.16, mascot_w, mascot_h)
	draw_texture_rect(MASCOT, mascot_rect, false)
	var pad := 17.0 if compact else 31.0
	var tag_top := y + (15.0 if compact else 31.0)
	draw_rect(Rect2(x + pad, tag_top, 169 if compact else 194, 24 if compact else 27), PINK)
	_label("ROOFTOP ARTILLERY", Vector2(x + pad + 9, tag_top + (16 if compact else 18)), 8 if compact else 9, INK, PIXEL)
	var first := 64 if compact else 117
	var second := 68 if compact else 121
	var baseline := y + (102 if compact else 214)
	_title("ATOMIC", Vector2(x + pad, baseline), first, CREAM, 7 if compact else 12)
	_title("GORILLAS", Vector2(x + pad - 1, baseline + (51 if compact else 91)), second, GOLD, 7 if compact else 12)
	var strap_y := rect.end.y - (20 if compact else 40)
	draw_rect(Rect2(x + pad, strap_y - 17, 212 if compact else 273, 26 if compact else 32), INK)
	_label("LOB BANANAS. RULE THE ROOFTOPS.", Vector2(x + pad + 9, strap_y + (2 if compact else 6)), 14 if compact else 18, CREAM)
	draw_rect(rect, LINE, false, 2)
	draw_rect(Rect2(x, rect.end.y - 4, w, 4), PINK)
	draw_rect(Rect2(rect.end.x - 55, y, 55, 4), GOLD)

func _menu_card(rect: Rect2) -> void:
	_panel(rect, PANEL)
	var pad := 14.0 if compact else 22.0
	var x := rect.position.x + pad
	var y := rect.position.y
	var w := rect.size.x - pad * 2.0
	draw_rect(Rect2(rect.position.x, y, rect.size.x, 3), GOLD)
	_label("GAME SELECT", Vector2(x, y + (22 if compact else 37)), 9, CYAN, PIXEL)
	_label("PICK YOUR FIGHT", Vector2(x, y + (53 if compact else 85)), 33 if compact else 45, CREAM, DISPLAY)
	var toggle_y := y + (65 if compact else 108)
	var half := (w - 8) * 0.5
	_button("solo", Rect2(x, toggle_y, half, 43 if compact else 50), "SOLO VS CPU", GOLD if mode == 0 else INK, INK if mode == 0 else CREAM, 18)
	_button("versus", Rect2(x + half + 8, toggle_y, half, 43 if compact else 50), "LOCAL VS", GOLD if mode == 1 else INK, INK if mode == 1 else CREAM, 18)
	var label_y := y + (133 if compact else 207)
	if mode == 0:
		_label("CPU DIFFICULTY", Vector2(x, label_y), 9, MUTED, PIXEL)
		var third := (w - 12) / 3.0
		for i in DIFFICULTIES.size():
			var selected := i == difficulty
			_button("difficulty%d" % i, Rect2(x + i * (third + 6), label_y + 13, third, 42 if compact else 50), DIFFICULTIES[i].to_upper(), Color("#3c214a") if selected else INK, PINK if selected else CREAM, 17, PINK if selected else LINE)
		_label(DESCRIPTIONS[difficulty], Vector2(x, label_y + (77 if compact else 90)), 16, MUTED)
	else:
		_label("PASS AND PLAY", Vector2(x, label_y), 9, CYAN, PIXEL)
		_label("Two players share this screen.", Vector2(x, label_y + 32), 22, CREAM)
		_label("Take turns launching from opposite rooftops.", Vector2(x, label_y + 57), 16, MUTED)
	var launch_h := 51.0 if compact else 66.0
	var launch_y := rect.end.y - launch_h - (15.0 if compact else 43.0)
	_button("play", Rect2(x, launch_y, w, launch_h), "ENTER THE ARENA   >", GOLD, INK, 25 if compact else 30)
	if not compact:
		_center("FIRST TO 3 POINTS WINS", Vector2(x + w / 2, rect.end.y - 18.0), 8, MUTED, PIXEL)

func _feature_strip(left: float, width: float, y: float) -> void:
	var gap := 7.0 if compact else 12.0
	var size := (width - gap * 2) / 3.0
	for i in FEATURES.size():
		var x := left + (size + gap) * i
		var feature: Array = FEATURES[i]
		var color: Color = [CYAN, PINK, GOLD][i]
		var rect := Rect2(x, y, size, 61 if compact else 76)
		_panel(rect, PANEL)
		if compact:
			_center(feature[0], Vector2(rect.get_center().x, y + 28), 25, color, DISPLAY)
			_center(feature[1], Vector2(rect.get_center().x, y + 48), 14, CREAM)
		else:
			draw_rect(Rect2(x + 13, y + 15, 46, 46), INK)
			_center(feature[0], Vector2(x + 36, y + 47), 29, color, DISPLAY)
			_label(feature[1], Vector2(x + 72, y + 30), 10, color, PIXEL)
			_label(feature[2], Vector2(x + 72, y + 54), 16, MUTED)

func _match(left: float, width: float) -> void:
	var y := 88.0 if compact else 100.0
	var rival := "CPU" if duel.solo else "CYAN"
	var round_label := "ROUND %02d" % duel.round_number
	_button("home", Rect2(left, y, 64, 35), "< MENU", PANEL, CREAM, 15)
	_center(round_label, Vector2(left + width / 2.0, y + 24), 10, MUTED, PIXEL)
	_right("FIRST TO 3", Vector2(left + width, y + 24), 8, MUTED, PIXEL)
	var header_y := y + 44
	draw_rect(Rect2(left, header_y, width, 51), PANEL)
	draw_rect(Rect2(left, header_y, width, 51), LINE, false)
	_label("PINK  %d" % duel.score[0], Vector2(left + 12, header_y + 34), 27, PINK, DISPLAY)
	_right("%d  %s" % [duel.score[1], rival], Vector2(left + width - 12, header_y + 34), 27, CYAN, DISPLAY)
	var wind_arrow := ">" if duel.wind >= 0.0 else "<"
	var speed := "%02d" % absi(int(duel.wind))
	_center("WIND " + wind_arrow + " " + speed, Vector2(left + width / 2.0, header_y + 30), 9, GOLD, PIXEL)
	var battle_width := width if compact else minf(width, (screen.y - 370) / 0.535)
	battle_width = maxf(300, battle_width)
	var battle_x := left + (width - battle_width) * 0.5
	battlefield = Rect2(battle_x, header_y + 57, battle_width, battle_width * 0.535)
	draw_texture_rect(feed.get_texture(), battlefield, false)
	draw_rect(battlefield, LINE, false, 2)
	var status_y := battlefield.end.y + 8
	var aim_x := left if compact else battle_x
	var aim_width := width if compact else battle_width
	var aim_rect := Rect2(aim_x, status_y, aim_width, 191 if compact else 145)
	_panel(aim_rect, PANEL)
	var turn_label := "PINK'S TURN" if duel.turn == 0 else rival + "'S TURN"
	var status := duel.message if not duel.message.is_empty() else turn_label
	if duel.phase == "aim" and duel.is_cpu():
		status = "CPU IS AIMING…"
	elif duel.phase == "flight" and duel.message.is_empty():
		status = "BANANA IN FLIGHT"
	elif duel.phase == "settle" and duel.message.is_empty():
		status = "NEXT TURN…"
	_label(status, Vector2(aim_x + 13, status_y + 29), 24, PINK if duel.turn == 0 else CYAN, DISPLAY)
	var upgrade: String = duel.loaded[duel.turn]
	if not upgrade.is_empty():
		_right(upgrade + " LOADED", Vector2(aim_rect.end.x - 12, status_y + 24), 8, GOLD, PIXEL)

	if compact:
		var half := (aim_width - 42) / 2.0
		_slider("angle", Rect2(aim_x + 13, status_y + 42, half, 59), "ANGLE", duel.angle, 15, 85)
		_slider("power", Rect2(aim_x + 29 + half, status_y + 42, half, 59), "POWER", duel.power, Duel.MIN_POWER, Duel.MAX_POWER)
		_button("throw", Rect2(aim_x + 13, status_y + 108, aim_width - 26, 54), "THROW BANANA   >", GOLD if duel.can_aim() else LINE, INK if duel.can_aim() else MUTED, 25)
		_center("Drag in arena or adjust sliders.", Vector2(aim_rect.get_center().x, aim_rect.end.y - 11), 14, MUTED)
	else:
		var cell := (aim_width - 68) / 3.0
		_slider("angle", Rect2(aim_x + 14, status_y + 42, cell, 58), "ANGLE", duel.angle, 15, 85)
		_slider("power", Rect2(aim_x + 34 + cell, status_y + 42, cell, 58), "POWER", duel.power, Duel.MIN_POWER, Duel.MAX_POWER)
		_button("throw", Rect2(aim_x + 54 + cell * 2, status_y + 42, cell, 60), "THROW BANANA   >", GOLD if duel.can_aim() else LINE, INK if duel.can_aim() else MUTED, 27)
		_label("Drag in arena or use the sliders   •   Arrow keys to aim   •   Space to throw", Vector2(aim_x + 14, status_y + 126), 16, MUTED)

	if duel.phase in ["round", "match"] and duel.slow <= 0.0:
		var card_w := minf(battlefield.size.x - 24, 410)
		var card := Rect2(battlefield.get_center() - Vector2(card_w / 2.0, 71), Vector2(card_w, 142))
		_panel(card, INK)
		draw_rect(Rect2(card.position.x, card.position.y, card_w, 3), GOLD)
		_center(duel.message, card.position + Vector2(card_w / 2.0, 57), 43, GOLD, DISPLAY)
		_button("next", Rect2(card.position.x + 16, card.end.y - 61, card_w - 32, 46), "PLAY AGAIN" if duel.phase == "match" else "NEXT ROUND", PINK, INK, 23)

func _overlay() -> void:
	buttons.clear()
	sliders.clear()
	draw_rect(Rect2(Vector2.ZERO, screen), Color(0.04, 0.02, 0.07, 0.86))
	var width := minf(screen.x - 28, 505)
	var height := 355.0 if dialog == "help" else (240.0 if dialog == "leave" else 277.0)
	var rect := Rect2((screen - Vector2(width, height)) * 0.5, Vector2(width, height))
	_panel(rect, PANEL)
	draw_rect(Rect2(rect.position, Vector2(width, 4)), GOLD)
	var x := rect.position.x + 20
	var y := rect.position.y
	var title := "HOW TO PLAY" if dialog == "help" else ("LEAVE THIS MATCH?" if dialog == "leave" else "SETTINGS")
	_label(title, Vector2(x, y + 54), 36, CREAM, DISPLAY)
	_button("dismiss", Rect2(rect.end.x - 61, y + 17, 43, 40), "×", INK, CREAM, 25)
	if dialog == "help":
		_help_line("01", "AIM & THROW", "Drag up in the arena or use the sliders.", x, y + 103, CYAN)
		_help_line("02", "COLLECT UPGRADES", "×2 gates split shots. M is Mega. C is Cluster.", x, y + 172, PINK)
		_help_line("03", "OWN THE ROOFTOPS", "Hit your rival. Three points wins the match.", x, y + 241, GOLD)
		_button("close", Rect2(x, rect.end.y - 59, width - 40, 43), "GOT IT", GOLD, INK, 22)
	elif dialog == "leave":
		_label("This match’s score will be cleared.", Vector2(x, y + 99), 20, MUTED)
		_button("confirm_home", Rect2(x, y + 118, width - 40, 45), "RETURN TO MENU", PINK, INK, 22)
		_button("close", Rect2(x, y + 177, width - 40, 45), "KEEP PLAYING", GOLD, INK, 22)
	else:
		_button("sound", Rect2(x, y + 78, width - 40, 48), "SOUND    " + ("ON" if sound_enabled else "OFF"), INK, CREAM, 21)
		_button("motion", Rect2(x, y + 140, width - 40, 48), "BULLET TIME    " + ("OFF" if reduced_motion else "ON"), INK, CREAM, 21)
		_button("close", Rect2(x, rect.end.y - 65, width - 40, 46), "DONE", GOLD, INK, 22)

func _help_line(number: String, title: String, description: String, x: float, y: float, color: Color) -> void:
	_label(number, Vector2(x, y - 2), 10, color, PIXEL)
	_label(title, Vector2(x + 33, y), 21, CREAM, DISPLAY)
	_label(description, Vector2(x + 33, y + 24), 17, MUTED)

func _slider(key: String, rect: Rect2, title: String, value: float, lo: float, hi: float) -> void:
	sliders[key] = rect
	_label(title, rect.position + Vector2(0, 17), 19, CREAM)
	_right("%d%s" % [roundi(value), "°" if key == "angle" else "%"], Vector2(rect.end.x, rect.position.y + 17), 19, GOLD)
	var track := Rect2(rect.position.x + 5, rect.position.y + 37, rect.size.x - 10, 6)
	var amount := (value - lo) / (hi - lo)
	draw_rect(track, LINE)
	draw_rect(Rect2(track.position, Vector2(track.size.x * amount, 6)), GOLD)
	draw_rect(Rect2(track.position + Vector2(track.size.x * amount - 7, -7), Vector2(14, 20)), GOLD)

func _panel(rect: Rect2, fill: Color) -> void:
	draw_rect(Rect2(rect.position + Vector2(3, 4), rect.size), Color("#08060e"))
	draw_rect(rect, fill)
	draw_rect(rect, LINE, false, 1.5)

func _button(key: String, rect: Rect2, title: String, fill: Color, fg: Color, font_size: int, border := LINE) -> void:
	buttons[key] = rect
	var hover := rect.has_point(pointer) and (dialog.is_empty() or key in ["close", "dismiss", "sound", "motion", "confirm_home"])
	var enabled := key != "throw" or duel.can_aim()
	var shade := fill.lightened(0.14) if hover and enabled else fill
	draw_rect(Rect2(rect.position + Vector2(0, 3), rect.size), Color("#0b0912"))
	draw_rect(rect, shade)
	draw_rect(rect, border, false, 1.5)
	if fill == GOLD:
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3)), Color("#fff197"))
	_center(title, rect.get_center() + Vector2(0, font_size * 0.32), font_size, fg, DISPLAY if font_size >= 23 else UI)

func _label(line: String, at: Vector2, font_size: int, color: Color, font: Font = UI) -> void:
	draw_string(font, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)

func _title(line: String, at: Vector2, font_size: int, color: Color, stroke: int) -> void:
	draw_string_outline(DISPLAY, at + Vector2(3, 6), line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, stroke + 1, INK)
	draw_string_outline(DISPLAY, at, line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, stroke, INK)
	_label(line, at, font_size, color, DISPLAY)

func _center(line: String, at: Vector2, font_size: int, color: Color, font: Font = UI) -> void:
	_label(line, at - Vector2(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x / 2.0, 0), font_size, color, font)

func _right(line: String, at: Vector2, font_size: int, color: Color, font: Font = UI) -> void:
	_label(line, at - Vector2(font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x, 0), font_size, color, font)

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and active_touch == -1:
			active_touch = event.index
			_press(event.position / ui_scale)
		elif not event.pressed and active_touch == event.index:
			_release(event.position / ui_scale)
			active_touch = -1
	elif event is InputEventScreenDrag and event.index == active_touch:
		_move(event.position / ui_scale)
	elif event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and active_touch == -1:
		if event.pressed:
			_press(event.position / ui_scale)
		else:
			_release(event.position / ui_scale)
	elif event is InputEventMouseMotion and active_touch == -1:
		_move(event.position / ui_scale)
	elif event is InputEventKey and event.pressed:
		_key(event.keycode)

func _key(code: Key) -> void:
	if code == KEY_ESCAPE:
		if not dialog.is_empty():
			dialog = ""
		elif page == "duel":
			_action("home")
		else:
			dialog = "help"
		return
	if not dialog.is_empty():
		return
	if page == "menu" and code == KEY_ENTER:
		_action("play")
	elif page == "duel":
		if code in [KEY_SPACE, KEY_ENTER] and duel.phase in ["round", "match"] and duel.slow <= 0.0:
			_action("next")
		elif duel.can_aim():
			match code:
				KEY_SPACE, KEY_ENTER: _action("throw")
				KEY_UP: duel.angle = minf(85, duel.angle + 1)
				KEY_DOWN: duel.angle = maxf(15, duel.angle - 1)
				KEY_LEFT: duel.power = maxf(Duel.MIN_POWER, duel.power - 1)
				KEY_RIGHT: duel.power = minf(Duel.MAX_POWER, duel.power + 1)

func _press(at: Vector2) -> void:
	pointer = at
	if dialog.is_empty() and page == "duel" and duel.can_aim():
		for key in sliders:
			if sliders[key].has_point(at):
				drag = key
				_move(at)
				return
		if battlefield.has_point(at):
			drag = "arena"
			drag_start = at
			return
	for key in buttons:
		if buttons[key].has_point(at):
			drag = "button:" + key
			return

func _release(at: Vector2) -> void:
	_move(at)
	if drag.begins_with("button:"):
		var key := drag.trim_prefix("button:")
		if buttons.has(key) and buttons[key].has_point(at):
			_action(key)
	drag = ""

func _move(at: Vector2) -> void:
	pointer = at
	if page != "duel" or not duel.can_aim() or not dialog.is_empty():
		return
	if drag == "arena":
		var aim := (at - drag_start) / battlefield.size.x * Duel.SIZE.x
		if aim.length() > 12:
			duel.angle = clampf(rad_to_deg(atan2(absf(aim.y), absf(aim.x))), 15, 85)
			duel.power = clampf(aim.length() / 2.7, Duel.MIN_POWER, Duel.MAX_POWER)
	elif sliders.has(drag):
		var rect: Rect2 = sliders[drag]
		var amount := clampf((at.x - rect.position.x - 5) / (rect.size.x - 10), 0, 1)
		if drag == "angle":
			duel.angle = roundf(lerpf(15, 85, amount))
		else:
			duel.power = roundf(lerpf(Duel.MIN_POWER, Duel.MAX_POWER, amount))

func _action(key: String) -> void:
	if key != "throw":
		_play("click", Vector2.ZERO)
	match key:
		"help": dialog = "help"
		"settings": dialog = "settings"
		"close", "dismiss": dialog = ""
		"sound":
			sound_enabled = not sound_enabled
			_save_settings()
		"motion":
			reduced_motion = not reduced_motion
			duel.slow_motion = not reduced_motion
			duel.slow = 0
			_save_settings()
		"solo": mode = 0
		"versus": mode = 1
		"play":
			duel.start(mode == 0, difficulty)
			arena.reset_view()
			feed.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			page = "duel"
		"home":
			if duel.phase == "match":
				_action("confirm_home")
			else:
				dialog = "leave"
		"confirm_home":
			page = "menu"
			dialog = ""
			feed.render_target_update_mode = SubViewport.UPDATE_DISABLED
		"throw":
			if duel.can_aim():
				duel.throw()
		"next":
			if duel.phase == "match":
				_action("play")
			elif duel.phase == "round":
				duel.round_number += 1
				duel.new_round()
				arena.reset_view()
		_:
			if key.begins_with("difficulty"):
				difficulty = int(key.trim_prefix("difficulty"))

func _load_settings() -> void:
	var settings := ConfigFile.new()
	if settings.load("user://atomic-settings.cfg") == OK:
		sound_enabled = settings.get_value("game", "sound", true)
		reduced_motion = settings.get_value("game", "reduced_motion", false)
	duel.slow_motion = not reduced_motion

func _save_settings() -> void:
	var settings := ConfigFile.new()
	settings.set_value("game", "sound", sound_enabled)
	settings.set_value("game", "reduced_motion", reduced_motion)
	settings.save("user://atomic-settings.cfg")

func _build_audio() -> void:
	var presets := {"click": [580.0, 0.055, 0.0, 1.3], "throw": [315.0, 0.18, 0.08, 1.9],
		"split": [470.0, 0.24, 0.0, 2.4], "upgrade": [670.0, 0.29, 0.0, 1.7],
		"boom": [104.0, 0.32, 0.66, 0.25]}
	var noise := RandomNumberGenerator.new()
	noise.seed = 604
	for key in presets:
		var preset: Array = presets[key]
		var stream := AudioStreamWAV.new()
		stream.format = AudioStreamWAV.FORMAT_16_BITS
		stream.mix_rate = 22050
		var samples := PackedByteArray()
		var duration: float = preset[1]
		var sample_count := int(duration * stream.mix_rate)
		samples.resize(sample_count * 2)
		var oscillator := 0.0
		for i in sample_count:
			var t := float(i) / sample_count
			oscillator += TAU * lerpf(preset[0], preset[0] * preset[3], t) / stream.mix_rate
			var wave := lerpf(signf(sin(oscillator)) * 0.4, noise.randf_range(-1, 1), preset[2])
			var amplitude := wave * pow(1.0 - t, 2.0) * minf(1.0, t * 100.0)
			samples.encode_s16(i * 2, int(amplitude * 26000))
		stream.data = samples
		var player := AudioStreamPlayer.new()
		player.stream = stream
		player.volume_db = -10
		add_child(player)
		audio[key] = player

func _play(key: String, _at: Vector2) -> void:
	if sound_enabled and audio.has(key):
		audio[key].play()
