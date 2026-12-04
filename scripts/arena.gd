extends Node2D

const Duel = preload("res://scripts/duel.gd")
const CITY := preload("res://assets/city.webp")
const PINK_SPRITE := preload("res://assets/pink.webp")
const CYAN_SPRITE := preload("res://assets/cyan.webp")
const FONT := preload("res://assets/display.ttf")
const PIXEL := preload("res://assets/pixel.ttf")
const INK := Color("#120d1d")
const PINK := Color("#ff318e")
const CYAN := Color("#54efeb")
const GOLD := Color("#ffda45")
const CREAM := Color("#fff3dc")
const STEEL := [Color("#2b204d"), Color("#3c285c"), Color("#37284e")]

var duel: Duel
var effects: Array[Dictionary] = []
var camera_zoom := 1.0
var camera_focus := Duel.SIZE / 2.0
var time := 0.0

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	duel.cue.connect(_on_cue)

func _process(delta: float) -> void:
	time += delta
	var target_zoom := 1.26 if duel.slow > 0.0 else 1.0
	camera_zoom = lerpf(camera_zoom, target_zoom, minf(delta * 7.0, 1.0))
	var target_focus := duel.focus if duel.slow > 0.0 else Duel.SIZE / 2.0
	target_focus = target_focus.clamp(Duel.SIZE * 0.39, Duel.SIZE * 0.61)
	camera_focus = camera_focus.lerp(target_focus, minf(delta * 9.0, 1.0))
	for i in range(effects.size() - 1, -1, -1):
		effects[i].life -= delta * (0.53 if duel.slow > 0.0 else 1.0)
		if effects[i].life <= 0.0:
			effects.remove_at(i)
	queue_redraw()

func reset_view() -> void:
	effects.clear()
	camera_zoom = 1.0
	camera_focus = Duel.SIZE / 2.0

func _on_cue(event: String, at: Vector2) -> void:
	if event == "throw":
		return
	var dots := PackedVector2Array()
	for i in range(22):
		dots.append(Vector2.from_angle(randf() * TAU) * randf_range(22, 115))
	effects.append({"at": at, "life": 0.58, "name": event, "dots": dots})

func _draw() -> void:
	var offset := Duel.SIZE / 2.0 - camera_focus * camera_zoom
	offset = offset.clamp(Duel.SIZE * (1.0 - camera_zoom), Vector2.ZERO)
	draw_set_transform(offset, 0.0, Vector2.ONE * camera_zoom)
	draw_texture_rect(CITY, Rect2(Vector2.ZERO, Duel.SIZE), false, Color("#bdaaeb"))
	draw_rect(Rect2(Vector2.ZERO, Duel.SIZE), Color(0.06, 0.03, 0.16, 0.18))
	_draw_roofs()
	for i in duel.gates.size():
		_draw_gate(duel.gates[i])
	for item in duel.upgrades:
		_draw_upgrade(item.at, item.kind)
	for i in duel.players.size():
		_draw_gorilla(i)
	if not duel.players.is_empty() and duel.can_aim():
		_draw_guide()
	for banana in duel.projectiles:
		_draw_banana(banana)
	for effect in effects:
		_draw_effect(effect)
	draw_set_transform(Vector2.ZERO)
	if duel.slow > 0.0:
		draw_rect(Rect2(0, 0, Duel.SIZE.x, 7), GOLD)
		draw_rect(Rect2(0, Duel.SIZE.y - 7, Duel.SIZE.x, 7), GOLD)
		draw_rect(Rect2(392, 17, 216, 36), INK)
		_center(PIXEL, "BULLET TIME", Vector2(500, 39), 14, GOLD)

func _draw_roofs() -> void:
	for i in duel.buildings.size():
		var roof := duel.buildings[i]
		var shade: Color = STEEL[i % STEEL.size()]
		for y in range(int(roof.position.y / Duel.TILE), ceili(roof.end.y / Duel.TILE)):
			for x in range(int(roof.position.x / Duel.TILE), int(roof.end.x / Duel.TILE)):
				if duel.holes.has(Vector2i(x, y)):
					continue
				var cell := Vector2(x, y) * Duel.TILE
				var tile_color := shade
				if x == int(roof.position.x / Duel.TILE):
					tile_color = shade.lightened(0.14)
				draw_rect(Rect2(cell, Vector2.ONE * Duel.TILE), tile_color)
				if cell.y == roof.position.y:
					draw_rect(Rect2(cell, Vector2(Duel.TILE, 4)), Color("#90619b"))
					draw_rect(Rect2(cell + Vector2(0, 8), Vector2(Duel.TILE, 4)), INK)
				elif x % 2 == i % 2 and y % 2 == 0:
					var lit := (x * 37 + y * 11 + i * 7) % 9 < 2
					draw_rect(Rect2(cell + Vector2(2, 3), Vector2(8, 9)), Color("#e79670") if lit else Color("#161428"))
	for i in duel.players.size():
		var at := duel.players[i]
		draw_rect(Rect2(at + Vector2(-29, 0), Vector2(58, 4)), PINK if i == 0 else CYAN)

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

func _draw_upgrade(at: Vector2, kind: String) -> void:
	var color := GOLD if kind == "MEGA" else PINK
	var outline := PackedVector2Array([at + Vector2(0,-25), at + Vector2(25,0), at + Vector2(0,25), at + Vector2(-25,0)])
	draw_colored_polygon(outline, INK)
	draw_polyline(PackedVector2Array([outline[0], outline[1], outline[2], outline[3], outline[0]]), color, 4)
	_center(FONT, "M" if kind == "MEGA" else "C", at + Vector2(0, 8), 25, color)
	_center(PIXEL, kind, at + Vector2(0, 41), 9, CREAM)

func _draw_gorilla(i: int) -> void:
	var at := duel.players[i]
	var active := i == duel.turn and duel.phase == "aim"
	var bob := -2.0 if active and fmod(time, 0.65) > 0.4 else 0.0
	var tex := PINK_SPRITE if i == 0 else CYAN_SPRITE
	var height := 73.0
	var width := height * float(tex.get_width()) / tex.get_height()
	draw_texture_rect(tex, Rect2(at + Vector2(-width / 2.0, -height + bob), Vector2(width,height)), false)
	_center(PIXEL, "PINK" if i == 0 else ("CPU" if duel.solo else "CYAN"), at + Vector2(0,-85), 10, PINK if i == 0 else CYAN)
	if active:
		draw_colored_polygon(PackedVector2Array([at + Vector2(-7,-110), at + Vector2(7,-110), at + Vector2(0,-101)]), GOLD)

func _draw_guide() -> void:
	var count: int = [52, 27, 13][duel.difficulty] if duel.solo else 28
	for i in range(1, count):
		var at := duel.trajectory(duel.angle, duel.power, float(i) / 23.0)
		if duel._solid(at):
			break
		var side := 5.0 if i % 4 == 0 else 3.0
		var color := GOLD if i % 4 == 0 else CREAM
		color.a = 1.0 - float(i) / (float(count) + 4.0)
		draw_rect(Rect2(at.round() - Vector2.ONE * side / 2.0, Vector2.ONE * side), color)

func _draw_banana(banana: Dictionary) -> void:
	var trail: PackedVector2Array = banana.trail
	var at: Vector2 = banana.at
	var shade := PINK if banana.mega else GOLD
	for i in trail.size():
		var fade := float(i + 1) / trail.size()
		var side := 3.0 + fade * 5.0
		draw_rect(Rect2(trail[i].round(), Vector2.ONE * side), Color(shade, fade * 0.58))
	var offset := Duel.SIZE / 2.0 - camera_focus * camera_zoom
	offset = offset.clamp(Duel.SIZE * (1.0 - camera_zoom), Vector2.ZERO)
	draw_set_transform(offset + at * camera_zoom, banana.age * 8.0, Vector2.ONE * camera_zoom)
	var outline := PackedVector2Array([Vector2(-13,-5),Vector2(-9,-7),Vector2(-5,0),Vector2(1,2),Vector2(10,-1),Vector2(13,-6),Vector2(16,-4),Vector2(12,4),Vector2(5,8),Vector2(-4,8),Vector2(-11,3)])
	draw_colored_polygon(outline, shade)
	draw_polyline(outline + PackedVector2Array([outline[0]]), INK, 2)
	draw_line(Vector2(-7,1), Vector2(0,5), CREAM, 2)
	draw_set_transform(offset, 0.0, Vector2.ONE * camera_zoom)

func _draw_effect(effect: Dictionary) -> void:
	var age: float = 1.0 - effect.life / 0.58
	var at: Vector2 = effect.at
	var action: String = effect.name
	var colors := [GOLD, PINK, CREAM] if action == "boom" else [CYAN, CREAM, GOLD]
	for i in effect.dots.size():
		var shade: Color = colors[i % 3]
		var center: Vector2 = (at + effect.dots[i] * age).round()
		var side := maxf(2, 12 * (1.0 - age))
		draw_rect(Rect2(center, Vector2.ONE * side), Color(shade, 1.0 - age))
	if action == "boom":
		_center(FONT, "KRAK!", at + Vector2(0, -25 - age * 45), 36, Color(GOLD, 1.0 - age))

func _center(font: Font, line: String, at: Vector2, font_size: int, color: Color) -> void:
	var width := font.get_string_size(line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size).x
	draw_string(font, at - Vector2(width * 0.5, 0), line, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, color)
