extends SceneTree

const Duel = preload("res://scripts/duel.gd")
const Arena = preload("res://scripts/arena.gd")

func _initialize() -> void:
	var sim := Duel.new()
	for district in Duel.LAYOUTS.size():
		for side in 2:
			for wind in [-38.0, 0.0, 38.0]:
				sim.start(false, 1, district)
				sim.turn = side
				sim.wind = wind
				assert(sim.players[0].y != sim.players[1].y, "Both perches have the same height")
				assert(not sim.obstacles.is_empty(), "The district needs destructible cover")
				var target := sim.player_center(1 - side)
				for degrees in range(int(Duel.MIN_ANGLE), 31):
					for force in [40.0, 60.0, 80.0, Duel.MAX_POWER]:
						assert(not _reaches_target(sim, float(degrees), force, target),
							"Low shot bypassed cover in district %d from side %d at %d degrees and %.0f power" % [district, side, degrees, force])
				var aim := sim.clear_aim(target)
				assert(aim.x > 31.0 and _reaches_target(sim, aim.x, aim.y, target),
					"No playable lob in district %d from side %d with wind %.0f" % [district, side, wind])
	_test_destructible_cover(sim)
	_test_three_hit_levels(sim)
	_test_falling(sim)
	_test_bullet_time(sim)
	_test_match_formats(sim)
	print("All four districts block shallow shots and allow lobs from both sides at every tested wind.")
	print("Three-hit levels, damage per banana, and match progression passed.")
	print("Landing, ring-outs, and bullet-time framing passed.")
	print("Solo Game Over and local best-of-five passed.")
	quit()

func _reaches_target(sim: Duel, degrees: float, force: float, target: Vector2) -> bool:
	for step in range(1, 640):
		var at := sim.trajectory(degrees, force, step * Duel.STEP)
		if at.distance_to(target) < 33.0:
			return true
		if sim._solid(at) or at.y > Duel.SIZE.y or at.x < 0 or at.x > Duel.SIZE.x:
			return false
	return false

func _test_destructible_cover(sim: Duel) -> void:
	sim.start(false, 1, 0)
	var prop: Rect2 = sim.obstacles[0].box
	var top := prop.get_center()
	assert(sim._solid(top))
	var impact := top + Vector2(0, Duel.TILE)
	sim.crater(impact, 83.0)
	sim._collapse_roofs()
	assert(not sim._solid(top), "Cover must be destructible")
	var burst := [false, false]
	sim.banana_burst.connect(func(_at: Vector2, mega: bool) -> void: burst[int(mega)] = true)
	for mega in [false, true]:
		sim.new_round()
		sim.phase = "flight"
		var roof := sim.buildings[4]
		sim.projectiles.assign([sim._banana(roof.get_center(), Vector2.ZERO, 0, mega)])
		sim._step()
	assert(burst.all(func(emitted: bool) -> bool: return emitted), "Normal and Mega impacts must emit a burst")

func _test_three_hit_levels(sim: Duel) -> void:
	sim.start(false, 1)
	assert(sim.hearts == [3, 3])
	_impact_throw(sim, [1], "MEGA")
	assert(sim.hearts == [3, 2], "A Mega banana takes one heart")
	assert(sim.phase == "settle" and sim.score == [0, 0])
	var crater_count := sim.holes.size()
	_impact_throw(sim, [1])
	assert(sim.hearts == [3, 1] and sim.phase == "settle")
	assert(crater_count > 0 and sim.holes.size() >= crater_count, "Damage must persist between hits")
	_impact_throw(sim, [1])
	assert(sim.hearts == [3, 0] and sim.phase == "round" and sim.score == [1, 0])

	sim.round_number += 1
	sim.new_round()
	assert(sim.hearts == [3, 3] and sim.score == [1, 0] and sim.holes.is_empty())
	_impact_throw(sim, [1, 1, 1], "CLUSTER")
	assert(sim.hearts == [3, 0] and sim.phase == "round" and sim.score == [2, 0],
		"Three bananas from one Cluster throw can win the level")

	sim.round_number += 1
	sim.new_round()
	sim.throw()
	sim.projectiles[0].at = sim.gates[0]
	sim.projectiles[0].speed = Vector2.ZERO
	sim._step()
	_land_projectiles(sim, [1, 1])
	assert(sim.hearts == [3, 1] and sim.phase == "settle", "Both bananas from a split damage the target")
	_impact_throw(sim, [1])
	assert(sim.phase == "match" and sim.score[0] == Duel.LEVELS_TO_WIN)

func _impact_throw(sim: Duel, victims: Array[int], upgrade := "") -> void:
	sim.begin_turn()
	sim.loaded[sim.turn] = upgrade
	sim.throw()
	_land_projectiles(sim, victims)

func _land_projectiles(sim: Duel, victims: Array[int]) -> void:
	assert(sim.projectiles.size() == victims.size())
	for i in victims.size():
		var banana := sim.projectiles[i]
		banana.at = sim.player_center(victims[i])
		banana.speed = Vector2.ZERO
		banana.age = 0.3
	sim._step()

func _test_falling(sim: Duel) -> void:
	sim.start(false, 1)
	sim.slow_motion = false
	var feet := sim.players[0]
	var roof_row := floori(feet.y / Duel.TILE)
	for x in range(floori((feet.x - 20.0) / Duel.TILE), floori((feet.x + 20.0) / Duel.TILE) + 1):
		for row in range(roof_row, roof_row + 2):
			sim.holes[Vector2i(x, row)] = true
	sim.phase = "settle"
	sim.countdown = 0.0
	sim.advance(Duel.STEP)
	assert(sim.players[0].y > feet.y and sim.phase == "settle", "Wait for the fighter to land")
	for i in 120:
		sim.advance(Duel.STEP)
	assert(is_equal_approx(sim.players[0].y, feet.y + 2.0 * Duel.TILE))
	assert(sim.hearts == [3, 3] and sim.phase == "aim", "Landing should keep health and continue the level")

	for fighter in 2:
		sim.start(false, 1)
		sim.loaded[sim.turn] = "MEGA"
		sim.throw()
		sim.projectiles[0].at = Vector2(sim.players[fighter].x, Duel.SIZE.y - 16.0)
		sim.projectiles[0].speed = Vector2.ZERO
		sim.advance(Duel.STEP)
		assert(sim.is_falling(fighter) and sim.hearts[fighter] == Duel.MAX_HEARTS)
		assert(sim.phase == "settle" and sim.fallen_fighter == -1, "Keep playing while the gorilla falls")
		for i in 180:
			sim.advance(Duel.STEP)
		assert(sim.players[fighter].y >= Duel.FALL_LIMIT and sim.hearts[fighter] == 0)
		assert(sim.fallen_fighter == fighter and sim.score[1 - fighter] == 1 and sim.phase == "round")

func _test_bullet_time(sim: Duel) -> void:
	sim.slow_motion = true
	sim.start(false, 1)
	_shot_from(sim, sim.gates[0], Vector2.ZERO)
	assert(sim.projectiles.size() == 2 and sim.slow == 0.0, "Gates should not zoom the camera")
	_shot_from(sim, sim.upgrades[0].at, Vector2.ZERO)
	assert(sim.loaded[sim.turn] == "MEGA" and sim.slow == 0.0, "Crates should not zoom the camera")
	_shot_from(sim, sim.buildings[4].get_center(), Vector2.ZERO)
	assert(sim.phase == "settle" and sim.slow == 0.0, "Distant blasts should not zoom the camera")

	var target := sim.player_center(1)
	var flyby := target - Vector2(91, 7)
	_shot_from(sim, flyby, Vector2(-220, 0))
	assert(sim.slow == 0.0, "A banana moving away should not trigger bullet time")
	_shot_from(sim, flyby, Vector2(220, 0))
	assert(sim.slow > 0.0 and sim.focus.distance_to(target) < 50.0, "Focus on the approaching banana and gorilla")

	var arena := Arena.new()
	arena.duel = sim
	for size in [Duel.SIZE, Vector2(Duel.SIZE.x, 1000)]:
		arena.view_size = size
		arena.reset_view()
		arena._process(0.1)
		assert(arena.camera_zoom > 2.0, "The camera should punch in close")
		var frame := Rect2(Vector2.ZERO, size)
		assert(frame.has_point(arena.to_view(target)) and frame.has_point(arena.to_view(flyby)))
	arena.free()

func _shot_from(sim: Duel, at: Vector2, velocity: Vector2) -> void:
	sim.phase = "flight"
	sim.projectiles.assign([sim._banana(at, velocity, 0, false)])
	sim.projectiles[0].age = 0.3
	sim._step()

func _test_match_formats(sim: Duel) -> void:
	sim.start(true, 1)
	sim.turn = 1
	_impact_throw(sim, [0, 0, 0], "CLUSTER")
	assert(sim.solo_lost() and sim.score == [0, 1], "A CPU level win ends the solo run")

	sim.start(true, 1)
	for i in range(5):
		_impact_throw(sim, [1, 1, 1], "CLUSTER")
		assert(not sim.solo_lost() and sim.phase == "round")
		assert(sim.solo_points() == (i + 1) * 100)
		sim.round_number += 1
		sim.new_round()
	_impact_throw(sim, [0, 0, 0], "CLUSTER")
	assert(sim.solo_lost() and sim.solo_points() == 500)

	sim.start(false, 1)
	var victims := [1, 0, 0, 1, 0]
	assert(victims.size() == Duel.BEST_OF_LEVELS)
	for i in victims.size():
		var victim: int = victims[i]
		_impact_throw(sim, [victim, victim, victim], "CLUSTER")
		assert(not sim.solo_lost())
		if i < victims.size() - 1:
			assert(sim.phase == "round")
			sim.round_number += 1
			sim.new_round()
	assert(sim.phase == "match" and sim.round_number == 5 and sim.score == [2, 3])
	assert(sim.solo_points() == 0, "Local versus does not contribute arcade points")
