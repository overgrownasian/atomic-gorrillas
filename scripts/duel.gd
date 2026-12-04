extends RefCounted

signal cue(name: String, at: Vector2)

const SIZE := Vector2(1000, 535)
const TILE := 12
const STEP := 1.0 / 120.0
const GRAVITY := 425.0
const WIN_SCORE := 3
const MAX_POWER := 100.0
const MIN_POWER := 20.0

var random := RandomNumberGenerator.new()
var buildings: Array[Rect2] = []
var holes: Dictionary = {}
var players: Array[Vector2] = []
var gates: Array[Vector2] = []
var upgrades: Array[Dictionary] = []
var projectiles: Array[Dictionary] = []
var score := [0, 0]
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

func start(is_solo: bool, level: int) -> void:
	random.randomize()
	solo = is_solo
	difficulty = level
	score = [0, 0]
	round_number = 1
	new_round()

func new_round() -> void:
	buildings.clear()
	holes.clear()
	players.clear()
	gates.clear()
	upgrades.clear()
	projectiles.clear()
	loaded = ["", ""]
	accumulator = 0.0
	slow = 0.0
	message = ""
	wind = float(random.randi_range(-38, 38))
	var columns := [8, 8, 9, 8, 8, 9, 8, 10, 9]
	var x := 2 * TILE
	for i in columns.size():
		var y := random.randi_range(26, 31) * TILE
		if i == 1 or i == 7:
			y = random.randi_range(25, 29) * TILE
			players.append(Vector2(x + float(columns[i] * TILE) / 2.0, y))
		buildings.append(Rect2(x, y, columns[i] * TILE - TILE, SIZE.y - y + TILE))
		x += columns[i] * TILE
	gates.assign([Vector2(357, random.randi_range(140, 193)), Vector2(647, random.randi_range(140, 193))])
	upgrades.assign([
		{"at": Vector2(498, random.randi_range(78, 118)), "kind": "MEGA"},
		{"at": Vector2(509, random.randi_range(215, 257)), "kind": "CLUSTER"}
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

func player_center(i: int) -> Vector2:
	return players[i] - Vector2(0, 32)

func muzzle() -> Vector2:
	return players[turn] + Vector2(26 if turn == 0 else -26, -48)

func velocity(degrees: float, force: float) -> Vector2:
	var radians := deg_to_rad(degrees)
	var speed := 65.0 + force * 5.4
	return Vector2(cos(radians) * speed * (1.0 if turn == 0 else -1.0), -sin(radians) * speed)

func trajectory(degrees: float, force: float, seconds: float) -> Vector2:
	return muzzle() + velocity(degrees, force) * seconds + Vector2(wind, GRAVITY) * (seconds * seconds * 0.5)

func _solid(at: Vector2) -> bool:
	var cell := Vector2i(floori(at.x / TILE), floori(at.y / TILE))
	if holes.has(cell):
		return false
	for building in buildings:
		if building.has_point(at):
			return true
	return false

func crater(at: Vector2, radius: float) -> void:
	for y in range(floori((at.y - radius) / TILE), ceili((at.y + radius) / TILE) + 1):
		for x in range(floori((at.x - radius) / TILE), ceili((at.x + radius) / TILE) + 1):
			if at.distance_to(Vector2(x + 0.5, y + 0.5) * TILE) < radius:
				holes[Vector2i(x, y)] = true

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

func cpu_aim() -> void:
	var target := player_center(0)
	var launch := muzzle()
	var best_cost := INF
	var best_angle := 55.0
	var best_power := 75.0
	# Derive candidates from flight times and check whether their arcs clear the roofs.
	for sample in range(14, 43):
		var time := float(sample) * 0.085
		var v := (target - launch) / time - Vector2(wind, GRAVITY) * (0.5 * time)
		var degrees := rad_to_deg(atan2(-v.y, -v.x))
		var force := (v.length() - 65.0) / 5.4
		if degrees < 15.0 or degrees > 85.0 or force < MIN_POWER or force > MAX_POWER:
			continue
		var cost := absf(degrees - 58.0)
		for tick in range(1, 46):
			var at := launch + v * (time * tick / 47.0) + Vector2(wind, GRAVITY) * (0.5 * pow(time * tick / 47.0, 2.0))
			if _solid(at):
				cost += 180.0
				break
		if cost < best_cost:
			best_cost = cost
			best_angle = degrees
			best_power = force
	var angle_error: float = [15.0, 6.0, 1.8][difficulty]
	var power_error: float = [16.0, 7.0, 2.0][difficulty]
	angle = clampf(best_angle + random.randfn(0, angle_error), 15, 85)
	power = clampf(best_power + random.randfn(0, power_error), MIN_POWER, MAX_POWER)
	throw()

func advance(delta: float) -> void:
	slow = maxf(0, slow - delta)
	if phase == "aim" and is_cpu():
		countdown -= delta
		if countdown <= 0.0:
			cpu_aim()
	elif phase == "flight":
		accumulator += delta * (0.30 if slow > 0.0 else 1.0)
		while accumulator >= STEP and phase == "flight":
			accumulator -= STEP
			_step()
	elif phase == "settle":
		countdown -= delta
		if countdown <= 0.0:
			turn = 1 - turn
			message = ""
			begin_turn()

func _step() -> void:
	var next: Array[Dictionary] = []
	for banana in projectiles:
		var at: Vector2 = banana.at
		var acceleration := Vector2(wind, GRAVITY)
		at += banana.speed * STEP + acceleration * (0.5 * STEP * STEP)
		banana.at = at
		banana.speed += acceleration * STEP
		banana.age += STEP

		if at.x < -50 or at.x > SIZE.x + 50 or at.y > SIZE.y + 25 or banana.age > 8.0:
			continue

		var hit := -1
		var radius := 83.0 if banana.mega else 35.0
		for i in players.size():
			if banana.age > 0.26 and player_center(i).distance_to(at) < 33.0:
				hit = i
				break
		if hit != -1 or _solid(at):
			crater(at, radius)
			cue.emit("boom", at)
			for i in players.size():
				if hit == -1 and player_center(i).distance_to(at) < radius + 12:
					hit = i
			if hit != -1:
				score[1 - hit] += 1
				phase = "match" if score[1 - hit] >= WIN_SCORE else "round"
				message = ("PINK" if hit == 1 else ("CPU" if solo else "CYAN")) + (" WINS!" if phase == "match" else " SCORES!")
				_zoom(at, 0.7)
				projectiles.clear()
				return
			continue

		for i in range(upgrades.size() - 1, -1, -1):
			if at.distance_to(upgrades[i].at) < 27.0:
				loaded[turn] = upgrades[i].kind
				message = loaded[turn] + " LOADED!"
				upgrades.remove_at(i)
				_zoom(at, 0.42)
				cue.emit("upgrade", at)

		for i in gates.size():
			var gate := gates[i]
			if (int(banana.gates) & (1 << i)) == 0 and absf(at.x - gate.x) < 12 and absf(at.y - gate.y) < 44:
				banana.gates = int(banana.gates) | (1 << i)
				if next.size() + projectiles.size() < 12:
					var spread: Vector2 = banana.speed.rotated(0.15 if banana.speed.x > 0 else -0.15)
					next.append(_banana(at, spread, banana.gates, banana.mega))
					message = "BANANA ×2!"
					_zoom(at, 0.50)
					cue.emit("split", at)

		if not banana.close and banana.speed.y > 0.0 and at.distance_to(player_center(1 - turn)) < 88.0:
			banana.close = true
			_zoom(at, 0.52)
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

func _zoom(at: Vector2, duration: float) -> void:
	if slow_motion:
		focus = at
		slow = duration
