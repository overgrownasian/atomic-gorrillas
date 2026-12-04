extends Node2D

const Duel = preload("res://scripts/duel.gd")
const Arena = preload("res://scripts/arena.gd")
const HighScores = preload("res://scripts/high_scores.gd")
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
var feed := SubViewport.new()
var screen := Vector2(1200, 820)
var ui_scale := 1.0
var portrait := false
var manual_aim := false
var keyboard_aim := false
var stored_aim := Vector2.ZERO
var starting_district := -1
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
	high_scores.load_scores()
	_build_audio()
	get_viewport().size_changed.connect(_resize)
	_resize()

func _resize() -> void:
	var viewport_size := get_viewport_rect().size
	_cancel_input()
	portrait = viewport_size.x < viewport_size.y
	var min_size := Vector2(1040, 510) if page == "duel" else Vector2(1100, 630)
	if portrait:
		min_size = Vector2(420, 570 if page == "duel" else 705)
	ui_scale = maxf(0.1, minf(viewport_size.x / min_size.x, viewport_size.y / min_size.y))
	screen = viewport_size / ui_scale
	arena.view_size = Vector2(Duel.SIZE.x, clampf(screen.y + 120.0, 820.0, 1000.0)) if portrait else Duel.SIZE
	feed.size = Vector2i(arena.view_size)
	arena.queue_redraw()
	queue_redraw()

func _process(delta: float) -> void:
	arena.paused = not dialog.is_empty() or page != "duel"
	if not arena.paused:
		duel.advance(minf(delta, 0.05))
	if _show_game_over():
		if not game_over_ready:
			qualifying_rank = high_scores.qualifying_rank(duel.solo_points())
			game_over_ready = true
		if qualifying_rank < 0:
			game_over_remaining = maxf(0.0, game_over_remaining - minf(delta, 0.05))
			if game_over_remaining <= 0.0:
				_action("confirm_home")
	arena.show_guide = (not arena.pull.is_zero_approx() if arena.holding else manual_aim or keyboard_aim)
	queue_redraw()

func _draw() -> void:
	buttons.clear()
	sliders.clear()
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * ui_scale)
	var width := minf(screen.x - 28, 440.0 if portrait else 1220.0)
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

func _show_game_over() -> bool:
	return page == "duel" and duel.solo_lost() and duel.slow <= 0.0

func _header(left: float, width: float) -> void:
	var top := 19.0
	draw_rect(Rect2(left, top, 40, 39), GOLD)
	_atom(Vector2(left + 20, top + 19.5), 15.0, INK, 2.0)
	_label("ATOMIC GORILLAS", Vector2(left + 51, top + 23), 24 if portrait else 27, CREAM, DISPLAY)
	_label("OVERGROWNASIAN STUDIOS", Vector2(left + 52, top + 37), 7, MUTED, PIXEL)
	var right := left + width
	var header_button := 72.0 if portrait else 102.0
	_button("help", Rect2(right - header_button * 2 - 8, top, header_button, 43), "HOW TO", PANEL, CREAM, 18)
	_button("settings", Rect2(right - header_button, top, header_button, 43), "SETTINGS", PANEL, CREAM, 18)
	draw_rect(Rect2(left, top + 51, width, 1), LINE)

func _menu(left: float, width: float) -> void:
	var y := 86.0
	if portrait:
		var compact_hero := Rect2(left, y, width, clampf(screen.y * 0.30, 210.0, 307.0))
		_hero(compact_hero)
		var card := Rect2(left, compact_hero.end.y + 11.0, width, 321.0)
		_menu_card(card)
		_feature_strip(left, width, card.end.y + 11.0)
		return
	var height := clampf(screen.y - 187.0, 410.0, 550.0)
	var card_width := clampf(width * 0.34, 333.0, 416.0)
	var hero := Rect2(left, y, width - card_width - 16, height)
	_hero(hero)
	_menu_card(Rect2(hero.end.x + 16, y, card_width, height))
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
	_label("Pick your fight", Vector2(x, y + (46 if portrait else 65)), 39 if portrait else 46, CREAM, DISPLAY)
	var toggle_y := y + (60.0 if portrait else 96.0)
	var toggle_height := 45.0 if portrait else 54.0
	var half := (w - 8) * 0.5
	_button("solo", Rect2(x, toggle_y, half, toggle_height), "SOLO VS CPU", GOLD if mode == 0 else INK, INK if mode == 0 else CREAM, 18)
	_button("versus", Rect2(x + half + 8, toggle_y, half, toggle_height), "LOCAL VS", GOLD if mode == 1 else INK, INK if mode == 1 else CREAM, 18)
	var label_y := y + (130 if portrait else 190)
	if mode == 0:
		_label("CPU DIFFICULTY", Vector2(x, label_y), 9, MUTED, PIXEL)
		var third := (w - 12) / 3.0
		for i in DIFFICULTIES.size():
			var selected := i == difficulty
			_button("difficulty%d" % i, Rect2(x + i * (third + 6), label_y + 11, third, toggle_height), DIFFICULTIES[i].to_upper(), Color("#3c214a") if selected else INK, PINK if selected else CREAM, 17, PINK if selected else LINE)
		_label(DESCRIPTIONS[difficulty], Vector2(x, label_y + (73 if portrait else 88)), 16, MUTED)
	else:
		_label("PASS AND PLAY", Vector2(x, label_y), 9, CYAN, PIXEL)
		_label("Two players share this screen.", Vector2(x, label_y + 32), 22, CREAM)
		_label("Best of %d levels. First to %d wins." % [Duel.BEST_OF_LEVELS, Duel.LEVELS_TO_WIN],
			Vector2(x, label_y + 57), 16, MUTED)
	var launch_h := 51.0 if portrait else 64.0
	var launch_y := rect.end.y - launch_h - 57.0
	_launch_button(Rect2(x, launch_y, w, launch_h))
	_button("scores", Rect2(x, launch_y + launch_h + 8.0, w, 40.0), "HIGH SCORES", INK, CREAM, 19)

func _launch_button(rect: Rect2) -> void:
	buttons["play"] = rect
	var at := rect.position
	var end := rect.end
	var shape := PackedVector2Array([at, Vector2(end.x - 18, at.y), Vector2(end.x, at.y + 18), end, Vector2(at.x + 18, end.y), Vector2(at.x, end.y - 18)])
	draw_set_transform(Vector2(0, 4) * ui_scale, 0.0, Vector2.ONE * ui_scale)
	draw_colored_polygon(shape, Color("#76562c"))
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE * ui_scale)
	draw_colored_polygon(shape, GOLD.lightened(0.16) if rect.has_point(pointer) else GOLD)
	_center("Enter the arena", rect.get_center() + Vector2(0, 11), 35, INK, DISPLAY)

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
	var base_controls := 83.0 if portrait else 54.0
	var controls_height := base_controls + (74.0 if manual_aim else 0.0)
	var battle_scale := minf(width / arena.view_size.x, (screen.y - 79.0 - controls_height) / arena.view_size.y)
	var battle_size := arena.view_size * battle_scale
	var center_x := left + width / 2.0
	var y := maxf(12.0, (screen.y - battle_size.y - 63.0 - controls_height) * 0.5)
	if portrait:
		y = minf(y, 125.0)
	battlefield = Rect2(Vector2(center_x - battle_size.x / 2.0, y + 56.0), battle_size)
	var x := battlefield.position.x
	var right := battlefield.end.x
	var nav_width := 56.0 if portrait else 76.0
	var rival := "CPU" if duel.solo else "CYAN"
	var wind_arrow := ">" if duel.wind >= 0.0 else "<"

	_panel(Rect2(x, y, battle_size.x, 48), PANEL)
	_button("home", Rect2(x, y, nav_width, 48), "MENU", PANEL, CREAM, 18)
	var score_inset := 8.0 if portrait else 15.0
	var score_size := 21 if portrait else 27
	var pink_at := Vector2(x + nav_width + score_inset, y + 25)
	var rival_at := Vector2(right - nav_width - score_inset, y + 25)
	var pink_score: int = duel.solo_points() if duel.solo else duel.score[0]
	_label("PINK  %d" % pink_score, pink_at, score_size, PINK, DISPLAY)
	_health_hearts(pink_at + Vector2(0, 7), duel.hearts[0], PINK)
	_center(Arena.DISTRICTS[duel.district][0], Vector2(center_x, y + 21), 20 if portrait else 23, CREAM, DISPLAY)
	var level_label := "L%02d" % duel.round_number
	if not duel.solo:
		level_label += "/%d" % Duel.BEST_OF_LEVELS
	_center("%s   WIND %s %02d" % [level_label, wind_arrow, absi(int(duel.wind))], Vector2(center_x, y + 38), 7 if portrait else 9, GOLD, PIXEL)
	_right(rival if duel.solo else "%d  %s" % [duel.score[1], rival], rival_at, score_size, CYAN, DISPLAY)
	_health_hearts(rival_at + Vector2(-44, 7), duel.hearts[1], CYAN)
	_button("help", Rect2(right - nav_width, y, nav_width, 48), "HELP", PANEL, CREAM, 18)

	draw_texture_rect(feed.get_texture(), battlefield, false)
	draw_rect(battlefield, LINE, false, 2)
	var status_y := battlefield.end.y + 7.0
	_panel(Rect2(x, status_y, battle_size.x, controls_height), PANEL)
	var status := duel.message
	if status.is_empty():
		match duel.phase:
			"aim":
				status = "CPU IS AIMING…" if duel.is_cpu() else ("PINK'S TURN" if duel.turn == 0 else "CYAN'S TURN")
			"flight": status = "BANANA IN FLIGHT"
			"settle":
				status = "GORILLA FALLING…" if duel.is_falling(0) or duel.is_falling(1) else "NEXT TURN…"
	var upgrades := PackedStringArray()
	if duel.has_upgrade(duel.turn, Duel.Upgrade.MEGA):
		upgrades.append("MEGA")
	if duel.has_upgrade(duel.turn, Duel.Upgrade.CLUSTER):
		upgrades.append("CLUSTER")
	var show_upgrades := not upgrades.is_empty() and (upgrades.size() > 1 or not status.ends_with("ACTIVE!"))
	var status_baseline := status_y + (26.0 if show_upgrades else 33.0)
	_label(status, Vector2(x + 13, status_baseline), 24, PINK if duel.turn == 0 else CYAN, DISPLAY)
	if duel.can_aim():
		var hint := "RELEASE TO THROW" if not arena.pull.is_zero_approx() else "DRAG ANYWHERE TO AIM"
		if arena.pull.is_zero_approx() and duel.needs_breach():
			hint = "BLAST THROUGH THE WALL"
		_center(hint, Vector2(center_x, status_y + (68.0 if portrait else 33.0)), 22, GOLD, DISPLAY)
	if show_upgrades:
		_label(" + ".join(upgrades) + " ACTIVE", Vector2(x + 13, status_y + 43), 8, GOLD, PIXEL)
	_button("manual", Rect2(right - 112, status_y + 5, 105, 44), "HIDE AIM" if manual_aim else "MANUAL AIM", GOLD if manual_aim else INK, INK if manual_aim else CREAM, 17)
	if manual_aim:
		var cell := (battle_size.x - 68.0) / 3.0
		var slider_y := status_y + base_controls + 6.0
		_slider("angle", Rect2(x + 14, slider_y, cell, 58), "ANGLE", duel.angle, Duel.MIN_ANGLE, Duel.MAX_ANGLE)
		_slider("power", Rect2(x + 34 + cell, slider_y, cell, 58), "POWER", duel.power, Duel.MIN_POWER, Duel.MAX_POWER)
		_button("throw", Rect2(x + 54 + cell * 2, slider_y, cell, 58), "THROW", GOLD if duel.can_aim() else LINE, INK if duel.can_aim() else MUTED, 24)

	if duel.phase in ["round", "match"] and duel.slow <= 0.0 and not duel.solo_lost():
		var card_w := minf(battlefield.size.x - 24, 410)
		var card := Rect2(battlefield.get_center() - Vector2(card_w / 2.0, 71), Vector2(card_w, 142))
		_panel(card, INK)
		draw_rect(Rect2(card.position.x, card.position.y, card_w, 3), GOLD)
		var detail := ""
		if duel.solo:
			detail = "+%d POINTS   SCORE %d" % [Duel.POINTS_PER_WIN, duel.solo_points()]
		elif duel.fallen_fighter >= 0:
			detail = duel.fighter_name(duel.fallen_fighter) + " FELL OFF!"
		_center(duel.message, card.position + Vector2(card_w / 2.0, 49 if not detail.is_empty() else 57), 34 if portrait else 43, GOLD, DISPLAY)
		if not detail.is_empty():
			_center(detail, card.position + Vector2(card_w / 2.0, 72), 17, CREAM)
		_button("next", Rect2(card.position.x + 16, card.end.y - 61, card_w - 32, 46), "PLAY AGAIN" if duel.phase == "match" else "NEXT LEVEL", PINK, INK, 23)

func _health_hearts(at: Vector2, hearts: int, color: Color) -> void:
	for i in Duel.MAX_HEARTS:
		var pixel := at + Vector2(i * 16, 0)
		var fill := color if i < hearts else LINE
		draw_rect(Rect2(pixel + Vector2(1, 0), Vector2(4, 2)), fill)
		draw_rect(Rect2(pixel + Vector2(7, 0), Vector2(4, 2)), fill)
		draw_rect(Rect2(pixel + Vector2(0, 2), Vector2(12, 3)), fill)
		draw_rect(Rect2(pixel + Vector2(2, 5), Vector2(8, 2)), fill)
		draw_rect(Rect2(pixel + Vector2(4, 7), Vector2(4, 2)), fill)
		if i < hearts:
			draw_rect(Rect2(pixel + Vector2(2, 2), Vector2(2, 2)), color.lightened(0.6))

func _game_over() -> void:
	buttons.clear()
	sliders.clear()
	draw_rect(Rect2(Vector2.ZERO, screen), Color(0.04, 0.02, 0.07, 0.89))
	var qualified := qualifying_rank >= 0
	var size := Vector2(minf(screen.x - 28.0, 470.0), 398.0 if qualified else 252.0)
	var card := Rect2((screen - size) * 0.5, size)
	var center := card.get_center().x
	var y := card.position.y
	_panel(card, PANEL)
	draw_rect(Rect2(card.position, Vector2(size.x, 4.0)), PINK)
	_center("GAME OVER", Vector2(center, y + 69.0), 63, PINK, DISPLAY)
	var reason := "Pink fell off. CPU wins." if duel.fallen_fighter == 0 else "CPU wins the level."
	_center(reason, Vector2(center, y + 102.0), 24, CREAM)
	_center("SCORE  %d" % duel.solo_points(), Vector2(center, y + 134.0), 13, GOLD, PIXEL)
	if qualified:
		_initials_form(card)
	else:
		_button("next", Rect2(card.position.x + 17, y + 159, size.x - 34, 51), "RETURN TO MENU", GOLD, INK, 24)
		_center("Returning to menu in %d" % ceili(game_over_remaining), Vector2(center, y + 236.0), 18, MUTED)

func _initials_form(card: Rect2) -> void:
	var y := card.position.y
	var center := card.get_center().x
	_center("RANK %02d   ENTER 3 INITIALS" % (qualifying_rank + 1), Vector2(center, y + 160.0), 10, CYAN, PIXEL)
	for i in HighScores.INITIAL_COUNT:
		var x := center - 110.0 + i * 76.0
		var selected := i == active_initial
		_button("initial_up:%d" % i, Rect2(x, y + 176, 68, 36), "+", INK, CREAM, 24)
		_button("initial_slot:%d" % i, Rect2(x, y + 217, 68, 52), String.chr(KEY_A + initials[i]),
			GOLD if selected else PANEL, INK if selected else CREAM, 34, GOLD if selected else LINE)
		_button("initial_down:%d" % i, Rect2(x, y + 274, 68, 36), "−", INK, CREAM, 22)
	var x := card.position.x + 17.0
	var inner_width := card.size.x - 34.0
	_button("save_score", Rect2(x, y + 328, inner_width - 100.0, 43), "SAVE SCORE", GOLD, INK, 24)
	_button("skip_score", Rect2(card.end.x - 109.0, y + 328, 92, 43), "SKIP", INK, CREAM, 20)
	if score_save_failed:
		_center("Couldn’t save the score. Try again or skip.", Vector2(center, y + 390.0), 16, PINK)

func _high_scores_panel() -> void:
	var size := Vector2(minf(screen.x - 28.0, 470.0), 416.0)
	var card := Rect2((screen - size) * 0.5, size)
	var x := card.position.x + 20.0
	var y := card.position.y
	_panel(card, PANEL)
	draw_rect(Rect2(card.position, Vector2(size.x, 4.0)), GOLD)
	_label("HIGH SCORES", Vector2(x, y + 58.0), 43, CREAM, DISPLAY)
	_button("dismiss", Rect2(card.end.x - 61, y + 17, 43, 40), "×", INK, CREAM, 25)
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
	_button("close", Rect2(x, card.end.y - 56, size.x - 40, 41), "BACK TO MENU", GOLD, INK, 22)

func _overlay() -> void:
	buttons.clear()
	sliders.clear()
	draw_rect(Rect2(Vector2.ZERO, screen), Color(0.04, 0.02, 0.07, 0.86))
	if dialog == "scores":
		_high_scores_panel()
		return
	var width := minf(screen.x - 28, 505)
	var height := 382.0 if dialog == "help" else (240.0 if dialog == "leave" else 277.0)
	var rect := Rect2((screen - Vector2(width, height)) * 0.5, Vector2(width, height))
	_panel(rect, PANEL)
	draw_rect(Rect2(rect.position, Vector2(width, 4)), GOLD)
	var x := rect.position.x + 20
	var y := rect.position.y
	var title := "HOW TO PLAY" if dialog == "help" else ("LEAVE THIS MATCH?" if dialog == "leave" else "SETTINGS")
	_label(title, Vector2(x, y + 54), 36, CREAM, DISPLAY)
	_button("dismiss", Rect2(rect.end.x - 61, y + 17, 43, 40), "×", INK, CREAM, 25)
	if dialog == "help":
		_help_line("01", "PULL BACK & RELEASE", "Drag anywhere. Pull back and down, then release.", x, y + 101, CYAN)
		_label("Keyboard: aim with the arrow keys, then press Space.", Vector2(x + 33, y + 144), 17, MUTED)
		_help_line("02", "COLLECT UPGRADES", "×2 gates split shots. M is Mega. C is Cluster.", x, y + 193, PINK)
		_label("Crate upgrades stack and last all round.", Vector2(x + 33, y + 236), 17, MUTED)
		_help_line("03", "LOB OVER COVER", "Lob over obstacles. Three hits win the level.", x, y + 262, GOLD)
		_label("Earn 100 per solo win. Local versus is best of 5.", Vector2(x + 33, y + 305), 16, MUTED)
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
		_key(event.keycode)

func _key(code: Key) -> void:
	if _show_game_over():
		if qualifying_rank >= 0:
			_initials_key(code)
		elif code in [KEY_ESCAPE, KEY_SPACE, KEY_ENTER]:
			_action("confirm_home")
		return
	if code == KEY_ESCAPE:
		if drag == "sling":
			_cancel_input()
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
		elif duel.can_aim():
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
	for key in buttons:
		if buttons[key].has_point(at):
			drag = "button:" + key
			return
	if page != "duel" or not dialog.is_empty() or not duel.can_aim() or not battlefield.has_area():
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
		if duel.can_aim() and dialog.is_empty() and not arena.pull.is_zero_approx():
			_action("throw")
		else:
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
	if page != "duel" or not duel.can_aim() or not dialog.is_empty():
		return
	if drag == "sling":
		arena.pull = duel.aim_from_pull((at - drag_start) / battlefield.size * arena.view_size / arena.camera_zoom)
	elif sliders.has(drag):
		var rect: Rect2 = sliders[drag]
		var amount := clampf((at.x - rect.position.x - 5) / (rect.size.x - 10), 0, 1)
		if drag == "angle":
			duel.angle = roundf(lerpf(Duel.MIN_ANGLE, Duel.MAX_ANGLE, amount))
		else:
			duel.power = roundf(lerpf(Duel.MIN_POWER, Duel.MAX_POWER, amount))

func _action(key: String) -> void:
	if key != "throw":
		_play("click", Vector2.ZERO)
	match key:
		"help": dialog = "help"
		"settings": dialog = "settings"
		"scores": dialog = "scores"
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
		"manual":
			manual_aim = not manual_aim
		"play":
			keyboard_aim = false
			game_over_remaining = GAME_OVER_SECONDS
			game_over_ready = false
			qualifying_rank = -1
			initials = [0, 0, 0]
			active_initial = 0
			score_save_failed = false
			starting_district = (starting_district + 1) % Duel.LAYOUTS.size()
			duel.start(mode == 0, difficulty, starting_district)
			arena.reset_view()
			feed.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			page = "duel"
			_resize()
		"home":
			if duel.phase == "match":
				_action("confirm_home")
			else:
				dialog = "leave"
		"confirm_home":
			page = "menu"
			dialog = ""
			feed.render_target_update_mode = SubViewport.UPDATE_DISABLED
			_resize()
		"throw":
			if duel.can_aim():
				keyboard_aim = false
				duel.throw()
		"save_score":
			_save_high_score()
		"skip_score":
			_action("confirm_home")
		"next":
			if duel.solo_lost():
				_action("confirm_home")
			elif duel.phase == "match":
				_action("play")
			elif duel.phase == "round":
				keyboard_aim = false
				duel.round_number += 1
				duel.new_round()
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
	duel.slow_motion = not reduced_motion

func _save_settings() -> void:
	var settings := ConfigFile.new()
	settings.set_value("game", "sound", sound_enabled)
	settings.set_value("game", "reduced_motion", reduced_motion)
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
