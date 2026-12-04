extends Node2D

const Duel = preload("res://scripts/duel.gd")
const DISTRICTS := [
	["Reactor Row", preload("res://assets/reactor.webp"), Color("#a1c96c"), Color("#213d36"), Color("#c4f27a")],
	["Fallout Flats", preload("res://assets/flats.webp"), Color("#ba7762"), Color("#463039"), Color("#ffb177")],
	["Cryo Harbor", preload("res://assets/port.webp"), Color("#5c94c4"), Color("#253654"), Color("#7bd9fc")],
	["Gamma City", preload("res://assets/city.webp"), Color("#90619b"), Color("#34284f"), Color("#e79699")]
]
const PINK_SPRITE := preload("res://assets/pink.webp")
const CYAN_SPRITE := preload("res://assets/cyan.webp")
const FONT := preload("res://assets/display.ttf")
const PIXEL := preload("res://assets/pixel.ttf")
const INK := Color("#120d1d")
const PINK := Color("#ff318e")
const CYAN := Color("#54efeb")
const GOLD := Color("#ffda45")
const DRAFT := Color("#c5ff74")
const CREAM := Color("#fff3dc")
const PEEL := Color("#ffa442")
const JAM := Color("#bc316f")
const CLOUD_LIFE := 1.15
const OUTCOME_LIFE := 1.35
const DRAFT_OUTCOME_LIFE := 0.92
const TRAIL_SPACING := 12.0
const CLOSE_UP_ZOOM := 2.35
const CLOUD_SHAPE := [
	Vector2(-5, -1), Vector2(-4, -1), Vector2(-4, -3), Vector2(-2, -3),
	Vector2(-2, -4), Vector2(2, -4), Vector2(2, -3), Vector2(4, -3),
	Vector2(4, -1), Vector2(5, -1), Vector2(5, 2), Vector2(4, 2),
	Vector2(4, 3), Vector2(-4, 3), Vector2(-4, 2), Vector2(-5, 2)
]

var duel: Duel
var effects: Array[Dictionary] = []
var debris: Array[Vector3] = []
var clouds: Array[Dictionary] = []
var outcomes: Array[Dictionary] = []
var pull := Vector2.ZERO
var holding := false
var show_guide := false
var show_last_shot := true
var show_pull_hint := false
var paused := false
var view_size := Duel.SIZE
var camera_zoom := 1.0
var camera_focus := Duel.SIZE / 2.0
var time := 0.0
var launched_at := -10.0
var impact_at := -10.0
var last_paths: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]
var last_impacts: Array[Vector2] = [Vector2.INF, Vector2.INF]
var tracking_side := -1
var tracked_banana: Dictionary = {}

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	duel.cue.connect(_on_cue)
	duel.roof_collapsed.connect(_on_collapse)
	duel.banana_burst.connect(_on_burst)
	duel.shot_event.connect(_on_shot_event)

func _process(delta: float) -> void:
	if paused:
		return
	time += delta
	var closing_in := duel.slow > 0.0
	var target_zoom := CLOSE_UP_ZOOM if closing_in else 1.0
	camera_zoom = lerpf(camera_zoom, target_zoom, minf(delta * 13.0, 1.0))
	var target_focus := duel.focus if closing_in else _wide_focus()
	camera_focus = camera_focus.lerp(target_focus, minf(delta * 15.0, 1.0))
	for i in range(debris.size() - 1, -1, -1):
		if time - debris[i].z > 0.85:
			debris.remove_at(i)
	var animation_step := delta * (0.53 if duel.slow > 0.0 else 1.0)
	for i in range(clouds.size() - 1, -1, -1):
		clouds[i].age += animation_step
		if clouds[i].age >= CLOUD_LIFE:
			clouds.remove_at(i)
	for i in range(effects.size() - 1, -1, -1):
		effects[i].life -= animation_step
		if effects[i].life <= 0.0:
			effects.remove_at(i)
	for i in range(outcomes.size() - 1, -1, -1):
		outcomes[i].age += animation_step
		if outcomes[i].age >= outcomes[i].life:
			outcomes.remove_at(i)
	if tracking_side >= 0:
		_record_path_point(tracked_banana.at)
		if not duel.projectiles.has(tracked_banana):
			tracking_side = -1
			tracked_banana = {}
	queue_redraw()

func reset_view() -> void:
	effects.clear()
	clouds.clear()
	debris.clear()
	outcomes.clear()
	last_paths = [PackedVector2Array(), PackedVector2Array()]
	last_impacts = [Vector2.INF, Vector2.INF]
	tracking_side = -1
	tracked_banana = {}
	pull = Vector2.ZERO
	holding = false
	show_guide = false
	show_pull_hint = false
	launched_at = -10.0
	impact_at = -10.0
	camera_zoom = 1.0
	camera_focus = _wide_focus()

func _on_cue(event: String, at: Vector2) -> void:
	if event == "throw":
		launched_at = time
		if not duel.projectiles.is_empty():
			tracking_side = duel.turn
			tracked_banana = duel.projectiles[duel.projectiles.size() / 2]
			last_paths[tracking_side] = PackedVector2Array([at])
			last_impacts[tracking_side] = Vector2.INF
	if event in ["boom", "mega_boom"]:
		return
	var dots := PackedVector2Array()
	for i in range(22):
		dots.append(Vector2.from_angle(randf() * TAU) * randf_range(12, 53) if event == "throw" else randf_range(22, 115))
	effects.append({"at": at, "life": 0.58, "name": event, "dots": dots})

func _on_burst(at: Vector2, mega: bool) -> void:
	impact_at = time
	if tracking_side >= 0 and at.is_equal_approx(tracked_banana.at):
		_record_path_point(at, true)
		last_impacts[tracking_side] = at
	var sparkles := PackedVector2Array()
	for i in 11:
		sparkles.append(Vector2(randf_range(-112, 112), randf_range(-118, -25)))
	clouds.append({"at": at, "age": 0.0, "mega": mega, "sparkles": sparkles})

func _record_path_point(at: Vector2, final_point := false) -> void:
	var path := last_paths[tracking_side]
	if path[-1].distance_to(at) >= TRAIL_SPACING or (final_point and path[-1] != at):
		path.append(at)
		last_paths[tracking_side] = path

func _on_shot_event(kind: String, at: Vector2, count: int) -> void:
	var label: String
	var color: Color
	match kind:
		"blocked":
			label = "COVER HIT"
			color = CREAM
		"lost":
			label = "MISSED"
			color = CREAM
		"hit":
			label = "−1 HEART"
			color = GOLD if count == 0 else PINK
		"split":
			label = "×2 SPLIT"
			color = CYAN
		"draft":
			label = "LIFT!"
			color = DRAFT
		"pickup":
			label = "MEGA ACTIVE" if count == Duel.Upgrade.MEGA else "CLUSTER ACTIVE"
			color = GOLD if count == Duel.Upgrade.MEGA else PINK
		"cracked":
			label = "SEAM CRACKED"
			color = GOLD
		"breach":
			label = "BREACH OPEN"
			color = CYAN
		"support":
			label = "SUPPORT DOWN"
			color = GOLD
		_:
			return
	var lane := 0
	for outcome in outcomes:
		if kind == "draft" and outcome.kind == kind:
			return
		if outcome.at.distance_to(at) > 105.0:
			continue
		if outcome.kind == kind and kind in ["blocked", "split", "lost"]:
			return
		lane = maxi(lane, outcome.lane + 1)
	if outcomes.size() >= 7:
		outcomes.pop_front()
	var life := DRAFT_OUTCOME_LIFE if kind == "draft" else OUTCOME_LIFE
	outcomes.append({"at": at, "label": label, "color": color, "age": 0.0, "life": life, "kind": kind, "lane": lane})

func _on_collapse(cells: Array[Vector2i]) -> void:
	for cell in cells:
		debris.append(Vector3(cell.x * Duel.TILE, cell.y * Duel.TILE, time))

func _wide_focus() -> Vector2:
	return Vector2(Duel.SIZE.x * 0.5, Duel.SIZE.y - view_size.y * 0.5)

func _camera_offset() -> Vector2:
	var sky := view_size.y - Duel.SIZE.y
	var center := view_size / 2.0 - camera_focus * camera_zoom
	var lower := Vector2(view_size.x * (1.0 - camera_zoom), view_size.y - Duel.SIZE.y * camera_zoom)
	return center.clamp(lower, Vector2(0, sky * camera_zoom))

func to_view(point: Vector2) -> Vector2:
	return _camera_offset() + point * camera_zoom

func _draw() -> void:
	draw_set_transform(_camera_offset(), 0.0, Vector2.ONE * camera_zoom)
	_draw_sky()
	_draw_updraft()
	_draw_roofs()
	for prop in duel.obstacles:
		_draw_prop(prop.box, prop.style)
	_draw_breach_seam()
	_draw_debris()
	if duel.can_aim() and show_last_shot:
		_draw_last_shot()
	for i in duel.gates.size():
		_draw_gate(duel.gates[i])
	for item in duel.upgrades:
		_draw_upgrade(item.at, item.kind)
	for i in duel.players.size():
		_draw_gorilla(i)
	if not duel.players.is_empty():
		_draw_launcher()
		if duel.can_aim() and show_guide:
			_draw_guide()
		if duel.can_aim() and show_pull_hint:
			_draw_pull_hint()
	for banana in duel.projectiles:
		_draw_banana(banana)
	for effect in effects:
		_draw_effect(effect)
	for cloud in clouds:
		_draw_cloud(cloud)
	draw_set_transform(Vector2.ZERO)
	for outcome in outcomes:
		_draw_outcome(outcome)
	if duel.slow > 0.0:
		draw_rect(Rect2(0, 0, Duel.SIZE.x, 7), GOLD)
		draw_rect(Rect2(0, view_size.y - 7, Duel.SIZE.x, 7), GOLD)
		draw_rect(Rect2(392, 17, 216, 36), INK)
		_center(PIXEL, "BULLET TIME", Vector2(500, 39), 14, GOLD)

func _draw_sky() -> void:
	var backdrop: Texture2D = DISTRICTS[duel.district][1]
	var sky := view_size.y - Duel.SIZE.y
	var scene := Rect2(0, -sky, view_size.x, view_size.y)
	var art := backdrop.get_size()
	if sky > 0.0:
		var crop_width := minf(art.x, art.y * view_size.x / view_size.y)
		draw_texture_rect_region(backdrop, scene, Rect2((art.x - crop_width) * 0.58, 0, crop_width, art.y))
	else:
		draw_texture_rect(backdrop, scene, false)
	draw_rect(scene, Color(0.06, 0.03, 0.16, 0.18))

func _draw_updraft() -> void:
	var vent := duel.updraft
	if not vent.has_area():
		return
	var boost := 0.0
	for banana in duel.projectiles:
		if banana.get("in_updraft", false):
			boost = 0.2
			break
	var center := vent.get_center().x
	draw_rect(vent, Color(DRAFT, 0.085 + boost * 0.25))
	var core := vent.grow_individual(-vent.size.x * 0.20, 0.0, -vent.size.x * 0.20, 0.0)
	draw_rect(core, Color(DRAFT, 0.05 + boost * 0.2))
	var source := Vector2(center, vent.end.y - 5.0).round()
	for i in 12:
		var lane := 0.10 + fmod(i * 0.29, 0.79)
		var x := vent.position.x + vent.size.x * lane
		var speed := 153.0 + i % 4 * 34.0
		var length := 12.0 + i % 3 * 9.0
		var y := vent.end.y - fposmod(time * speed + i * 54.0, vent.size.y)
		var at := Vector2(x, y).round()
		var alpha := clampf((y - vent.position.y) / 60.0, 0.0, 1.0) * (0.48 + boost)
		var streak_top := maxf(vent.position.y, at.y - length)
		draw_rect(Rect2(at.x, streak_top, 3.0, at.y - streak_top), Color(DRAFT, alpha))
		if i % 2 == 0:
			var tip := at - Vector2(0, 6.0)
			if tip.y >= vent.position.y:
				var chevron := PackedVector2Array([tip + Vector2(-8, 7), tip, tip + Vector2(8, 7)])
				draw_polyline(chevron, Color(DRAFT, alpha + 0.10), 3.0)
	var plate := Rect2(source - Vector2(62, 29), Vector2(124, 28))
	draw_rect(plate, INK)
	draw_rect(plate, Color(DRAFT, 0.82), false, 2.0)
	_center(FONT, "UPDRAFT", source - Vector2(0, 8), 21, DRAFT)

func _in_draft_column(x: float) -> bool:
	return duel.updraft.has_area() and x >= duel.updraft.position.x and x < duel.updraft.end.x

func _draw_breach_seam() -> void:
	if duel.breach_stage >= 2 or not duel.breach_seam.has_area():
		return
	var seam := duel.breach_seam
	var at := seam.get_center().round()
	var cracked := duel.breach_stage == 1
	var color := PINK if cracked else GOLD
	var brace := seam.grow(2.0)
	draw_rect(brace, Color(INK, 0.78), true)
	draw_rect(brace, color, false, 2.0)
	var notch := PackedVector2Array([at + Vector2(-20, -8), at + Vector2(-7, 3), at + Vector2(1, -5), at + Vector2(10, 9), at + Vector2(22, -5)])
	draw_polyline(notch, color, 4.0 if cracked else 2.0)
	var sign := "CRACKED" if cracked else "WEAK SEAM"
	var plate := Rect2(Vector2(at.x - 61, seam.position.y - 25), Vector2(122, 20))
	draw_rect(plate, INK)
	_center(PIXEL, sign, plate.get_center() + Vector2(0, 4), 11, color)

func _draw_roofs() -> void:
	var edge: Color = DISTRICTS[duel.district][2]
	var masonry: Color = DISTRICTS[duel.district][3]
	var light: Color = DISTRICTS[duel.district][4]
	for i in duel.buildings.size():
		var roof := duel.buildings[i]
		var shade := masonry.lightened((i % 3) * 0.046)
		for y in range(int(roof.position.y / Duel.TILE), ceili(roof.end.y / Duel.TILE)):
			for x in range(int(roof.position.x / Duel.TILE), int(roof.end.x / Duel.TILE)):
				if duel.holes.has(Vector2i(x, y)):
					continue
				var cell := Vector2(x, y) * Duel.TILE
				var tile_color := shade
				if x == int(roof.position.x / Duel.TILE):
					tile_color = shade.lightened(0.14)
				draw_rect(Rect2(cell, Vector2.ONE * Duel.TILE), INK)
				draw_rect(Rect2(cell + Vector2(0, 1), Vector2(11, 11)), tile_color)
				if cell.y == roof.position.y:
					draw_rect(Rect2(cell, Vector2(Duel.TILE, 5)), edge)
					draw_rect(Rect2(cell, Vector2(Duel.TILE, 2)), edge.lightened(0.42))
					draw_rect(Rect2(cell + Vector2(3, 7), Vector2(3, 2)), edge.darkened(0.29))
				elif x % 2 == i % 2 and y % 2 == 0:
					var lit := (x * 37 + y * 11 + i * 7) % 9 < 2
					draw_rect(Rect2(cell + Vector2(2, 3), Vector2(8, 9)), light if lit else Color("#161428"))
	for i in duel.players.size():
		var at := duel.players[i]
		if at.y < Duel.FALL_LIMIT and not duel.is_falling(i):
			draw_rect(Rect2(at + Vector2(-29, 0), Vector2(58, 4)), PINK if i == 0 else CYAN)

func _draw_prop(box: Rect2, style: String) -> void:
	var edge: Color = DISTRICTS[duel.district][2]
	var metal := edge.darkened(0.58)
	var width := int(box.size.x / Duel.TILE)
	var height := int(box.size.y / Duel.TILE)
	var origin := Vector2i(box.position / Duel.TILE)
	for y in height:
		for x in width:
			var tile := origin + Vector2i(x, y)
			if duel.holes.has(tile):
				continue
			var at := Vector2(tile * Duel.TILE)
			draw_rect(Rect2(at, Vector2.ONE * Duel.TILE), INK)
			var fill := metal if x == 0 or x == width - 1 else edge.darkened(0.33)
			match style:
				"cans":
					fill = Color("#b44765").darkened(0.22) if x == 0 or x == width - 1 else Color("#e76b72")
					if y == 0 or y == height - 1:
						fill = PEEL
				"ice":
					if (x / 2 + y / 2) % 2 == 0:
						fill = Color("#5088ad")
				"bulkhead":
					fill = Color("#5487a1") if x == 0 or x == width - 1 else Color("#263e56")
				"sign":
					fill = Color("#6a3e77") if y == 0 or y == height - 1 else Color("#271a3e")
				"girder":
					fill = Color("#984d58") if x % 2 == y % 2 else Color("#d18454")
				"platform":
					fill = Color("#577c96") if y > 0 else Color("#90b6c1")
				"battlement":
					fill = Color("#70497a") if y > 0 else Color("#c7789f")
			draw_rect(Rect2(at + Vector2(1, 1), Vector2(11, 11)), fill)
			if y == 0:
				draw_rect(Rect2(at + Vector2(1, 1), Vector2(11, 3)), edge.lightened(0.38))
			match style:
				"stack":
					if y % 3 == 1 or y == height - 1:
						draw_rect(Rect2(at + Vector2(1, 4), Vector2(11, 4)), edge)
				"ice":
					draw_line(at + Vector2(2, 10), at + Vector2(10, 2), edge, 2)
				"bulkhead":
					if y % 7 == 2:
						draw_line(at + Vector2(1, 9), at + Vector2(8, 2), GOLD, 3)
					elif x == 0 or x == width - 1:
						draw_rect(Rect2(at + Vector2(4, 4), Vector2(3, 3)), edge)
				"cans":
					if y == 1:
						draw_rect(Rect2(at + Vector2(1, 1), Vector2(11, 3)), Color("#ffb19a"))
				"girder":
					draw_line(at + Vector2(2, 10), at + Vector2(10, 2), GOLD, 2.0)
					if y == height / 2:
						draw_rect(Rect2(at + Vector2(4, 5), Vector2(4, 3)), CREAM)
				"platform":
					if y == height - 1:
						draw_rect(Rect2(at + Vector2(1, 9), Vector2(10, 2)), Color("#40536d"))
				"battlement":
					draw_rect(Rect2(at + Vector2(3, 4), Vector2(6, 2)), Color("#efa6bd"))
	var middle := box.get_center().round()
	if not duel._solid(middle + Vector2(-12, 0)) or not duel._solid(middle + Vector2(12, 0)):
		return
	match style:
		"sign":
			_draw_banana_shape(middle, -0.43, GOLD, 1.25)
		"cans":
			for offset in [-8.0, 6.0]:
				draw_rect(Rect2(middle + Vector2(offset, -4), Vector2(3, 5)), INK)
			draw_rect(Rect2(middle + Vector2(-3, 3), Vector2(7, 3)), INK)

func _draw_debris() -> void:
	var edge: Color = DISTRICTS[duel.district][2]
	for piece in debris:
		var elapsed := time - piece.z
		var drift := fmod(piece.x, 17.0) - 8.0
		var at := (Vector2(piece.x, piece.y) + Vector2(drift * elapsed * 4.0, elapsed * elapsed * 360.0)).round()
		draw_rect(Rect2(at, Vector2(10, 10)), Color(edge, 1.0 - elapsed))
		draw_rect(Rect2(at, Vector2(10, 3)), INK)

func _draw_gate(at: Vector2) -> void:
	var outline := PackedVector2Array()
	for i in 9:
		var angle := float(i) * TAU / 8.0
		outline.append(at + Vector2(cos(angle) * 23, sin(angle) * 47))
	draw_colored_polygon(outline.slice(0, 8), Color(0.16, 0.98, 0.89, 0.15))
	draw_polyline(outline, INK, 10)
	draw_polyline(outline, CYAN, 4)
	draw_rect(Rect2(at + Vector2(-19, -11), Vector2(38, 22)), INK)
	_center(FONT, "×2", at + Vector2(0, 7), 25, CYAN)
	for direction in [-1.0, 1.0]:
		var blink := 0.76 + sin(time * 7.0) * 0.21
		draw_rect(Rect2(at + Vector2(-5, direction * 49 - 4), Vector2(10, 8)), CYAN.darkened(1.0 - blink))

func _draw_upgrade(at: Vector2, kind: int) -> void:
	var mega := kind == Duel.Upgrade.MEGA
	var color := GOLD if mega else PINK
	var outline := PackedVector2Array([at + Vector2(0,-25), at + Vector2(25,0), at + Vector2(0,25), at + Vector2(-25,0)])
	draw_colored_polygon(outline, INK)
	draw_polyline(PackedVector2Array([outline[0], outline[1], outline[2], outline[3], outline[0]]), color, 4)
	_center(FONT, "M" if mega else "C", at + Vector2(0, 8), 25, color)
	_center(PIXEL, "MEGA" if mega else "CLUSTER", at + Vector2(0, 41), 9, CREAM)

func _draw_gorilla(i: int) -> void:
	var at := duel.players[i]
	if at.y >= Duel.FALL_LIMIT:
		return
	var active := i == duel.turn and duel.phase == "aim"
	var bob := -2.0 if active and fmod(time, 0.65) > 0.4 else 0.0
	var tex := PINK_SPRITE if i == 0 else CYAN_SPRITE
	var squash := 1.0
	var recoil := 0.0
	if i == duel.turn and duel.phase == "flight":
		var spring := 1.0 - smoothstep(0.0, 0.25, time - launched_at)
		squash -= 0.19 * spring
		recoil = (-9.0 if i == 0 else 9.0) * spring
	if duel.is_falling(i):
		squash += minf(0.18, duel.fall_speed[i] / 1800.0)
	elif i == duel.point_winner:
		var cheer := maxf(0.0, 1.0 - (time - impact_at) * 0.42)
		bob -= absf(sin((time - impact_at) * 9.0)) * 24.0 * cheer
	var height := Duel.FIGHTER_HEIGHT * squash
	var width := Duel.FIGHTER_HEIGHT * float(tex.get_width()) / tex.get_height() / squash
	draw_texture_rect(tex, Rect2(at + Vector2(-width / 2.0 + recoil, -height + bob), Vector2(width, height)), false)
	_center(PIXEL, duel.fighter_name(i), at + Vector2(0,-85), 10, PINK if i == 0 else CYAN)
	if active:
		draw_colored_polygon(PackedVector2Array([at + Vector2(-7,-110), at + Vector2(7,-110), at + Vector2(0,-101)]), GOLD)

func _draw_launcher() -> void:
	if duel.is_falling(duel.turn) or duel.players[duel.turn].y >= Duel.FALL_LIMIT:
		return
	var at := duel.muzzle().round()
	var facing := 1.0 if duel.turn == 0 else -1.0
	var stem := PackedVector2Array([at + Vector2(7 * facing, 44), at + Vector2(16 * facing, 12), at + Vector2(9 * facing, -10)])
	draw_polyline(stem, INK, 13)
	draw_polyline(stem, Color("#765059"), 7)
	var base := Rect2(at + Vector2(7 * facing - 12, 41), Vector2(24, 7))
	draw_rect(base, INK)
	draw_rect(Rect2(base.position + Vector2(3, 0), Vector2(18, 3)), Color("#ac7380"))
	if duel.phase != "aim":
		return
	var pouch := (at + pull).round()
	var upper_anchor := at + Vector2(9 * facing, -10)
	var lower_anchor := at + Vector2(16 * facing, 12)
	var cable := PackedVector2Array([upper_anchor, pouch, lower_anchor])
	draw_polyline(cable, INK, 9)
	draw_polyline(cable, GOLD if duel.can_aim() else Color("#a69772"), 4)
	for anchor in [upper_anchor, lower_anchor]:
		draw_rect(Rect2(anchor - Vector2(5, 4), Vector2(10, 8)), INK)
		draw_rect(Rect2(anchor - Vector2(3, 2), Vector2(6, 4)), CYAN)
	var banana_size := 1.15 if duel.can_aim() else 0.85
	var banana_color := PINK if duel.has_upgrade(duel.turn, Duel.Upgrade.MEGA) else GOLD
	_draw_banana_shape(pouch, -0.2 * facing, banana_color, banana_size)
	if duel.can_aim() and not holding:
		var radius := 22.0 + sin(time * 6.0) * 3.0
		draw_arc(at, radius, 0.0, TAU, 16, Color(GOLD, 0.85), 2.0)

func _draw_pull_hint() -> void:
	var facing := 1.0 if duel.turn == 0 else -1.0
	var start := duel.muzzle() + Vector2(153.0 * facing, -39.0)
	var pull_direction := Vector2(-facing, 0.68).normalized()
	var slide := sin(time * 5.0) * 8.0
	start += pull_direction * slide
	var end := start + pull_direction * 110.0
	var shoulder := end - pull_direction * 29.0
	var across := pull_direction.orthogonal() * 14.0
	var arrow := PackedVector2Array([shoulder + across, end, shoulder - across])
	draw_line(start, end, INK, 15.0)
	draw_polyline(arrow, INK, 15.0)
	draw_line(start, end, GOLD, 7.0)
	draw_polyline(arrow, GOLD, 7.0)
	draw_circle(start, 10.0, INK, true)
	draw_circle(start, 5.5, CREAM, true)

func _draw_last_shot() -> void:
	var path := last_paths[duel.turn]
	var color := PINK.lightened(0.36) if duel.turn == 0 else CYAN
	for i in range(1, path.size(), 2):
		var at := path[i].round()
		draw_rect(Rect2(at - Vector2.ONE * 4.0, Vector2.ONE * 8.0), Color(INK, 0.65))
		draw_rect(Rect2(at - Vector2.ONE * 2.0, Vector2.ONE * 4.0), Color(color, 0.72))
	var impact := last_impacts[duel.turn]
	if not impact.is_finite():
		return
	var at_impact := impact.round()
	draw_arc(at_impact, 14.0, 0.0, TAU, 12, INK, 6.0)
	draw_arc(at_impact, 14.0, 0.0, TAU, 12, color, 2.0)
	for slope in [-1, 1]:
		var cross := Vector2(6, 6 * slope)
		draw_line(at_impact - cross, at_impact + cross, color, 3.0)

func _draw_guide() -> void:
	var count: int = [53, 33, 19][duel.difficulty] if duel.solo else 35
	var previous := duel.muzzle()
	for i in range(1, count * 3):
		var at := duel.trajectory(duel.angle, duel.power, i * Duel.STEP * 2.0)
		if duel._solid(at):
			var impact := (previous + at).round() * 0.5
			draw_line(impact - Vector2(5, 5), impact + Vector2(5, 5), GOLD, 2)
			draw_line(impact + Vector2(-5, 5), impact + Vector2(5, -5), GOLD, 2)
			break
		if i % 3 == 0:
			var major := i % 12 == 0
			var side := 6.0 if major else 4.0
			var lifted := _in_draft_column(at.x)
			var color := GOLD if major else CREAM
			if lifted:
				color = DRAFT
				side += 3.0
			color.a = 1.0 - float(i) / (count * 3.0 + 12.0)
			var point := at.round()
			if lifted:
				var arrow := PackedVector2Array([point + Vector2(-side, side * 0.45), point - Vector2(0, side * 0.55), point + Vector2(side, side * 0.45)])
				draw_polyline(arrow, Color(INK, color.a), 5.0)
				draw_polyline(arrow, color, 2.8)
			else:
				draw_rect(Rect2(point - Vector2.ONE * side / 2.0, Vector2.ONE * side), color)
		previous = at

func _draw_banana(banana: Dictionary) -> void:
	var trail: PackedVector2Array = banana.trail
	var at: Vector2 = banana.at
	var shade := PINK if banana.mega else GOLD
	var lifting: bool = banana.get("in_updraft", false)
	if to_view(at).y < -9.0:
		var tip := Vector2(at.x, -_camera_offset().y / camera_zoom + 9.0)
		draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-7, 10), tip + Vector2(7, 10)]), shade)
	for i in trail.size():
		var fade := float(i + 1) / trail.size()
		var side := 4.0 + fade * 4.0
		var center := trail[i].round()
		var color := DRAFT if _in_draft_column(center.x) else shade
		draw_rect(Rect2(center - Vector2.ONE * side * 0.75, Vector2.ONE * side * 1.5), Color(INK, fade * 0.57))
		draw_rect(Rect2(center - Vector2.ONE * side * 0.5, Vector2.ONE * side), Color(color, fade * 0.8))
	if lifting:
		draw_circle(at, 25.0, Color(DRAFT, 0.16), true)
		for direction in [-1, 1]:
			var edge := at + Vector2(22.0 * direction, 6.0)
			draw_line(edge, edge + Vector2(0, -19.0), DRAFT, 3.0)
	_draw_banana_shape(at, banana.age * 8.0, shade)

func _draw_banana_shape(at: Vector2, rotation: float, shade: Color, size := 1.0) -> void:
	var offset := _camera_offset()
	draw_set_transform(to_view(at), rotation, Vector2.ONE * camera_zoom * size)
	var outline := PackedVector2Array([Vector2(-13,-5),Vector2(-9,-7),Vector2(-5,0),Vector2(1,2),Vector2(10,-1),Vector2(13,-6),Vector2(16,-4),Vector2(12,4),Vector2(5,8),Vector2(-4,8),Vector2(-11,3)])
	draw_colored_polygon(outline, shade)
	draw_polyline(outline + PackedVector2Array([outline[0]]), INK, 2)
	draw_line(Vector2(-7,1), Vector2(0,5), CREAM, 2)
	draw_set_transform(offset, 0.0, Vector2.ONE * camera_zoom)

func _draw_effect(effect: Dictionary) -> void:
	var age: float = 1.0 - effect.life / 0.58
	var at: Vector2 = effect.at
	var action: String = effect.name
	var colors := [CYAN, CREAM, GOLD]
	for i in effect.dots.size():
		var shade: Color = colors[i % 3]
		var center: Vector2 = (at + effect.dots[i] * age).round()
		var side := maxf(2, (6.0 if action == "throw" else 12.0) * (1.0 - age))
		draw_rect(Rect2(center, Vector2.ONE * side), Color(shade, 1.0 - age))

func _draw_outcome(outcome: Dictionary) -> void:
	var age: float = outcome.age
	var at := to_view(outcome.at)
	var line: String = outcome.label
	var color: Color = outcome.color
	var life: float = outcome.life
	var alpha := 1.0 - smoothstep(life - 0.33, life, age)
	var size := 31
	var width := FONT.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var margin := width * 0.5 + 14.0
	var lane: int = outcome.lane
	var rise := 39.0 + lane * 33.0 + ease(minf(age * 1.5, 1.0), 0.35) * 25.0
	var low := 63.0 if duel.slow > 0.0 else 31.0
	var label_y := at.y - rise if at.y - rise >= low else low + lane * 33.0
	var baseline := Vector2(clampf(at.x, margin, view_size.x - margin), minf(label_y, view_size.y - 17.0))
	var plate := Rect2(baseline + Vector2(-margin, -25), Vector2(margin * 2.0, 31))
	draw_rect(plate, Color(INK, alpha * 0.93))
	draw_rect(Rect2(plate.position, Vector2(plate.size.x, 2)), Color(color, alpha))
	_center(FONT, line, baseline, size, Color(color, alpha))

func _draw_cloud(cloud: Dictionary) -> void:
	var progress: float = cloud.age / CLOUD_LIFE
	var at: Vector2 = cloud.at
	var size := 1.47 if cloud.mega else 1.0
	var bloom := ease(clampf(progress / 0.42, 0.0, 1.0), 0.38)
	var alpha := 1.0 - smoothstep(0.63, 1.0, progress)
	var rise := (14.0 + 64.0 * bloom) * size
	var cap := (at - Vector2(0, rise)).round()
	var core := GOLD.lerp(PEEL, smoothstep(0.17, 0.66, progress))
	var rim := PINK.lerp(JAM, smoothstep(0.25, 0.82, progress))
	var width := (1.2 + 7.1 * bloom) * size
	# Ground ring, curling stem, then the overlapping cap.
	_puff(at, width * 0.96, width * 0.23, rim, alpha * 0.84)
	for i in 4:
		var t := (i + 1.0) / 5.0
		var bend := sin(t * PI * 2.0 + progress * 5.0) * (3.0 + 5.0 * bloom)
		var center := at.lerp(cap, t) + Vector2(bend * size, 0)
		_puff(center.round(), width * (0.18 + 0.12 * t), width * 0.39, rim.lerp(PEEL, t), alpha)
	_puff(cap + Vector2(-3.3, 0.9) * width, width * 0.57, width * 0.45, rim, alpha)
	_puff(cap + Vector2(3.2, 0.5) * width, width * 0.56, width * 0.47, rim, alpha)
	_puff(cap - Vector2(0, 0.9) * width, width * 0.90, width * 0.59, core, alpha)
	for i in cloud.sparkles.size():
		var tip: Vector2 = (at + cloud.sparkles[i] * bloom * size).round()
		var fleck := 2.0 + float(i % 3)
		var paint := Color([GOLD, PINK, CREAM][i % 3], alpha * (1.0 - progress * 0.55))
		draw_rect(Rect2(tip - Vector2(fleck, 1), Vector2(fleck * 2, 2)), paint)
		draw_rect(Rect2(tip - Vector2(1, fleck), Vector2(2, fleck * 2)), paint)
	if progress > 0.16 and progress < 0.86:
		var caption_alpha := smoothstep(0.16, 0.26, progress) * (1.0 - smoothstep(0.64, 0.86, progress))
		var caption := "MEGA PEEL!" if cloud.mega else "BA-POOF!"
		var position := Vector2(clampf(cap.x, 100, Duel.SIZE.x - 100), maxf(33, cap.y - 24 - progress * 19))
		var caption_size := 36 if cloud.mega else 29
		var left := FONT.get_string_size(caption, HORIZONTAL_ALIGNMENT_LEFT, -1, caption_size).x * 0.5
		draw_string_outline(FONT, position - Vector2(left, 0), caption, HORIZONTAL_ALIGNMENT_LEFT, -1, caption_size, 5, Color(INK, caption_alpha))
		_center(FONT, caption, position, caption_size, Color(CREAM if cloud.mega else GOLD, caption_alpha))

func _puff(at: Vector2, width: float, height: float, color: Color, alpha: float) -> void:
	var pixel_scale := Vector2(maxf(width, 1.0), maxf(height, 1.0))
	var border := PackedVector2Array()
	var inside := PackedVector2Array()
	for point in CLOUD_SHAPE:
		border.append((at + point * (pixel_scale + Vector2(0.6, 0.6))).round())
		inside.append((at + point * pixel_scale).round())
	draw_colored_polygon(border, Color(INK, alpha))
	draw_colored_polygon(inside, Color(color, alpha))
	draw_rect(Rect2((at - Vector2(width * 2.65, height * 2.4)).round(), Vector2(width * 2.8, maxf(1.0, height * 0.66)).round()),
		Color(color.lightened(0.49), alpha))

func _center(font: Font, line: String, at: Vector2, font_size: int, color: Color) -> void:
	var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, at - Vector2(width * 0.5, 0), line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
