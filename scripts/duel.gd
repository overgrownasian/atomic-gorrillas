extends RefCounted

signal cue(name: String, at: Vector2)
signal banana_burst(at: Vector2, mega: bool)
signal roof_collapsed(cells: Array[Vector2i])

const SIZE := Vector2(1000, 456)
const TILE := 12
const STEP := 1.0 / 120.0
const GRAVITY := 425.0
const FIGHTER_HEIGHT := 73.0
const FALL_GRAVITY := 785.0
const FALL_LIMIT := SIZE.y + FIGHTER_HEIGHT * 1.25
const FOOT_OFFSETS := [-15.0, 0.0, 15.0]
const CLOSE_SHOT_RADIUS := 112.0
const CLOSE_SHOT_TIME := 0.74
const LEVELS_TO_WIN := 3
const BEST_OF_LEVELS := LEVELS_TO_WIN * 2 - 1
const POINTS_PER_WIN := 100
const MAX_HEARTS := 3
const MAX_POWER := 100.0
const MIN_POWER := 20.0
const MIN_ANGLE := 15.0
const MAX_ANGLE := 85.0
const MIN_PULL := 22.0
const COLUMNS := [8, 8, 9, 8, 8, 9, 8, 10, 9]
const SUPPORT_STEPS := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const MAX_PULL := 132.0

# Roof elevations are in tiles. Props specify column, offset, width, height, and art.
const LAYOUTS := [
	{
		"rows": [31, 29, 28, 24, 21, 26, 32, 25, 30],
		"props": [[3, 1, 5, 10, "stack"], [4, 0, 6, 6, "stack"]],
		"gates": [Vector2(300, 157), Vector2(638, 126)],
		"crates": [Vector2(505, 55), Vector2(600, 229)]
	},
	{
		"rows": [30, 24, 28, 22, 21, 23, 29, 30, 34],
		"props": [[3, 1, 6, 9, "cans"], [4, 1, 5, 4, "cans"], [5, 1, 6, 6, "cans"]],
		"gates": [Vector2(354, 104), Vector2(674, 170)],
		"crates": [Vector2(478, 57), Vector2(584, 145)]
	},
	{
		"rows": [35, 30, 26, 23, 33, 22, 30, 23, 31],
		"props": [[3, 0, 6, 9, "ice"], [5, 2, 6, 10, "ice"]],
		"gates": [Vector2(292, 165), Vector2(689, 121)],
		"crates": [Vector2(507, 87), Vector2(505, 255)]
	},
	{
		"rows": [34, 25, 23, 31, 20, 30, 26, 29, 33],
		"props": [[2, 2, 5, 5, "sign"], [4, 0, 7, 7, "sign"], [6, 1, 6, 6, "sign"]],
		"gates": [Vector2(375, 151), Vector2(638, 150)],
		"crates": [Vector2(490, 62), Vector2(562, 230)]
	}
]

var random := RandomNumberGenerator.new()
var buildings: Array[Rect2] = []
var obstacles: Array[Dictionary] = []
var terrain: Dictionary[Vector2i, bool] = {}
var foundation: Array[Vector2i] = []
var first_district := 0
var district := 0
var holes: Dictionary = {}
var players: Array[Vector2] = []
var gates: Array[Vector2] = []
var upgrades: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var score := [0, 0]
var hearts := [MAX_HEARTS, MAX_HEARTS]
var point_winner := -1
var fallen_fighter := -1
var fall_speed := [0.0, 0.0]
var loaded := ["", ""]
var turn := 0
var round_number := 1
var difficulty := 1
var solo := true
var wind := 0.0
var phase := "idle"
var countdown := 0.0
var angle := 54.0
var power := 71.0
var message := ""
var focus := Vector2.ZERO
var slow := 0.0
var slow_motion := true
var accumulator := 0.0

func start(is_solo: bool, level: int, opening_district := 0) -> void:
	random.randomize()
	solo = is_solo
	difficulty = level
	score = [0, 0]
	round_number = 1
	first_district = opening_district
	new_round()

func new_round() -> void:
	district = posmod(first_district + round_number - 1, LAYOUTS.size())
	var layout: Dictionary = LAYOUTS[district]
	buildings.clear()
	obstacles.clear()
	terrain.clear()
	foundation.clear()
	holes.clear()
	players.clear()
	gates.clear()
	upgrades.clear()
	projectiles.clear()
	loaded = ["", ""]
	hearts = [MAX_HEARTS, MAX_HEARTS]
	point_winner = -1
	fallen_fighter = -1
	fall_speed = [0.0, 0.0]
	accumulator = 0.0
	slow = 0.0
	message = ""
	wind = float(random.randi_range(-38, 38))
	var x := 2 * TILE
	for i in COLUMNS.size():
		var y: int = layout.rows[i] * TILE
		if i == 1 or i == 7:
			players.append(Vector2(x + float(COLUMNS[i] * TILE) / 2.0, y))
		var roof := Rect2(x, y, COLUMNS[i] * TILE - TILE, SIZE.y - y + TILE)
		buildings.append(roof)
		_add_terrain(roof)
		x += COLUMNS[i] * TILE
	for prop in layout.props:
		var roof := buildings[prop[0]]
		var box := Rect2(roof.position + Vector2(prop[1], -prop[3]) * TILE, Vector2(prop[2], prop[3]) * TILE)
		obstacles.append({"box": box, "style": prop[4]})
		_add_terrain(box)
	gates.assign(layout.gates)
	upgrades.assign([
		{"at": layout.crates[0], "kind": "MEGA"},
		{"at": layout.crates[1], "kind": "CLUSTER"}
	])
	turn = (round_number - 1) % 2
	angle = 54.0
	power = 71.0
	begin_turn()

func begin_turn() -> void:
	phase = "aim"
	countdown = 0.85 if is_cpu() else 0.0

func is_cpu() -> bool:
	return solo and turn == 1

func can_aim() -> bool:
	return phase == "aim" and not is_cpu()

func solo_lost() -> bool:
	return solo and phase == "match" and point_winner == 1

func solo_points() -> int:
	return score[0] * POINTS_PER_WIN if solo else 0

func player_center(i: int) -> Vector2:
	return players[i] - Vector2(0, 32)

func muzzle() -> Vector2:
	return players[turn] + Vector2(26 if turn == 0 else -26, -48)

# Convert the pointer's pull away from the launcher into a shot in the opposite direction.
func aim_from_pull(pull: Vector2) -> Vector2:
	var facing := 1.0 if turn == 0 else -1.0
	if pull.x * facing > MIN_PULL * 0.5 or pull.y < -MIN_PULL * 0.5:
		return Vector2.ZERO
	var back := Vector2(maxf(0.0, -pull.x * facing), maxf(0.0, pull.y))
	if back.length() < MIN_PULL:
		return Vector2.ZERO
	angle = clampf(rad_to_deg(back.angle()), MIN_ANGLE, MAX_ANGLE)
	var tension := minf(back.length(), MAX_PULL)
	power = lerpf(MIN_POWER, MAX_POWER, inverse_lerp(MIN_PULL, MAX_PULL, tension))
	return Vector2.from_angle(deg_to_rad(angle)) * Vector2(-facing, 1.0) * tension

func velocity(degrees: float, force: float) -> Vector2:
	var radians := deg_to_rad(degrees)
	var speed := 65.0 + force * 5.4
	return Vector2(cos(radians) * speed * (1.0 if turn == 0 else -1.0), -sin(radians) * speed)

func trajectory(degrees: float, force: float, seconds: float) -> Vector2:
	return muzzle() + velocity(degrees, force) * seconds + Vector2(wind, GRAVITY) * (seconds * seconds * 0.5)

func _add_terrain(box: Rect2) -> void:
	var bottom := int(box.end.y / TILE)
	for y in range(int(box.position.y / TILE), bottom):
		for x in range(int(box.position.x / TILE), int(box.end.x / TILE)):
			var cell := Vector2i(x, y)
			terrain[cell] = true
			if y == int(SIZE.y / TILE):
				foundation.append(cell)

func _solid(at: Vector2) -> bool:
	var cell := Vector2i(floori(at.x / TILE), floori(at.y / TILE))
	return terrain.has(cell) and not holes.has(cell)

func _has_footing(at: Vector2) -> bool:
	for offset in FOOT_OFFSETS:
		if _solid(at + Vector2(offset, 0.5)):
			return true
	return false

func is_falling(fighter: int) -> bool:
	var feet := players[fighter]
	return feet.y < FALL_LIMIT and (fall_speed[fighter] > 0.0 or not _has_footing(feet))

func crater(at: Vector2, radius: float) -> void:
	for y in range(floori((at.y - radius) / TILE), ceili((at.y + radius) / TILE) + 1):
		for x in range(floori((at.x - radius) / TILE), ceili((at.x + radius) / TILE) + 1):
			if at.distance_to(Vector2(x + 0.5, y + 0.5) * TILE) < radius:
				holes[Vector2i(x, y)] = true

# Roof props and masonry share supports, so a blast under a prop can topple it.
func _collapse_roofs() -> void:
	var supported: Dictionary[Vector2i, bool] = {}
	var frontier: Array[Vector2i] = []
	for cell in foundation:
		if not holes.has(cell):
			supported[cell] = true
			frontier.append(cell)
	while not frontier.is_empty():
		var cell: Vector2i = frontier.pop_back()
		for direction in SUPPORT_STEPS:
			var next: Vector2i = cell + direction
			if terrain.has(next) and not supported.has(next) and not holes.has(next):
				supported[next] = true
				frontier.append(next)
	var rubble: Array[Vector2i] = []
	for cell in terrain:
		if not supported.has(cell) and not holes.has(cell):
			holes[cell] = true
			rubble.append(cell)
	if not rubble.is_empty():
		roof_collapsed.emit(rubble)

func throw() -> void:
	if phase != "aim":
		return
	var kind: String = loaded[turn]
	loaded[turn] = ""
	phase = "flight"
	countdown = 0.0
	slow = 0.0
	var offsets := [0.0]
	if kind == "CLUSTER":
		offsets = [-7.0, 0.0, 7.0]
	for offset in offsets:
		projectiles.append(_banana(muzzle(), velocity(angle + offset, power), 0, kind == "MEGA"))
	cue.emit("throw", muzzle())

func _banana(at: Vector2, speed: Vector2, used: int, mega: bool) -> Dictionary:
	return {"at": at, "speed": speed, "gates": used, "mega": mega,
		"age": 0.0, "trail": PackedVector2Array([at]), "close": false}

# Derive launch candidates from flight times and favor arcs with clearance.
func clear_aim(target: Vector2) -> Vector2:
	var launch := muzzle()
	var best_cost := INF
	var best := Vector2.ZERO
	for sample in range(26, 87):
		var duration := float(sample) * 0.044
		var v := (target - launch) / duration - Vector2(wind, GRAVITY) * (0.5 * duration)
		var degrees := rad_to_deg(atan2(-v.y, absf(v.x)))
		var force := (v.length() - 65.0) / 5.4
		if degrees < MIN_ANGLE or degrees > MAX_ANGLE or force < MIN_POWER or force > MAX_POWER:
			continue
		var cost := absf(degrees - 55.0)
		var samples := ceili(duration / (STEP * 2.0))
		for tick in range(1, samples):
			var t := duration * tick / samples
			var at := launch + v * t + Vector2(wind, GRAVITY) * (0.5 * t * t)
			if _solid(at):
				cost = INF
				break
			if _solid(at + Vector2(0, 18)):
				cost += 0.4
		if cost < best_cost:
			best_cost = cost
			best = Vector2(degrees, force)
	return best

func cpu_aim() -> void:
	var aim := clear_aim(player_center(0))
	if aim == Vector2.ZERO:
		aim = Vector2(55.0, 95.0)
	var angle_error: float = [14.0, 5.0, 1.6][difficulty]
	var power_error: float = [15.0, 6.0, 1.9][difficulty]
	angle = clampf(aim.x + random.randfn(0, angle_error), MIN_ANGLE, MAX_ANGLE)
	power = clampf(aim.y + random.randfn(0, power_error), MIN_POWER, MAX_POWER)
	throw()

func advance(delta: float) -> void:
	slow = maxf(0, slow - delta)
	if phase == "aim":
		if is_cpu():
			countdown -= delta
			if countdown <= 0.0:
				cpu_aim()
		return
	if phase == "idle":
		return
	accumulator += delta * (0.30 if slow > 0.0 else 1.0)
	while accumulator >= STEP:
		accumulator -= STEP
		if phase == "flight":
			_step()
		_step_fighters()
	if phase == "settle" and slow <= 0.0 and not is_falling(0) and not is_falling(1):
		countdown -= delta
		if countdown <= 0.0:
			turn = 1 - turn
			message = ""
			begin_turn()

func _step_fighters() -> void:
	for i in players.size():
		if not is_falling(i):
			continue
		var feet := players[i]
		var next_y: float = feet.y + fall_speed[i] * STEP + 0.5 * FALL_GRAVITY * STEP * STEP
		fall_speed[i] += FALL_GRAVITY * STEP
		# Check every crossed tile surface so a fast fall still lands on thin cover.
		for row in range(ceili(feet.y / TILE), floori(next_y / TILE) + 1):
			var surface := float(row * TILE)
			if _has_footing(Vector2(feet.x, surface)):
				next_y = surface
				fall_speed[i] = 0.0
				break
		players[i].y = next_y
		if next_y >= FALL_LIMIT and point_winner == -1:
			hearts[i] = 0
			fallen_fighter = i
			_finish_level(1 - i)

func _step() -> void:
	var next: Array[Dictionary] = []
	var closest := CLOSE_SHOT_RADIUS
	for banana in projectiles:
		var at: Vector2 = banana.at
		var acceleration := Vector2(wind, GRAVITY)
		at += banana.speed * STEP + acceleration * (0.5 * STEP * STEP)
		banana.at = at
		banana.speed += acceleration * STEP
		banana.age += STEP

		if at.x < -50 or at.x > SIZE.x + 50 or at.y > SIZE.y + 25 or banana.age > 8.0:
			continue
		if slow_motion:
			closest = _track_close_shot(banana, closest)

		var hit := -1
		var radius := 83.0 if banana.mega else 35.0
		for i in players.size():
			if banana.age > 0.26 and player_center(i).distance_to(at) < 33.0:
				hit = i
				break
		if hit != -1 or _solid(at) or (at.y >= SIZE.y - 4.0 and at.x >= 0 and at.x < SIZE.x):
			crater(at, radius)
			_collapse_roofs()
			banana_burst.emit(at, banana.mega)
			cue.emit("mega_boom" if banana.mega else "boom", at)
			for i in players.size():
				if hit == -1 and player_center(i).distance_to(at) < radius + 12:
					hit = i
			if hit != -1 and _record_hit(hit):
				return
			continue

		for i in range(upgrades.size() - 1, -1, -1):
			if at.distance_to(upgrades[i].at) < 27.0:
				loaded[turn] = upgrades[i].kind
				message = loaded[turn] + " LOADED!"
				upgrades.remove_at(i)
				cue.emit("upgrade", at)

		for i in gates.size():
			var gate := gates[i]
			if (int(banana.gates) & (1 << i)) == 0 and absf(at.x - gate.x) < 12 and absf(at.y - gate.y) < 44:
				banana.gates = int(banana.gates) | (1 << i)
				if next.size() + projectiles.size() < 12:
					var spread: Vector2 = banana.speed.rotated(0.15 if banana.speed.x > 0 else -0.15)
					next.append(_banana(at, spread, banana.gates, banana.mega))
					message = "BANANA ×2!"
					cue.emit("split", at)

		if int(banana.age / STEP) % 5 == 0:
			var trail: PackedVector2Array = banana.trail
			trail.append(at)
			if trail.size() > 16:
				trail.remove_at(0)
			banana.trail = trail
		next.append(banana)
	projectiles = next
	if projectiles.is_empty():
		phase = "settle"
		countdown = 0.65

func _track_close_shot(banana: Dictionary, closest: float) -> float:
	# A spent slow-motion cue for this banana should not block another approaching shot.
	if banana.close and slow <= 0.0:
		return closest
	var at: Vector2 = banana.at
	for i in players.size():
		if i == turn and banana.age <= 0.26:
			continue
		var toward := player_center(i) - at
		var distance := toward.length()
		var relative_speed: Vector2 = banana.speed - Vector2(0, fall_speed[i])
		if distance >= closest or toward.dot(relative_speed) <= 0.0:
			continue
		closest = distance
		focus = at + toward * 0.57
		if not banana.close:
			slow = CLOSE_SHOT_TIME
			banana.close = true
	return closest

func _record_hit(victim: int) -> bool:
	hearts[victim] -= 1
	if hearts[victim] > 0:
		message = "%s HIT! %d LEFT" % [fighter_name(victim), hearts[victim]]
		return false
	_finish_level(1 - victim)
	return true

func _finish_level(winner: int) -> void:
	point_winner = winner
	score[winner] += 1
	var match_ended: bool = winner == 1 if solo else score[winner] >= LEVELS_TO_WIN
	phase = "match" if match_ended else "round"
	message = fighter_name(winner) + (" WINS!" if phase == "match" else " WINS THE LEVEL!")
	projectiles.clear()

func fighter_name(fighter: int) -> String:
	if fighter == 0:
		return "PINK"
	return "CPU" if solo else "CYAN"
