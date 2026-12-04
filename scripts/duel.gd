extends RefCounted

signal cue(name: String, at: Vector2)
signal banana_burst(at: Vector2, mega: bool)
signal roof_collapsed(cells: Array[Vector2i])
signal shot_event(kind: String, at: Vector2, count: int)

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
const DEFAULT_ANGLE := 54.0
const DEFAULT_POWER := 71.0
const MIN_PULL := 22.0
const COLUMNS := [8, 8, 9, 8, 8, 9, 8, 10, 9]
const SUPPORT_STEPS := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
const MAX_PULL := 132.0
const GATE_LANES := [Rect2i(270, 72, 103, 158), Rect2i(656, 72, 71, 158)]
const CRATE_LANES := [Rect2i(440, 50, 153, 30), Rect2i(440, 154, 153, 113)]
const BREACH_GATE_LANES := [Rect2i(260, 72, 62, 158), Rect2i(660, 72, 69, 158)]
const BREACH_CRATE_LANES := [Rect2i(380, 55, 40, 76), Rect2i(540, 50, 61, 55)]
const GATE_CLEARANCE := Rect2(-27, -54, 54, 108)
const CRATE_CLEARANCE := Rect2(-28, -30, 56, 74)
const UPDRAFT_LIFT := 575.0

enum Upgrade { MEGA = 1, CLUSTER = 2 }

# Roof elevations and side cuts are in tiles. Props give column, offset, width, height, style, and optional rise.
const LAYOUTS := [
	{
		"rows": [34, 29, 36, 24, 21, 26, 35, 25, 32],
		"cuts": {2: Vector2i(0, 2), 6: Vector2i(1, 2)},
		"props": [[3, 1, 5, 10, "stack"], [4, 0, 6, 6, "stack"]],
		"updraft": Rect2(324, -SIZE.y, 180, SIZE.y + 168),
		"crate_lanes": [CRATE_LANES[0], Rect2i(510, 126, 113, 108)]
	},
	{
		"rows": [31, 24, 28, 20, 27, 22, 28, 30, 35],
		"cuts": {2: Vector2i(1, 1), 3: Vector2i(0, 1), 4: Vector2i(2, 2), 5: Vector2i(1, 0)},
		"props": [[3, 1, 6, 9, "cans"], [4, 1, 5, 4, "cans"], [5, 1, 6, 6, "cans"]]
	},
	{
		"rows": [35, 35, 31, 23, 33, 22, 32, 31, 34],
		"perches": [30, 23],
		"props": [[3, 0, 6, 9, "ice"], [5, 2, 6, 10, "ice"], [4, 2, 5, 51, "bulkhead"]]
	},
	{
		"rows": [36, 25, 23, 34, 20, 34, 26, 29, 35],
		"cuts": {3: Vector2i(2, 2), 5: Vector2i(2, 2)},
		"props": [[2, 2, 5, 5, "sign"], [4, 0, 7, 11, "sign"], [6, 1, 6, 6, "sign"],
			[4, -2, 11, 1, "platform"], [4, 0, 2, 1, "battlement", 11], [4, 5, 2, 1, "battlement", 11]]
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
var breach_wall := Rect2()
var breach_seam := Rect2()
var breach_stage := 0
var updraft := Rect2()
var perched: Array[bool] = [false, false]
var projectiles: Array[Dictionary] = []
var shot_landed := false
var score := [0, 0]
var hearts := [MAX_HEARTS, MAX_HEARTS]
var point_winner := -1
var fallen_fighter := -1
var fall_speed := [0.0, 0.0]
var active_upgrades: Array[int] = [0, 0]
var turn := 0
var round_number := 1
var difficulty := 1
var solo := true
var local_side := -1
var online_waiting := false
var cpu_has_thrown := false
var wind := 0.0
var phase := "idle"
var countdown := 0.0
var angle := DEFAULT_ANGLE
var power := DEFAULT_POWER
var last_angles: Array[float] = [DEFAULT_ANGLE, DEFAULT_ANGLE]
var last_powers: Array[float] = [DEFAULT_POWER, DEFAULT_POWER]
var message := ""
var focus := Vector2.ZERO
var slow := 0.0
var slow_motion := true
var accumulator := 0.0

func start(is_solo: bool, level: int, opening_district := 0) -> void:
	random.randomize()
	solo = is_solo
	local_side = -1
	online_waiting = false
	difficulty = level
	score = [0, 0]
	round_number = 1
	first_district = opening_district
	new_round()

func new_round(spawn_pickups := true) -> void:
	district = posmod(first_district + round_number - 1, LAYOUTS.size())
	var layout: Dictionary = LAYOUTS[district]
	buildings.clear()
	obstacles.clear()
	terrain.clear()
	foundation.clear()
	holes.clear()
	players.clear()
	projectiles.clear()
	breach_wall = Rect2()
	breach_seam = Rect2()
	breach_stage = 0
	updraft = layout.get("updraft", Rect2())
	perched.fill(layout.has("perches"))
	active_upgrades = [0, 0]
	last_angles.fill(DEFAULT_ANGLE)
	last_powers.fill(DEFAULT_POWER)
	hearts = [MAX_HEARTS, MAX_HEARTS]
	point_winner = -1
	fallen_fighter = -1
	fall_speed = [0.0, 0.0]
	accumulator = 0.0
	slow = 0.0
	cpu_has_thrown = false
	message = ""
	wind = float(random.randi_range(-38, 38))
	var x := 2 * TILE
	var cuts: Dictionary = layout.get("cuts", {})
	var perch_rows: Array = layout.get("perches", [layout.rows[1], layout.rows[7]])
	for i in COLUMNS.size():
		var y: int = layout.rows[i] * TILE
		if i == 1 or i == 7:
			players.append(Vector2(x + float(COLUMNS[i] * TILE) / 2.0, perch_rows[players.size()] * TILE))
		var cut: Vector2i = cuts.get(i, Vector2i.ZERO)
		var roof := Rect2(x + cut.x * TILE, y, (COLUMNS[i] - 1 - cut.x - cut.y) * TILE, SIZE.y - y + TILE)
		buildings.append(roof)
		_add_terrain(roof)
		x += COLUMNS[i] * TILE
	for prop in layout.props:
		var roof := buildings[prop[0]]
		var cut: Vector2i = cuts.get(prop[0], Vector2i.ZERO)
		var rise: int = prop[5] if prop.size() > 5 else 0
		var box := Rect2(roof.position + Vector2(prop[1] - cut.x, -prop[3] - rise) * TILE, Vector2(prop[2], prop[3]) * TILE)
		_add_obstacle(box, prop[4])
		if prop[4] == "bulkhead":
			breach_wall = box
			breach_seam = Rect2(box.position.x, 6 * TILE, box.size.x, 3 * TILE)
	if layout.has("perches"):
		for fighter in 2:
			_add_perch(fighter)
	if spawn_pickups:
		_spawn_air_items()
	else:
		gates.clear()
		upgrades.clear()
	turn = (round_number - 1) % 2
	begin_turn()

func _add_obstacle(box: Rect2, style: String) -> void:
	obstacles.append({"box": box, "style": style})
	_add_terrain(box)

func _add_perch(fighter: int) -> void:
	var feet := players[fighter]
	var platform := Rect2(feet - Vector2(3 * TILE, 0), Vector2(6 * TILE, TILE))
	var base := buildings[1 if fighter == 0 else 7]
	var inner_edge := platform.end.x - TILE if fighter == 0 else platform.position.x
	var support := Rect2(inner_edge, platform.end.y, TILE, base.position.y - platform.end.y)
	_add_obstacle(support, "girder")
	_add_obstacle(platform, "platform")

func begin_turn() -> void:
	angle = last_angles[turn]
	power = last_powers[turn]
	phase = "aim"
	countdown = 0.85 if is_cpu() else 0.0

func is_cpu() -> bool:
	return solo and turn == 1

func can_aim() -> bool:
	return phase == "aim" and not is_cpu() and (local_side < 0 or (turn == local_side and not online_waiting))

func solo_lost() -> bool:
	return solo and phase == "match" and point_winner == 1

func solo_points() -> int:
	return score[0] * POINTS_PER_WIN if solo else 0

func player_center(i: int) -> Vector2:
	return players[i] - Vector2(0, 32)

func muzzle() -> Vector2:
	return _muzzle_for(turn)

func _muzzle_for(fighter: int) -> Vector2:
	return players[fighter] + Vector2(26 if fighter == 0 else -26, -48)

func has_upgrade(fighter: int, kind: Upgrade) -> bool:
	return (active_upgrades[fighter] & kind) != 0

func needs_breach() -> bool:
	return breach_seam.has_area() and breach_stage < 2

func _spawn_air_items() -> void:
	gates.clear()
	upgrades.clear()
	var divided := breach_wall.has_area()
	var gate_lanes := BREACH_GATE_LANES if divided else GATE_LANES
	var crate_lanes: Array = LAYOUTS[district].get("crate_lanes", BREACH_CRATE_LANES if divided else CRATE_LANES)
	for i in gate_lanes.size():
		var at := _pick_air_spawn(gate_lanes[i], GATE_CLEARANCE, i if divided else -1)
		if at != Vector2.ZERO:
			gates.append(at)
	var kinds := [Upgrade.MEGA, Upgrade.CLUSTER]
	if random.randi_range(0, 1) == 1:
		kinds.reverse()
	for i in crate_lanes.size():
		var at := _pick_air_spawn(crate_lanes[i], CRATE_CLEARANCE, i if divided else -1)
		if at != Vector2.ZERO:
			upgrades.append({"at": at, "kind": kinds[i]})

func _pick_air_spawn(lane: Rect2i, clearance: Rect2, side: int) -> Vector2:
	var candidates: Array[Vector2] = []
	for x in range(lane.position.x, lane.end.x, 10):
		for y in range(lane.position.y, lane.end.y, 8):
			var at := Vector2(x, y)
			if _airspace_clear(Rect2(at + clearance.position, clearance.size)):
				candidates.append(at)
	while not candidates.is_empty():
		var at: Vector2 = candidates.pop_at(random.randi_range(0, candidates.size() - 1))
		if clear_aim(at, maxi(0, side), true) == Vector2.ZERO:
			continue
		if side >= 0 or clear_aim(at, 1, true) != Vector2.ZERO:
			return at
	return Vector2.ZERO

func _airspace_clear(area: Rect2) -> bool:
	for building in buildings:
		if building.intersects(area):
			return false
	for obstacle in obstacles:
		if area.intersects(obstacle.box):
			return false
	return true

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
	return _flight_position(muzzle(), velocity(degrees, force), seconds)

func _flight_position(from: Vector2, speed: Vector2, seconds: float) -> Vector2:
	var at := from + speed * seconds + Vector2(wind, GRAVITY) * (seconds * seconds * 0.5)
	at.y -= UPDRAFT_LIFT * _vent_exposure(from.x, speed.x, seconds).y
	return at

# The horizontal arc is still ballistic. Split at its turning point if a headwind reverses it.
# Return time inside the vent, and its integral for vertical displacement through the end of this interval.
func _vent_exposure(x: float, speed: float, seconds: float) -> Vector2:
	if not updraft.has_area() or seconds <= 0.0:
		return Vector2.ZERO
	var turn_time := -speed / wind if not is_zero_approx(wind) else -1.0
	if turn_time <= 0.0 or turn_time >= seconds:
		return _vent_segment(x, speed, seconds, seconds)
	var turn_x := x + speed * turn_time + wind * turn_time * turn_time * 0.5
	return _vent_segment(x, speed, turn_time, seconds) + _vent_segment(turn_x, 0.0, seconds - turn_time, seconds - turn_time)

func _vent_segment(x: float, speed: float, duration: float, remaining: float) -> Vector2:
	var end_x := x + speed * duration + wind * duration * duration * 0.5
	if is_equal_approx(x, end_x):
		if x >= updraft.position.x and x < updraft.end.x:
			return Vector2(duration, duration * (remaining - duration * 0.5))
		return Vector2.ZERO
	var low := maxf(minf(x, end_x), updraft.position.x)
	var high := minf(maxf(x, end_x), updraft.end.x)
	if low >= high:
		return Vector2.ZERO
	var direction := 1.0 if end_x > x else -1.0
	var entry := _time_to_x((low if direction > 0.0 else high) - x, speed, direction)
	var exit := _time_to_x((high if direction > 0.0 else low) - x, speed, direction)
	return Vector2(exit - entry, (exit - entry) * (remaining - (entry + exit) * 0.5))

func _time_to_x(offset: float, speed: float, direction: float) -> float:
	if is_zero_approx(offset):
		return 0.0
	var arrival_speed := sqrt(maxf(0.0, speed * speed + 2.0 * wind * offset))
	return 2.0 * absf(offset) / (speed * direction + arrival_speed)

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

func _line_open(from: Vector2, to: Vector2) -> bool:
	var samples := ceili(from.distance_to(to) / (TILE * 0.4))
	for i in range(1, samples):
		if _solid(from.lerp(to, float(i) / samples)):
			return false
	return true

func _has_footing(at: Vector2) -> bool:
	for offset in FOOT_OFFSETS:
		if _solid(at + Vector2(offset, 0.5)):
			return true
	return false

func is_falling(fighter: int) -> bool:
	var feet := players[fighter]
	return feet.y < FALL_LIMIT and (fall_speed[fighter] > 0.0 or not _has_footing(feet))

func crater(at: Vector2, radius: float) -> void:
	var reinforced := Rect2i()
	if needs_breach():
		var first := Vector2i(breach_wall.position / TILE)
		reinforced = Rect2i(first, Vector2i(int(breach_wall.size.x / TILE), int(SIZE.y / TILE) + 1 - first.y))
	for y in range(floori((at.y - radius) / TILE), ceili((at.y + radius) / TILE) + 1):
		for x in range(floori((at.x - radius) / TILE), ceili((at.x + radius) / TILE) + 1):
			var cell := Vector2i(x, y)
			if not reinforced.has_point(cell) and at.distance_to((Vector2(cell) + Vector2(0.5, 0.5)) * TILE) < radius:
				holes[cell] = true

func _blast_terrain(at: Vector2, radius: float) -> bool:
	var notable := false
	if needs_breach() and breach_seam.grow(4.0).has_point(at):
		breach_stage += 1
		notable = true
		if breach_stage == 1:
			message = "WALL CRACKED!"
			shot_event.emit("cracked", at, 0)
		else:
			var seam := Rect2i(Vector2i(breach_seam.position / TILE), Vector2i(breach_seam.size / TILE))
			for y in range(seam.position.y, seam.end.y):
				for x in range(seam.position.x, seam.end.x):
					holes[Vector2i(x, y)] = true
			message = "BREACH OPEN!"
			shot_event.emit("breach", at, 0)
	crater(at, radius)
	_collapse_roofs()
	for i in players.size():
		if perched[i] and not _has_footing(players[i]):
			perched[i] = false
			if not notable:
				message = "SUPPORT DOWN!"
			notable = true
			shot_event.emit("support", players[i], 0)
	return notable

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
	last_angles[turn] = angle
	last_powers[turn] = power
	phase = "flight"
	shot_landed = false
	countdown = 0.0
	slow = 0.0
	var offsets := [0.0]
	if has_upgrade(turn, Upgrade.CLUSTER):
		offsets = [-7.0, 0.0, 7.0]
	for offset in offsets:
		projectiles.append(_banana(muzzle(), velocity(angle + offset, power), 0, has_upgrade(turn, Upgrade.MEGA)))
	cue.emit("throw", muzzle())

func _banana(at: Vector2, speed: Vector2, used: int, mega: bool) -> Dictionary:
	return {"at": at, "speed": speed, "gates": used, "mega": mega,
		"age": 0.0, "trail": PackedVector2Array([at]), "close": false, "in_updraft": false}

# Derive launch candidates from flight times and favor arcs with clearance.
func clear_aim(target: Vector2, fighter := -1, any_clear_arc := false) -> Vector2:
	var shooter := turn if fighter < 0 else fighter
	var launch := _muzzle_for(shooter)
	var direction := 1.0 if shooter == 0 else -1.0
	var best_cost := INF
	var best := Vector2.ZERO
	for sample in range(13, 87):
		var duration := float(sample) * 0.044
		var v := (target - launch) / duration - Vector2(wind, GRAVITY) * (0.5 * duration)
		v.y += UPDRAFT_LIFT * _vent_exposure(launch.x, v.x, duration).y / duration
		var degrees := rad_to_deg(atan2(-v.y, absf(v.x)))
		var force := (v.length() - 65.0) / 5.4
		if degrees < MIN_ANGLE or degrees > MAX_ANGLE or force < MIN_POWER or force > MAX_POWER or v.x * direction <= 0.0:
			continue
		var cost := absf(degrees - 55.0)
		var samples := ceili(duration / STEP)
		for tick in range(1, samples):
			var t := tick * STEP
			var at := _flight_position(launch, v, t)
			if _solid(at) or at.x < 0.0 or at.x > SIZE.x or at.y > SIZE.y:
				cost = INF
				break
			if _solid(at + Vector2(0, 18)):
				cost += 0.4
		if cost < best_cost:
			if any_clear_arc:
				return Vector2(degrees, force)
			best_cost = cost
			best = Vector2(degrees, force)
	return best

func cpu_aim() -> void:
	var aim := clear_aim(player_center(0))
	var breaking_cover := aim == Vector2.ZERO and needs_breach()
	if breaking_cover:
		aim = clear_aim(Vector2(breach_seam.end.x + 4.0, breach_seam.get_center().y))
	if aim == Vector2.ZERO:
		aim = Vector2(55.0, 95.0)
	var angle_error: float = [14.0, 5.0, 1.6][difficulty]
	var power_error: float = [15.0, 6.0, 1.9][difficulty]
	if breaking_cover:
		angle_error = minf(angle_error, 0.9)
		power_error = minf(power_error, 1.1)
	aim = _bounded_aim(aim + Vector2(random.randfn(0, angle_error), random.randfn(0, power_error)))
	if not cpu_has_thrown and difficulty < 2 and not breaking_cover:
		aim = _opening_cpu_aim(aim)
	angle = aim.x
	power = aim.y
	cpu_has_thrown = true
	throw()

func _opening_cpu_aim(preferred: Vector2) -> Vector2:
	# Easy and Normal start with a single-banana attack when a nearby arc allows it.
	if not _crosses_gate(preferred):
		return preferred
	for offset in [Vector2(3, 0), Vector2(-3, 0), Vector2(0, -6), Vector2(0, 6),
			Vector2(6, -4), Vector2(-6, -4), Vector2(8, 0), Vector2(-8, 0),
			Vector2(10, -7), Vector2(-10, -7), Vector2(15, -4), Vector2(-15, -4)]:
		var candidate := _bounded_aim(preferred + offset)
		if not _crosses_gate(candidate):
			return candidate
	return preferred

func _bounded_aim(aim: Vector2) -> Vector2:
	return Vector2(clampf(aim.x, MIN_ANGLE, MAX_ANGLE), clampf(aim.y, MIN_POWER, MAX_POWER))

func _crosses_gate(aim: Vector2) -> bool:
	for tick in range(1, ceili(8.0 / STEP) + 1):
		var at := trajectory(aim.x, aim.y, tick * STEP)
		if at.x < -50.0 or at.x > SIZE.x + 50.0 or at.y > SIZE.y + 25.0 or _solid(at):
			return false
		for gate in gates:
			if _inside_gate(at, gate):
				return true
	return false

func _inside_gate(at: Vector2, gate: Vector2) -> bool:
	return absf(at.x - gate.x) < 12.0 and absf(at.y - gate.y) < 44.0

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
	var lost_at := Vector2.INF
	for banana in projectiles:
		var previous: Vector2 = banana.at
		var speed: Vector2 = banana.speed
		var acceleration := Vector2(wind, GRAVITY)
		var vent := _vent_exposure(previous.x, speed.x, STEP)
		var entering_updraft: bool = vent.x > 0.0 and not banana.in_updraft
		var at := previous + speed * STEP + acceleration * (0.5 * STEP * STEP)
		at.y -= UPDRAFT_LIFT * vent.y
		banana.at = at
		banana.speed = speed + acceleration * STEP - Vector2(0.0, UPDRAFT_LIFT * vent.x)
		banana.age += STEP
		banana.in_updraft = vent.x > 0.0

		if at.x < -50 or at.x > SIZE.x + 50 or at.y > SIZE.y + 25 or banana.age > 8.0:
			lost_at = at.clamp(Vector2(6, 6), SIZE - Vector2(6, 6))
			continue
		if slow_motion:
			closest = _track_close_shot(banana, closest)

		var hit := -1
		var radius := 83.0 if banana.mega else 35.0
		var terrain_hit := _solid(at)
		if not terrain_hit and banana.age > 0.26:
			hit = _exposed_fighter(at, at, 33.0)
		if hit != -1 or terrain_hit or (at.y >= SIZE.y - 4.0 and at.x >= 0 and at.x < SIZE.x):
			if hit == -1:
				hit = _exposed_fighter(at, previous, radius + 12.0)
			var changed_cover := _blast_terrain(at, radius)
			shot_landed = true
			if hit == -1 and not changed_cover:
				if message.is_empty():
					message = "COVER HIT" if terrain_hit else "MISSED"
				shot_event.emit("blocked" if terrain_hit else "lost", at, 0)
			banana_burst.emit(at, banana.mega)
			cue.emit("mega_boom" if banana.mega else "boom", at)
			if hit != -1 and _record_hit(hit):
				return
			continue

		if entering_updraft:
			shot_event.emit("draft", at, 0)
		for i in range(upgrades.size() - 1, -1, -1):
			var pickup: Vector2 = upgrades[i].at
			if at.distance_to(pickup) < 27.0:
				var kind: Upgrade = upgrades[i].kind
				active_upgrades[turn] |= kind
				message = "MEGA ACTIVE!" if kind == Upgrade.MEGA else "CLUSTER ACTIVE!"
				upgrades.remove_at(i)
				cue.emit("upgrade", at)
				shot_event.emit("pickup", pickup, kind)

		for i in gates.size():
			var gate := gates[i]
			if (int(banana.gates) & (1 << i)) == 0 and _inside_gate(at, gate):
				banana.gates = int(banana.gates) | (1 << i)
				if next.size() + projectiles.size() < 12:
					var spread: Vector2 = banana.speed.rotated(0.15 if banana.speed.x > 0 else -0.15)
					next.append(_banana(at, spread, banana.gates, banana.mega))
					message = "BANANA ×2!"
					cue.emit("split", at)
					shot_event.emit("split", gate, 0)

		if int(banana.age / STEP) % 5 == 0:
			var trail: PackedVector2Array = banana.trail
			trail.append(at)
			if trail.size() > 16:
				trail.remove_at(0)
			banana.trail = trail
		next.append(banana)
	projectiles = next
	if projectiles.is_empty():
		if not shot_landed and lost_at != Vector2.INF:
			if message.is_empty():
				message = "MISSED"
			shot_event.emit("lost", lost_at, 0)
		phase = "settle"
		countdown = 0.65

func _exposed_fighter(at: Vector2, line_start: Vector2, radius: float) -> int:
	for i in players.size():
		var center := player_center(i)
		if center.distance_to(at) < radius and _line_open(line_start, center):
			return i
	return -1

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
	shot_event.emit("hit", player_center(victim), hearts[victim])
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
