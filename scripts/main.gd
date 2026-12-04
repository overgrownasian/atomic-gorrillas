extends Node2D

const Duel = preload("res://scripts/duel.gd")
const Arena = preload("res://scripts/arena.gd")
const HighScores = preload("res://scripts/high_scores.gd")
const WebAccessibility = preload("res://scripts/web_accessibility.gd")
const OnlineTransport = preload("res://scripts/online_transport.gd")
const OnlineMatch = preload("res://scripts/online_match.gd")
const REACTOR := preload("res://assets/reactor.webp")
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
const GAME_OVER_SECONDS := 4.0
const TAP_TARGET := 44.0
const DIFFICULTIES := ["Easy", "Normal", "Hard"]
const DESCRIPTIONS := ["Long aim guide and looser CPU throws.", "Balanced aim and a sharper rival.", "Short aim guide and a precise CPU."]
const FEATURES := [
	["×2", "SPLIT GATES", "Fly through to double your bananas."],
	["+", "POWER UPS", "Hit a crate for a round-long upgrade."],
	[">>", "BULLET TIME", "Watch near hits in slow motion."]
]

var duel := Duel.new()
var arena := Arena.new()
var high_scores := HighScores.new()
var web_access := WebAccessibility.new()
var online_transport := OnlineTransport.new()
var online: OnlineMatch
var connection_notice := ""
var feed := SubViewport.new()
var screen := Vector2(1200, 820)
var ui_scale := 1.0
var css_scale := 1.0
var portrait := false
var manual_aim := false
var keyboard_aim := false
var stored_aim := Vector2.ZERO
var learned_pull: Array[bool] = [false, false]
var pull_notice := ""
var pull_notice_time := 0.0
var last_local_turn := -1
var pass_pending := false
var starting_district := -1
var retry_district := -1
var retry_difficulty := -1
var page := "menu"
var game_over_remaining := GAME_OVER_SECONDS
var game_over_ready := false
var qualifying_rank := -1
var initials: Array[int] = [0, 0, 0]
var active_initial := 0
var score_save_failed := false
var dialog := ""
var mode := 0
var difficulty := 1
var sound_enabled := true
var reduced_motion := false
var show_last_shot := true
var buttons: Dictionary = {}
var sliders: Dictionary = {}
var controls: Array[Dictionary] = []
var keyboard_focus := ""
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
	web_access.attach(_action, _web_set_aim)
	online_transport.connected.connect(_start_online)
	online_transport.packet_received.connect(_receive_online_packet)
	online_transport.disconnected.connect(_online_connection_ended)
	online_transport.attach()
	_load_settings()
	high_scores.load_scores()
	_build_audio()
	get_viewport().size_changed.connect(_resize)
	_resize()

func _resize() -> void:
	var viewport_size := get_viewport_rect().size
	css_scale = web_access.css_scale()
	_cancel_input()
	portrait = viewport_size.x < viewport_size.y
	var min_size := Vector2(1040, 510) if page == "duel" else Vector2(1060, 560)
	if portrait:
		min_size = Vector2(420, 610 if page == "duel" else 705)
	ui_scale = maxf(0.1, minf(viewport_size.x / min_size.x, viewport_size.y / min_size.y))
	screen = viewport_size / ui_scale
	arena.view_size = Vector2(Duel.SIZE.x, clampf(screen.y * 1.14, 755.0, 1040.0)) if portrait else Duel.SIZE
	feed.size = Vector2i(arena.view_size)
	arena.queue_redraw()
	queue_redraw()

func _process(delta: float) -> void:
	arena.paused = page != "duel" or (online == null and not dialog.is_empty())
	if online != null:
		online.advance(minf(delta, 0.05))
	if not arena.paused:
		if online == null:
			duel.advance(minf(delta, 0.05))
		pull_notice_time = maxf(0.0, pull_notice_time - delta)
		if online == null and not duel.solo and duel.can_aim() and duel.turn != last_local_turn:
			last_local_turn = duel.turn
			pass_pending = true
	if _show_game_over():
		if not game_over_ready:
			qualifying_rank = high_scores.qualifying_rank(duel.solo_points())
			game_over_ready = true
		if qualifying_rank < 0:
			game_over_remaining = maxf(0.0, game_over_remaining - minf(delta, 0.05))
			if game_over_remaining <= 0.0:
				_action("confirm_home")
	arena.show_guide = _can_aim() and (not arena.pull.is_zero_approx() if arena.holding else manual_aim or keyboard_aim)
	arena.show_pull_hint = page == "duel" and dialog.is_empty() and _can_aim() and not learned_pull[duel.turn] and not arena.holding and not manual_aim and not keyboard_aim
	queue_redraw()

func _draw() -> void:
	_clear_controls()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * ui_scale)
	var width := minf(screen.x - (16.0 if portrait and page == "duel" else 28.0), 460.0 if portrait else 1220.0)
	var left := (screen.x - width) * 0.5
	draw_texture_rect(dot_pattern, Rect2(Vector2.ZERO, screen), true)
	if page == "menu":
		_header(left, width)
		_menu(left, width)
	else:
		_match(left, width)
	if _show_game_over():
		_game_over()
	elif not dialog.is_empty():
		_overlay()
	_draw_keyboard_focus()
	if OS.has_feature("web"):
		var heading := "Atomic Gorillas"
		var status := ""
		if _show_game_over():
			heading = "Game over"
			status = "Level %d. Final score %d." % [duel.round_number, duel.solo_points()]
			if qualifying_rank >= 0:
				status += " Rank %d. Enter three initials." % (qualifying_rank + 1)
		elif not dialog.is_empty():
			heading = {"help": "How to play", "settings": "Settings", "scores": "High scores", "leave": "Leave this match?",
				"online_connecting": "Connecting", "online_lost": "Connection ended"}.get(dialog, heading)
			if dialog == "online_lost":
				status = connection_notice
		elif page == "duel":
			heading = Arena.DISTRICTS[duel.district][0]
			var lines := _match_status()
			var sentences := PackedStringArray([lines[0]])
			if online != null:
				sentences.append("You are " + duel.fighter_name(online.side))
			if lines.size() > 1 and lines[0] != "RELEASE TO THROW":
				sentences.append(lines[1])
			sentences.append("Pink %d hearts. %s %d hearts." % [duel.hearts[0], duel.fighter_name(1), duel.hearts[1]])
			sentences.append_array(_match_details())
			for line in sentences:
				if not line.is_empty():
					status += (" " if not status.is_empty() else "") + line
					if not ".!?…".contains(line.right(1)):
						status += "."
		web_access.sync(screen, controls, heading, status)

func _tap_height() -> float:
	return clampf(TAP_TARGET / (ui_scale * css_scale), TAP_TARGET, 79.0)

func _clear_controls() -> void:
	buttons.clear()
	sliders.clear()
	controls.clear()

func _show_game_over() -> bool:
	return page == "duel" and duel.solo_lost() and duel.slow <= 0.0

func _can_aim() -> bool:
	return duel.can_aim() if online == null else online.can_aim()

func _header(left: float, width: float) -> void:
	var top := 15.0
	var height := _tap_height()
	draw_rect(Rect2(left, top, 40, 39), GOLD)
	_atom(Vector2(left + 20, top + 19.5), 15.0, INK, 2.0)
	_label("ATOMIC GORILLAS", Vector2(left + 51, top + 23), 24 if portrait else 27, CREAM, DISPLAY)
	_label("OVERGROWNASIAN STUDIOS", Vector2(left + 52, top + 37), 7, MUTED, PIXEL)
	var right := left + width
	var header_button := 72.0 if portrait else 102.0
	_button("help", Rect2(right - header_button * 2 - 8, top, header_button, height), "HOW TO", PANEL, CREAM, 18)
	_button("settings", Rect2(right - header_button, top, header_button, height), "SETTINGS", PANEL, CREAM, 18)
	draw_rect(Rect2(left, top + height + 7, width, 1), LINE)

func _menu(left: float, width: float) -> void:
	var y := maxf(82.0, 31.0 + _tap_height())
	var card_minimum := (145.0 if portrait else 162.0) + _tap_height() * 4.0
	if portrait:
		var hero_height := maxf(145.0, minf(clampf(screen.y * 0.28, 190.0, 307.0), screen.y - y - card_minimum - 28.0))
		var compact_hero := Rect2(left, y, width, hero_height)
		_hero(compact_hero)
		var card := Rect2(left, compact_hero.end.y + 11.0, width, card_minimum)
		_menu_card(card)
		if card.end.y + 76.0 < screen.y:
			_feature_strip(left, width, card.end.y + 11.0)
		return
	var height := maxf(card_minimum, minf(screen.y - y - 101.0, 550.0))
	var card_width := clampf(width * 0.34, 333.0, 416.0)
	var hero := Rect2(left, y, width - card_width - 16, height)
	_hero(hero)
	_menu_card(Rect2(hero.end.x + 16, y, card_width, height))
	if hero.end.y + 92.0 < screen.y:
		_feature_strip(left, width, hero.end.y + 14)

func _hero(rect: Rect2) -> void:
	var x := rect.position.x
	var y := rect.position.y
	var w := rect.size.x
	var h := rect.size.y
	var source_size := REACTOR.get_size()
	var crop_width := minf(source_size.x, source_size.y * w / h)
	var crop := Rect2(Vector2((source_size.x - crop_width) * 0.64, 0.0), Vector2(crop_width, source_size.y))
	draw_texture_rect_region(REACTOR, rect, crop)
	draw_rect(rect, Color(0.13, 0.035, 0.17, 0.30))
	_atom(Vector2(x + w * 0.72, y + h * 0.41), h * 0.30, Color(PINK, 0.53), 4.0)
	for i in 15:
		var left_side := x + (w * 0.63 / 15.0) * i
		draw_rect(Rect2(left_side, y, w * 0.63 / 15.0 + 1, h), Color(0.08, 0.038, 0.15, 0.54 * (1.0 - i / 15.0)))
	var mascot_h := h * (0.73 if portrait else 0.78)
	var mascot_w := mascot_h * float(MASCOT.get_width()) / MASCOT.get_height()
	mascot_w = minf(mascot_w, w * 0.64)
	var mascot_rect := Rect2(rect.end.x - mascot_w - w * 0.018, y + h * 0.16, mascot_w, mascot_h)
	draw_texture_rect(MASCOT, mascot_rect, false)
	var pad := 18.0 if portrait else 30.0
	var first := roundi(clampf(w * 0.17, 64.0, 74.0)) if portrait else roundi(clampf(w * 0.16, 89.0, 121.0))
	var second := first + 4
	var baseline := y + h * 0.37
	var outline := 8 if portrait else 12
	_title("ATOMIC", Vector2(x + pad, baseline), first, CREAM, outline)
	_title("GORILLAS", Vector2(x + pad - 1, baseline + first * 0.77), second, GOLD, outline)
	var strap_y := rect.end.y - (25.0 if portrait else 38.0)
	draw_rect(Rect2(x + pad, strap_y - 17, 164 if portrait else 244, 29 if portrait else 32), INK)
	_label("Pull back. Let it fly.", Vector2(x + pad + 11, strap_y + 5), 19 if portrait else 23, CREAM)
	draw_rect(rect, LINE, false, 2)
	draw_rect(Rect2(x, rect.end.y - 4, w, 4), PINK)
	for i in 9:
		var mark := Vector2(rect.end.x - 21 - i * 15, y + 8)
		draw_colored_polygon(PackedVector2Array([mark, mark + Vector2(8, 0), mark + Vector2(-1, 13), mark + Vector2(-9, 13)]), GOLD)

func _atom(at: Vector2, radius: float, color: Color, stroke: float) -> void:
	for angle in [0.0, PI / 3.0, -PI / 3.0]:
		var orbit := PackedVector2Array()
		for i in range(37):
			var direction := Vector2.from_angle(TAU * i / 36.0)
			orbit.append((at + (direction * Vector2(radius, radius * 0.36)).rotated(angle)).round())
		draw_polyline(orbit, color, stroke)
	draw_circle(at, maxf(2.0, radius * 0.11), color)

func _menu_card(rect: Rect2) -> void:
	_panel(rect, PANEL)
	var pad := 17.0 if portrait else 21.0
	var x := rect.position.x + pad
	var y := rect.position.y
	var w := rect.size.x - pad * 2.0
	draw_rect(Rect2(rect.position.x, y, rect.size.x, 3), GOLD)
	_label("Pick your fight", Vector2(x, y + (45 if portrait else 55)), 39 if portrait else 46, CREAM, DISPLAY)
	var toggle_y := y + (57.0 if portrait else 75.0)
	var toggle_height := _tap_height()
	var mode_width := (w - 16) / 3.0 if online_transport.available else (w - 8) * 0.5
	var solo_label := "SOLO" if online_transport.available else "SOLO VS CPU"
	_button("solo", Rect2(x, toggle_y, mode_width, toggle_height), solo_label, GOLD if mode == 0 else INK, INK if mode == 0 else CREAM, 18)
	_button("versus", Rect2(x + mode_width + 8, toggle_y, mode_width, toggle_height), "LOCAL VS", GOLD if mode == 1 else INK, INK if mode == 1 else CREAM, 18)
	if online_transport.available:
		_button("online", Rect2(x + 2 * (mode_width + 8), toggle_y, mode_width, toggle_height), "ONLINE VS", INK, CYAN, 18)
	var label_y := toggle_y + toggle_height + 20.0
	if mode == 0:
		_label("CPU DIFFICULTY", Vector2(x, label_y), 9, MUTED, PIXEL)
		var third := (w - 12) / 3.0
		for i in DIFFICULTIES.size():
			var selected := i == difficulty
			_button("difficulty%d" % i, Rect2(x + i * (third + 6), label_y + 11, third, toggle_height), DIFFICULTIES[i].to_upper(), Color("#3c214a") if selected else INK, PINK if selected else CREAM, 17, PINK if selected else LINE)
		_label(DESCRIPTIONS[difficulty], Vector2(x, label_y + toggle_height + 27.0), 16, MUTED)
	else:
		_label("PASS AND PLAY", Vector2(x, label_y), 9, CYAN, PIXEL)
		_label("Two players share this screen.", Vector2(x, label_y + 32), 22, CREAM)
		_label("Best of %d levels. First to %d wins." % [Duel.BEST_OF_LEVELS, Duel.LEVELS_TO_WIN],
			Vector2(x, label_y + 57), 16, MUTED)
	var launch_h := toggle_height
	var launch_y := rect.end.y - launch_h * 2.0 - 23.0
	_launch_button(Rect2(x, launch_y, w, launch_h))
	_button("scores", Rect2(x, launch_y + launch_h + 8.0, w, toggle_height), "HIGH SCORES", INK, CREAM, 19)

func _launch_button(rect: Rect2) -> void:
	var title := "Retry solo" if _can_retry() else "Enter the arena"
	buttons["play"] = rect
	controls.append({"key": "play", "label": title, "rect": rect})
	var at := rect.position
	var end := rect.end
	var shape := PackedVector2Array([at, Vector2(end.x - 18, at.y), Vector2(end.x, at.y + 18), end, Vector2(at.x + 18, end.y), Vector2(at.x, end.y - 18)])
	draw_set_transform(Vector2(0, 4) * ui_scale, 0.0, Vector2.ONE * ui_scale)
	draw_colored_polygon(shape, Color("#76562c"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * ui_scale)
	draw_colored_polygon(shape, GOLD.lightened(0.16) if rect.has_point(pointer) else GOLD)
	_center(title, rect.get_center() + Vector2(0, 11), 35, INK, DISPLAY)

func _feature_strip(left: float, width: float, y: float) -> void:
	var gap := 12.0
	var size := (width - gap * 2) / 3.0
	for i in FEATURES.size():
		var x := left + (size + gap) * i
		var feature: Array = FEATURES[i]
		var color: Color = [CYAN, PINK, GOLD][i]
		_panel(Rect2(x, y, size, 55 if portrait else 73), PANEL)
		if portrait:
			_center(feature[0], Vector2(x + size / 2.0, y + 29), 23, color, DISPLAY)
			_center(feature[1], Vector2(x + size / 2.0, y + 43), 7, CREAM, PIXEL)
		else:
			draw_rect(Rect2(x + 13, y + 13, 46, 46), INK)
			_center(feature[0], Vector2(x + 36, y + 46), 29, color, DISPLAY)
			_label(feature[1], Vector2(x + 72, y + 29), 10, color, PIXEL)
			_label(feature[2], Vector2(x + 72, y + 52), 16, MUTED)

func _match(left: float, width: float) -> void:
	var tap := _tap_height()
	var header_height := tap + (51.0 if portrait else 0.0)
	var controls_height := tap + 113.0 if portrait else maxf(tap + 12.0, 72.0)
	var battle_scale := minf(width / arena.view_size.x, (screen.y - header_height - controls_height - 36.0) / arena.view_size.y)
	var battle_size := arena.view_size * battle_scale
	var center_x := left + width / 2.0
	var y := maxf(12.0, (screen.y - battle_size.y - header_height - controls_height - 10.0) * 0.5)
	battlefield = Rect2(Vector2(center_x - battle_size.x / 2.0, y + header_height + 5.0), battle_size)
	var x := battlefield.position.x
	var right := battlefield.end.x
	var nav_width := 62.0 if portrait else maxf(tap, 76.0)
	var rival := "CPU" if duel.solo else "CYAN"
	var wind_arrow := ">" if duel.wind >= 0.0 else "<"
	var level_label := "L%d" % duel.round_number
	if not duel.solo:
		level_label += "/%d" % Duel.BEST_OF_LEVELS
	_panel(Rect2(x, y, battle_size.x, header_height), PANEL)
	_button("home", Rect2(x, y, nav_width, tap), "MENU", INK, CREAM, 18)
	_button("help", Rect2(right - nav_width, y, nav_width, tap), "HELP", INK, CREAM, 18)
	_center(Arena.DISTRICTS[duel.district][0].to_upper(), Vector2(center_x, y + tap * 0.47), 23 if portrait else 26, CREAM, DISPLAY)
	_center("%s  ·  WIND %s %02d" % [level_label, wind_arrow, absi(int(duel.wind))], Vector2(center_x, y + tap * 0.81), 12 if portrait else 13, GOLD)
	var pink_score: int = duel.solo_points() if duel.solo else duel.score[0]
	var pink_label := "PINK  %d" % pink_score
	var rival_label := rival if duel.solo else "%d  %s" % [duel.score[1], rival]
	if online != null:
		if online.side == 0:
			pink_label = "YOU  %d" % pink_score
		else:
			rival_label = "%d  YOU" % duel.score[1]
	if portrait:
		draw_line(Vector2(x + 12, y + tap), Vector2(right - 12, y + tap), LINE)
		_draw_fighter_score(0, pink_label, Vector2(x + 15, y + tap + 31.0))
		_draw_fighter_score(1, rival_label, Vector2(right - 15, y + tap + 31.0))
	else:
		_draw_fighter_score(0, pink_label, Vector2(x + nav_width + 16, y + tap * 0.44))
		_draw_fighter_score(1, rival_label, Vector2(right - nav_width - 16, y + tap * 0.44))

	draw_texture_rect(feed.get_texture(), battlefield, false)
	draw_rect(battlefield, LINE, false, 2)
	_match_controls(Rect2(x, battlefield.end.y + 8.0, battle_size.x, controls_height), tap)
	if duel.phase in ["round", "match"] and duel.slow <= 0.0 and not duel.solo_lost():
		_round_result(tap)

func _draw_fighter_score(fighter: int, title: String, at: Vector2) -> void:
	var color := PINK if fighter == 0 else CYAN
	if portrait:
		var hearts_width := 62.0
		if fighter == 0:
			_label(title, at, 24, color, DISPLAY)
			_health_hearts(Vector2(at.x + _measure(title, 24, DISPLAY) + 12, at.y - 13), duel.hearts[fighter], color, 1.29)
		else:
			_right(title, at, 24, color, DISPLAY)
			_health_hearts(Vector2(at.x - _measure(title, 24, DISPLAY) - hearts_width - 12, at.y - 13), duel.hearts[fighter], color, 1.29)
	else:
		if fighter == 0:
			_label(title, at, 26, color, DISPLAY)
		else:
			_right(title, at, 26, color, DISPLAY)
		var start := at.x if fighter == 0 else at.x - 54
		_health_hearts(Vector2(start, at.y + 5), duel.hearts[fighter], color, 1.2)

func _match_controls(rect: Rect2, tap: float) -> void:
	var x := rect.position.x
	var y := rect.position.y
	var w := rect.size.x
	var color := PINK if duel.turn == 0 else CYAN
	var status := _match_status()
	var details := _match_details()
	var status_height := 92.0 if portrait else rect.size.y
	var status_panel := Rect2(x, y, w, status_height)
	_panel(status_panel, PANEL)
	var manual_w := 118.0 if portrait else maxf(tap, 116.0)
	var manual_y := y + (status_height - tap) * 0.5
	_button("manual", Rect2(rect.end.x - manual_w - 8, manual_y, manual_w, tap), "HIDE AIM" if manual_aim else "MANUAL AIM", GOLD if manual_aim else INK, INK if manual_aim else CREAM, 17)
	var status_width := w - manual_w - 32.0
	if not portrait and manual_aim:
		status_width = w * 0.47 - 25.0
	var status_size := 24 if portrait else 26
	while status_size > 15 and _measure(status[0], status_size, DISPLAY) > status_width:
		status_size -= 1
	_label(status[0], Vector2(x + 14, y + 28.0), status_size, color, DISPLAY)
	if status.size() > 1:
		_label(status[1], Vector2(x + 14, y + (51.0 if portrait else 47.0)), 16, CREAM)
	if not details.is_empty():
		if portrait:
			for i in details.size():
				_label(details[i], Vector2(x + 14, y + (75.0 if details.size() == 1 else 70.0 + 14.0 * i)), 13, GOLD)
		elif manual_aim:
			_label("  ·  ".join(details), Vector2(x + 14, y + status_height - 8.0), 12, GOLD)
		else:
			_center("  ·  ".join(details), Vector2(x + w * 0.62, y + status_height * 0.61), 16, GOLD)
	if not manual_aim:
		return
	var pad := 11.0
	var row_x := x + pad if portrait else x + w * 0.47
	var row_y := status_panel.end.y + 8.0 if portrait else y + (status_height - tap) * 0.5
	var row_w := w - pad * 2.0 if portrait else rect.end.x - manual_w - 18.0 - row_x
	if portrait:
		_panel(Rect2(x, row_y - 1.0, w, tap + 8.0), PANEL)
	var throw_w := minf(row_w * 0.28, maxf(tap, 96.0))
	var slider_w := (row_w - throw_w - pad * 2.0) * 0.5
	_slider("angle", Rect2(row_x, row_y + 2.0, slider_w, tap), "ANGLE", duel.angle, Duel.MIN_ANGLE, Duel.MAX_ANGLE)
	_slider("power", Rect2(row_x + slider_w + pad, row_y + 2.0, slider_w, tap), "POWER", duel.power, Duel.MIN_POWER, Duel.MAX_POWER)
	_button("throw", Rect2(row_x + (slider_w + pad) * 2.0, row_y + 2.0, throw_w, tap), "THROW", GOLD if _can_aim() else LINE, INK if _can_aim() else MUTED, 23)

func _match_status() -> PackedStringArray:
	if _can_aim():
		if arena.holding and not arena.pull.is_zero_approx():
			return PackedStringArray(["RELEASE TO THROW", "%s°  ·  %s%% POWER" % [roundi(duel.angle), roundi(duel.power)]])
		if pull_notice_time > 0.0:
			return PackedStringArray([pull_notice, "Drag anywhere to aim."])
		if pass_pending:
			return PackedStringArray(["PASS TO " + duel.fighter_name(duel.turn), "Pull back and down to aim."])
		if not learned_pull[duel.turn] and not manual_aim:
			return PackedStringArray(["PULL BACK & DOWN", "Drag anywhere, then release."])
		if online != null:
			return PackedStringArray(["YOUR TURN", "Drag anywhere to aim."])
		return PackedStringArray([duel.fighter_name(duel.turn) + "’S TURN", "Drag anywhere to aim."])
	var detail := duel.message
	var primary := ""
	match duel.phase:
		"aim":
			if online != null:
				primary = "SYNCING TURN…" if duel.turn == online.side else duel.fighter_name(duel.turn) + "'S TURN"
			else:
				primary = "CPU IS AIMING…"
		"flight": primary = "BANANA IN FLIGHT"
		"settle":
			primary = "GORILLA FALLING…" if duel.is_falling(0) or duel.is_falling(1) else "NEXT TURN…"
		"round", "match": primary = detail
	if duel.phase == "settle" and not detail.is_empty() and primary == "NEXT TURN…":
		return PackedStringArray([detail, primary])
	return PackedStringArray([primary, detail if detail != primary else ""])

func _match_details() -> PackedStringArray:
	var details := PackedStringArray()
	if _can_aim() and duel.needs_breach():
		details.append("HIT THE CRACK AGAIN" if duel.breach_stage == 1 else "HIT THE SEAM TWICE")
	var upgrades := PackedStringArray()
	if duel.has_upgrade(duel.turn, Duel.Upgrade.MEGA):
		upgrades.append("MEGA")
	if duel.has_upgrade(duel.turn, Duel.Upgrade.CLUSTER):
		upgrades.append("CLUSTER")
	if not upgrades.is_empty():
		details.append(" + ".join(upgrades) + " ACTIVE")
	return details

func _round_result(tap: float) -> void:
	var card_w := minf(battlefield.size.x - 24, 410)
	var card_h := 104.0 + tap
	var card := Rect2(battlefield.get_center() - Vector2(card_w / 2.0, card_h / 2.0), Vector2(card_w, card_h))
	_panel(card, INK)
	draw_rect(Rect2(card.position.x, card.position.y, card_w, 3), GOLD)
	var detail := ""
	if duel.solo:
		detail = "+%d POINTS  ·  SCORE %d" % [Duel.POINTS_PER_WIN, duel.solo_points()]
	elif duel.fallen_fighter >= 0:
		detail = duel.fighter_name(duel.fallen_fighter) + " FELL OFF!"
	_center(duel.message, card.position + Vector2(card_w / 2.0, 49 if not detail.is_empty() else 60), 34 if portrait else 43, GOLD, DISPLAY)
	if not detail.is_empty():
		_center(detail, card.position + Vector2(card_w / 2.0, 75), 17, CREAM)
	var next_label := "PLAY AGAIN" if duel.phase == "match" else "NEXT LEVEL"
	if online != null and not online.can_next():
		next_label = "WAITING FOR OPPONENT" if online.wants_next() else "SYNCING…"
	_button("next", Rect2(card.position.x + 16, card.end.y - tap - 15.0, card_w - 32, tap), next_label, PINK, INK, 23)

func _health_hearts(at: Vector2, hearts: int, color: Color, size: float) -> void:
	for i in Duel.MAX_HEARTS:
		var pixel := at + Vector2(i * 16 * size, 0)
		var fill := color if i < hearts else LINE
		draw_rect(Rect2(pixel + Vector2(1, 0) * size, Vector2(4, 2) * size), fill)
		draw_rect(Rect2(pixel + Vector2(7, 0) * size, Vector2(4, 2) * size), fill)
		draw_rect(Rect2(pixel + Vector2(0, 2) * size, Vector2(12, 3) * size), fill)
		draw_rect(Rect2(pixel + Vector2(2, 5) * size, Vector2(8, 2) * size), fill)
		draw_rect(Rect2(pixel + Vector2(4, 7) * size, Vector2(4, 2) * size), fill)
		if i < hearts:
			draw_rect(Rect2(pixel + Vector2(2, 2) * size, Vector2(2, 2) * size), color.lightened(0.6))

func _game_over() -> void:
	_clear_controls()
	draw_rect(Rect2(Vector2.ZERO, screen), Color(0.04, 0.02, 0.07, 0.89))
	var qualified := qualifying_rank >= 0
	var tap := _tap_height()
	var size := Vector2(minf(screen.x - 28.0, 470.0), 216.0 + tap * 4.0 if qualified else 205.0 + tap)
	var card := Rect2((screen - size) * 0.5, size)
	var center := card.get_center().x
	var y := card.position.y
	_panel(card, PANEL)
	draw_rect(Rect2(card.position, Vector2(size.x, 4.0)), PINK)
	_center("GAME OVER", Vector2(center, y + 60.0), 56, PINK, DISPLAY)
	var reason := "Pink fell off. CPU wins." if duel.fallen_fighter == 0 else "CPU wins the level."
	_center(reason, Vector2(center, y + 92.0), 22, CREAM)
	_center("SCORE %d  ·  LEVEL %d" % [duel.solo_points(), duel.round_number], Vector2(center, y + 120.0), 17, GOLD)
	if qualified:
		_initials_form(card, tap)
	else:
		_button("next", Rect2(card.position.x + 17, y + 149, size.x - 34, tap), "RETURN TO MENU", GOLD, INK, 24)
		_center("Returning to menu in %d" % ceili(game_over_remaining), Vector2(center, y + 179.0 + tap), 18, MUTED)

func _initials_form(card: Rect2, tap: float) -> void:
	var y := card.position.y
	var center := card.get_center().x
	_center("RANK %02d  ·  ENTER 3 INITIALS" % (qualifying_rank + 1), Vector2(center, y + 148.0), 16, CYAN)
	var row_y := y + 161.0
	var cell := maxf(tap, 66.0)
	var gap := 9.0
	var x0 := center - (cell * 3.0 + gap * 2.0) * 0.5
	for i in HighScores.INITIAL_COUNT:
		var x := x0 + i * (cell + gap)
		var selected := i == active_initial
		_button("initial_up:%d" % i, Rect2(x, row_y, cell, tap), "+", INK, CREAM, 24)
		_button("initial_slot:%d" % i, Rect2(x, row_y + tap + 5.0, cell, tap), String.chr(KEY_A + initials[i]),
			GOLD if selected else PANEL, INK if selected else CREAM, 34, GOLD if selected else LINE)
		_button("initial_down:%d" % i, Rect2(x, row_y + tap * 2.0 + 10.0, cell, tap), "−", INK, CREAM, 22)
	var x := card.position.x + 17.0
	var inner_width := card.size.x - 34.0
	var submit_y := row_y + tap * 3.0 + 20.0
	_button("save_score", Rect2(x, submit_y, inner_width - 100.0, tap), "SAVE SCORE", GOLD, INK, 24)
	_button("skip_score", Rect2(card.end.x - 109.0, submit_y, 92, tap), "SKIP", INK, CREAM, 20)
	if score_save_failed:
		_center("Couldn’t save the score. Try again or skip.", Vector2(center, card.end.y - 10.0), 16, PINK)

func _high_scores_panel() -> void:
	var tap := _tap_height()
	var size := Vector2(minf(screen.x - 28.0, 470.0), 375.0 + tap)
	var card := Rect2((screen - size) * 0.5, size)
	var x := card.position.x + 20.0
	var y := card.position.y
	_panel(card, PANEL)
	draw_rect(Rect2(card.position, Vector2(size.x, 4.0)), GOLD)
	_label("HIGH SCORES", Vector2(x, y + 58.0), 43, CREAM, DISPLAY)
	_button("dismiss", Rect2(card.end.x - tap - 15, y + 13, tap, tap), "×", INK, CREAM, 25)
	_label("RANK", Vector2(x, y + 86.0), 9, CYAN, PIXEL)
	_center("INITIALS", Vector2(card.get_center().x, y + 86.0), 9, CYAN, PIXEL)
	_right("POINTS", Vector2(card.end.x - 20.0, y + 86.0), 9, CYAN, PIXEL)
	draw_rect(Rect2(x, y + 94.0, card.size.x - 40.0, 1.0), LINE)
	if high_scores.entries.is_empty():
		_center("Play Solo vs CPU to set a score.", card.get_center(), 23, MUTED)
	for i in high_scores.entries.size():
		var row := high_scores.entries[i]
		var baseline := y + 118.0 + i * 24.0
		var color := GOLD if i == 0 else CREAM
		_label("%02d" % (i + 1), Vector2(x, baseline), 19, color)
		_center(row.initials, Vector2(card.get_center().x, baseline), 12, color, PIXEL)
		_right(str(row.points), Vector2(card.end.x - 20.0, baseline), 20, color)
	_button("close", Rect2(x, card.end.y - tap - 12, size.x - 40, tap), "BACK TO MENU", GOLD, INK, 22)

func _overlay() -> void:
	_clear_controls()
	draw_rect(Rect2(Vector2.ZERO, screen), Color(0.04, 0.02, 0.07, 0.86))
	if dialog == "scores":
		_high_scores_panel()
		return
	var width := minf(screen.x - 28, 505)
	var tap := _tap_height()
	if dialog in ["online_connecting", "online_lost"]:
		_connection_overlay(width, tap)
		return
	var height := 334.0 + tap if dialog == "help" else (135.0 + tap * 2.0 if dialog == "leave" else 119.0 + tap * 4.0)
	var rect := Rect2((screen - Vector2(width, height)) * 0.5, Vector2(width, height))
	_panel(rect, PANEL)
	draw_rect(Rect2(rect.position, Vector2(width, 4)), GOLD)
	var x := rect.position.x + 20
	var y := rect.position.y
	var title := "HOW TO PLAY" if dialog == "help" else ("LEAVE THIS MATCH?" if dialog == "leave" else "SETTINGS")
	_label(title, Vector2(x, y + 54), 36, CREAM, DISPLAY)
	_button("dismiss", Rect2(rect.end.x - tap - 15, y + 13, tap, tap), "×", INK, CREAM, 25)
	if dialog == "help":
		_help_line("01", "PULL BACK & RELEASE", "Pull back and down from anywhere.", x, y + 97, CYAN)
		_label("Keyboard: aim with arrows. Throw with Space.", Vector2(x + 33, y + 142), 16, MUTED)
		_help_line("02", "COLLECT UPGRADES", "×2 splits. M is Mega. C is Cluster.", x, y + 181, PINK)
		_label("Upgrades stack and last all round.", Vector2(x + 33, y + 226), 17, MUTED)
		_help_line("03", "SHAPE THE ARENA", "Blast a seam or break a roof support.", x, y + 265, GOLD)
		_label("Three hearts each. Falling off costs the level.", Vector2(x + 33, y + 310), 16, MUTED)
		var half := (width - 48.0) * 0.5
		_button("settings", Rect2(x, rect.end.y - tap - 13.0, half, tap), "SETTINGS", INK, CREAM, 20)
		_button("close", Rect2(x + half + 8.0, rect.end.y - tap - 13.0, half, tap), "GOT IT", GOLD, INK, 22)
	elif dialog == "leave":
		_label("This match’s score will be cleared.", Vector2(x, y + 99), 20, MUTED)
		_button("confirm_home", Rect2(x, y + 114, width - 40, tap), "RETURN TO MENU", PINK, INK, 22)
		_button("close", Rect2(x, y + 121 + tap, width - 40, tap), "KEEP PLAYING", GOLD, INK, 22)
	else:
		var step := tap + 8.0
		_button("sound", Rect2(x, y + 78, width - 40, tap), "SOUND    " + ("ON" if sound_enabled else "OFF"), INK, CREAM, 21)
		_button("motion", Rect2(x, y + 78 + step, width - 40, tap), "BULLET TIME    " + ("OFF" if reduced_motion else "ON"), INK, CREAM, 21)
		_button("shot_history", Rect2(x, y + 78 + step * 2.0, width - 40, tap), "LAST SHOT TRAIL    " + ("ON" if show_last_shot else "OFF"), INK, CREAM, 21)
		_button("close", Rect2(x, rect.end.y - tap - 12.0, width - 40, tap), "DONE", GOLD, INK, 22)

func _connection_overlay(width: float, tap: float) -> void:
	var connecting := dialog == "online_connecting"
	var size := Vector2(width, 158.0 + tap)
	var rect := Rect2((screen - size) * 0.5, size)
	_panel(rect, PANEL)
	draw_rect(Rect2(rect.position, Vector2(width, 4)), CYAN)
	var title := "CONNECTING…" if connecting else "CONNECTION ENDED"
	var detail := "Checking the link between players." if connecting else connection_notice
	_center(title, Vector2(rect.get_center().x, rect.position.y + 54), 33, CREAM, DISPLAY)
	draw_multiline_string(UI, rect.position + Vector2(20, 89), detail, HORIZONTAL_ALIGNMENT_CENTER, width - 40, 17, 3, MUTED)
	var action := "confirm_home" if connecting else "close"
	var label := "CANCEL" if connecting else "BACK TO MENU"
	_button(action, Rect2(rect.position.x + 20, rect.end.y - tap - 14, width - 40, tap), label, GOLD, INK, 22)

func _help_line(number: String, title: String, description: String, x: float, y: float, color: Color) -> void:
	_label(number, Vector2(x, y - 2), 10, color, PIXEL)
	_label(title, Vector2(x + 33, y), 21, CREAM, DISPLAY)
	_label(description, Vector2(x + 33, y + 24), 17, MUTED)

func _slider(key: String, rect: Rect2, title: String, value: float, lo: float, hi: float) -> void:
	sliders[key] = rect
	controls.append({"key": key, "label": title, "rect": rect, "min": lo, "max": hi, "value": value, "disabled": not _can_aim()})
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
	var hover := rect.has_point(pointer) and (dialog.is_empty() or key in ["close", "dismiss", "sound", "motion", "confirm_home"])
	var enabled := (key != "throw" or _can_aim()) and (key != "next" or online == null or online.can_next())
	if enabled:
		buttons[key] = rect
	var control := {"key": key, "label": title, "rect": rect, "disabled": not enabled}
	match key:
		"solo": control.pressed = mode == 0
		"versus": control.pressed = mode == 1
		"manual": control.pressed = manual_aim
		"sound": control.pressed = sound_enabled
		"motion": control.pressed = not reduced_motion
		"shot_history": control.pressed = show_last_shot
		"dismiss": control.label = "Close " + dialog
		_:
			if key.begins_with("difficulty"):
				control.pressed = difficulty == int(key.trim_prefix("difficulty"))
			elif key.begins_with("initial_"):
				var slot := int(key.get_slice(":", 1))
				match key.get_slice(":", 0):
					"initial_up": control.label = "Next letter for initial %d" % (slot + 1)
					"initial_slot": control.label = "Initial %d, %s" % [slot + 1, title]
					"initial_down": control.label = "Previous letter for initial %d" % (slot + 1)
	controls.append(control)
	var shade := fill.lightened(0.14) if hover and enabled else fill
	draw_rect(Rect2(rect.position + Vector2(0, 3), rect.size), Color("#0b0912"))
	draw_rect(rect, shade)
	draw_rect(rect, border, false, 1.5)
	if fill == GOLD:
		draw_rect(Rect2(rect.position, Vector2(rect.size.x, 3)), Color("#fff197"))
	_center(title, rect.get_center() + Vector2(0, font_size * 0.32), font_size, fg, DISPLAY if font_size >= 23 else UI)

func _draw_keyboard_focus() -> void:
	if OS.has_feature("web") or keyboard_focus.is_empty():
		return
	for control in controls:
		if control.key == keyboard_focus and not control.get("disabled", false):
			var rect: Rect2 = control.rect
			draw_rect(rect.grow(3.0), INK, false, 5.0)
			draw_rect(rect.grow(3.0), CYAN, false, 2.0)
			return

func _measure(line: String, font_size: int, font: Font) -> float:
	return font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x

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

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		_cancel_input()

func _input(event: InputEvent) -> void:
	if event is InputEventScreenTouch:
		if event.pressed and active_touch == -1:
			active_touch = event.index
			_press(event.position / ui_scale)
		elif not event.pressed and active_touch == event.index:
			if event.canceled:
				_cancel_input()
			else:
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
	elif event is InputEventKey and event.pressed and not (event.echo and _show_game_over()):
		if event.keycode == KEY_TAB and not OS.has_feature("web"):
			_focus_next(-1 if event.shift_pressed else 1)
			get_viewport().set_input_as_handled()
		else:
			_key(event.keycode)

func _focus_next(direction: int) -> void:
	var keys := PackedStringArray()
	for control in controls:
		if not control.get("disabled", false):
			keys.append(control.key)
	if keys.is_empty():
		return
	var current := keys.find(keyboard_focus)
	if current == -1:
		keyboard_focus = keys[0] if direction > 0 else keys[-1]
	else:
		keyboard_focus = keys[posmod(current + direction, keys.size())]

func _key(code: Key) -> void:
	if not keyboard_focus.is_empty():
		if code in [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE] and buttons.has(keyboard_focus):
			_action(keyboard_focus)
			return
		if code in [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN] and sliders.has(keyboard_focus):
			var value := duel.angle if keyboard_focus == "angle" else duel.power
			_web_set_aim(keyboard_focus, value + (1.0 if code in [KEY_UP, KEY_RIGHT] else -1.0))
			return
	if _show_game_over():
		if qualifying_rank >= 0:
			_initials_key(code)
		elif code in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER]:
			_action("confirm_home")
		return
	if code == KEY_ESCAPE:
		if drag == "sling":
			_cancel_input()
		elif dialog == "online_connecting":
			_return_to_menu()
		elif not dialog.is_empty():
			dialog = ""
		elif page == "duel":
			_action("home")
		else:
			dialog = "help"
		return
	if not dialog.is_empty() or drag == "sling":
		return
	if page == "menu" and code == KEY_ENTER:
		_action("play")
	elif page == "duel":
		if code in [KEY_SPACE, KEY_ENTER] and duel.phase in ["round", "match"] and duel.slow <= 0.0:
			_action("next")
		elif _can_aim():
			if code in [KEY_UP, KEY_DOWN, KEY_LEFT, KEY_RIGHT]:
				keyboard_aim = true
			match code:
				KEY_SPACE, KEY_ENTER: _action("throw")
				KEY_UP: duel.angle = minf(Duel.MAX_ANGLE, duel.angle + 1)
				KEY_DOWN: duel.angle = maxf(Duel.MIN_ANGLE, duel.angle - 1)
				KEY_LEFT: duel.power = maxf(Duel.MIN_POWER, duel.power - 1)
				KEY_RIGHT: duel.power = minf(Duel.MAX_POWER, duel.power + 1)

func _initials_key(code: Key) -> void:
	match code:
		KEY_ESCAPE: _action("skip_score")
		KEY_ENTER, KEY_KP_ENTER: _action("save_score")
		KEY_LEFT: active_initial = posmod(active_initial - 1, HighScores.INITIAL_COUNT)
		KEY_RIGHT: active_initial = posmod(active_initial + 1, HighScores.INITIAL_COUNT)
		KEY_UP: _change_initial(1)
		KEY_DOWN: _change_initial(-1)
		_:
			if code >= KEY_A and code <= KEY_Z:
				initials[active_initial] = code - KEY_A
				active_initial = mini(active_initial + 1, HighScores.INITIAL_COUNT - 1)

func _change_initial(step: int) -> void:
	initials[active_initial] = posmod(initials[active_initial] + step, 26)

func _save_high_score() -> void:
	if not _show_game_over() or qualifying_rank < 0:
		return
	var name := ""
	for letter in initials:
		name += String.chr(KEY_A + letter)
	if high_scores.add_score(name, duel.solo_points()) == OK:
		_action("confirm_home")
	else:
		score_save_failed = true

func _press(at: Vector2) -> void:
	pointer = at
	keyboard_focus = ""
	for key in buttons:
		if buttons[key].has_point(at):
			drag = "button:" + key
			return
	if page != "duel" or not dialog.is_empty() or not _can_aim() or not battlefield.has_area():
		return
	for key in sliders:
		if sliders[key].has_point(at):
			drag = key
			_move(at)
			return
	drag = "sling"
	drag_start = at
	stored_aim = Vector2(duel.angle, duel.power)
	arena.holding = true

func _release(at: Vector2) -> void:
	_move(at)
	if drag == "sling":
		if _can_aim() and dialog.is_empty() and not arena.pull.is_zero_approx():
			_action("throw")
		else:
			if _can_aim() and dialog.is_empty():
				var pull := _sling_delta(at)
				var facing := 1.0 if duel.turn == 0 else -1.0
				var wrong_direction := pull.x * facing > Duel.MIN_PULL * 0.5 or pull.y < -Duel.MIN_PULL * 0.5
				pull_notice = "PULL BACK & DOWN" if wrong_direction else "PULL FARTHER"
				pull_notice_time = 1.6
			_cancel_input()
		arena.pull = Vector2.ZERO
		arena.holding = false
	elif drag.begins_with("button:"):
		var key := drag.trim_prefix("button:")
		if buttons.has(key) and buttons[key].has_point(at):
			_action(key)
	drag = ""

func _cancel_input() -> void:
	if drag == "sling":
		duel.angle = stored_aim.x
		duel.power = stored_aim.y
		arena.pull = Vector2.ZERO
		arena.holding = false
	drag = ""
	active_touch = -1

func _move(at: Vector2) -> void:
	pointer = at
	if page != "duel" or not _can_aim() or not dialog.is_empty():
		return
	if drag == "sling":
		arena.pull = duel.aim_from_pull(_sling_delta(at))
	elif sliders.has(drag):
		var rect: Rect2 = sliders[drag]
		var amount := clampf((at.x - rect.position.x - 5) / (rect.size.x - 10), 0, 1)
		if drag == "angle":
			_web_set_aim("angle", lerpf(Duel.MIN_ANGLE, Duel.MAX_ANGLE, amount))
		else:
			_web_set_aim("power", lerpf(Duel.MIN_POWER, Duel.MAX_POWER, amount))

func _sling_delta(at: Vector2) -> Vector2:
	return (at - drag_start) / battlefield.size * arena.view_size / arena.camera_zoom

func _web_set_aim(key: String, value: float) -> void:
	if page != "duel" or not _can_aim() or not dialog.is_empty():
		return
	pass_pending = false
	if key == "angle":
		duel.angle = clampf(roundf(value), Duel.MIN_ANGLE, Duel.MAX_ANGLE)
	elif key == "power":
		duel.power = clampf(roundf(value), Duel.MIN_POWER, Duel.MAX_POWER)

func _can_retry() -> bool:
	return mode == 0 and retry_district >= 0 and difficulty == retry_difficulty

func _reset_match_ui() -> void:
	keyboard_aim = false
	keyboard_focus = ""
	learned_pull = [false, false]
	pull_notice_time = 0.0
	pass_pending = false
	game_over_remaining = GAME_OVER_SECONDS
	game_over_ready = false
	qualifying_rank = -1
	initials = [0, 0, 0]
	active_initial = 0
	score_save_failed = false

func _enter_arena() -> void:
	last_local_turn = duel.turn
	arena.reset_view()
	feed.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	page = "duel"
	_resize()

func _return_to_menu() -> void:
	if page == "duel" and duel.solo_lost():
		retry_district = starting_district
		retry_difficulty = duel.difficulty
	if online != null:
		online = null
		duel.local_side = -1
		online_transport.close()
	page = "menu"
	dialog = ""
	keyboard_focus = ""
	feed.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_resize()

func _start_online(is_host: bool) -> void:
	if online != null:
		return
	if page != "menu":
		online_transport.close()
		return
	dialog = "online_connecting"
	_cancel_input()
	online = OnlineMatch.new()
	online.send_packet.connect(_send_online_packet)
	online.round_started.connect(_online_round_started)
	online.failed.connect(_online_connection_ended)
	if is_host:
		starting_district = (starting_district + 1) % Duel.LAYOUTS.size()
	online.init(duel, is_host, maxi(0, starting_district))
	online.start()

func _online_round_started() -> void:
	if page != "duel" or duel.round_number == 1:
		_reset_match_ui()
	else:
		keyboard_aim = false
		keyboard_focus = ""
		pull_notice_time = 0.0
	if dialog == "online_connecting":
		dialog = ""
	_enter_arena()

func _send_online_packet(packet: Dictionary) -> void:
	if not online_transport.send_packet(packet):
		call_deferred("_online_connection_ended", "The connection to your opponent ended.")

func _receive_online_packet(packet: Dictionary) -> void:
	if online != null:
		online.receive(packet)

func _online_connection_ended(reason: String) -> void:
	if online == null:
		return
	connection_notice = reason if not reason.is_empty() and reason.length() <= 128 else "The connection to your opponent ended."
	_return_to_menu()
	dialog = "online_lost"

func _action(key: String) -> void:
	if key != "throw":
		_play("click", Vector2.ZERO)
	match key:
		"help": dialog = "help"
		"settings": dialog = "settings"
		"scores": dialog = "scores"
		"close", "dismiss":
			if dialog == "online_connecting":
				_return_to_menu()
			else:
				dialog = ""
		"sound":
			sound_enabled = not sound_enabled
			_save_settings()
		"motion":
			reduced_motion = not reduced_motion
			duel.slow_motion = not reduced_motion
			duel.slow = 0
			_save_settings()
		"shot_history":
			show_last_shot = not show_last_shot
			arena.show_last_shot = show_last_shot
			_save_settings()
		"solo": mode = 0
		"versus": mode = 1
		"online":
			if page == "menu" and online == null:
				online_transport.open_lobby()
		"manual":
			manual_aim = not manual_aim
			pass_pending = false
		"play":
			_reset_match_ui()
			starting_district = retry_district if _can_retry() else (starting_district + 1) % Duel.LAYOUTS.size()
			retry_district = -1
			duel.start(mode == 0, difficulty, starting_district)
			_enter_arena()
		"home":
			if duel.phase == "match":
				_action("confirm_home")
			else:
				dialog = "leave"
		"confirm_home": _return_to_menu()
		"throw":
			if _can_aim():
				if online != null and not online.request_throw():
					return
				keyboard_aim = false
				learned_pull[duel.turn] = true
				pass_pending = false
				pull_notice_time = 0.0
				if online == null:
					duel.throw()
		"save_score":
			_save_high_score()
		"skip_score":
			_action("confirm_home")
		"next":
			if online != null:
				online.request_next()
			elif duel.solo_lost():
				_action("confirm_home")
			elif duel.phase == "match":
				_action("play")
			elif duel.phase == "round":
				keyboard_aim = false
				keyboard_focus = ""
				pull_notice_time = 0.0
				duel.round_number += 1
				duel.new_round()
				last_local_turn = duel.turn
				pass_pending = not duel.solo
				arena.reset_view()
		_:
			if key.begins_with("difficulty"):
				difficulty = int(key.trim_prefix("difficulty"))
			elif key.begins_with("initial_"):
				active_initial = int(key.get_slice(":", 1))
				match key.get_slice(":", 0):
					"initial_up": _change_initial(1)
					"initial_down": _change_initial(-1)

func _load_settings() -> void:
	var settings := ConfigFile.new()
	if settings.load("user://atomic-settings.cfg") == OK:
		sound_enabled = settings.get_value("game", "sound", true)
		reduced_motion = settings.get_value("game", "reduced_motion", false)
		show_last_shot = settings.get_value("game", "show_last_shot", true)
	duel.slow_motion = not reduced_motion
	arena.show_last_shot = show_last_shot

func _save_settings() -> void:
	var settings := ConfigFile.new()
	settings.set_value("game", "sound", sound_enabled)
	settings.set_value("game", "reduced_motion", reduced_motion)
	settings.set_value("game", "show_last_shot", show_last_shot)
	settings.save("user://atomic-settings.cfg")

func _build_audio() -> void:
	var presets := {"click": [580.0, 0.055, 0.0, 1.3], "throw": [235.0, 0.20, 0.05, 0.53],
		"split": [470.0, 0.24, 0.0, 2.4], "upgrade": [670.0, 0.29, 0.0, 1.7],
		"boom": [207.0, 0.37, 0.35, 0.30], "mega_boom": [164.0, 0.52, 0.48, 0.22]}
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
