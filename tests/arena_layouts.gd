extends SceneTree

const Duel = preload("res://scripts/duel.gd")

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
	print("All four districts block shallow shots and allow lobs from both sides at every tested wind.")
	print("Three-hit levels, damage per banana, and match progression passed.")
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
