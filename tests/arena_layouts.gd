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
				if sim.needs_breach():
					assert(aim == Vector2.ZERO, "The intact bulkhead should block every direct lob")
				else:
					assert(aim.x > 31.0 and _reaches_target(sim, aim.x, aim.y, target),
						"No playable lob in district %d from side %d with wind %.0f" % [district, side, wind])
	_test_destructible_cover(sim)
	_test_three_hit_levels(sim)
	_test_air_item_spawns(sim)
	_test_round_upgrades(sim)
	_test_cover_and_breaching(sim)
	_test_terrain_tactics(sim)
	_test_falling(sim)
	_test_bullet_time(sim)
	_test_match_formats(sim)
	print("Open districts allow challenging lobs. The intact bulkhead blocks direct routes.")
	print("Three-hit levels, damage per banana, and match progression passed.")
	print("Landing, ring-outs, and bullet-time framing passed.")
	print("Solo Game Over and local best-of-five passed.")
	print("Reachable randomized air pickups and round-long upgrades passed.")
	print("Blast shielding and CPU tunneling passed.")
	print("Marked two-impact seams, drop-away supports, and updraft trajectories passed.")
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
	_impact_throw(sim, [1], Duel.Upgrade.MEGA)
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
	_impact_throw(sim, [1, 1, 1], Duel.Upgrade.CLUSTER)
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

func _impact_throw(sim: Duel, victims: Array[int], upgrade := 0) -> void:
	sim.begin_turn()
	sim.active_upgrades[sim.turn] = upgrade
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
		sim.active_upgrades[sim.turn] = Duel.Upgrade.MEGA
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
	var crate: Dictionary = sim.upgrades[0]
	_shot_from(sim, crate.at, Vector2.ZERO)
	assert(sim.has_upgrade(sim.turn, crate.kind) and sim.slow == 0.0, "Crates should not zoom the camera")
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

func _test_air_item_spawns(sim: Duel) -> void:
	for district in Duel.LAYOUTS.size():
		sim.start(false, 1, district)
		sim.random.seed = 711 + district
		var gate_positions := {}
		var crate_positions := {}
		for wind in range(-38, 39):
			sim.wind = float(wind)
			sim._spawn_air_items()
			assert(sim.gates.size() == 2 and sim.upgrades.size() == 2,
				"Missing air pickup in district %d with wind %d" % [district, wind])
			assert(sim.upgrades[0].kind != sim.upgrades[1].kind)
			gate_positions[sim.gates[0]] = true
			crate_positions[sim.upgrades[0].at] = true
		assert(gate_positions.size() > 3 and crate_positions.size() > 3, "Air pickups should vary within a district")
		var locations: Array[Vector2] = sim.gates.duplicate()
		for crate in sim.upgrades:
			locations.append(crate.at)
		for side in 2:
			sim.turn = side
			for location in locations:
				if sim.needs_breach() and (location.x < sim.breach_wall.get_center().x) != (side == 0):
					continue
				var aim := sim.clear_aim(location, side, true)
				assert(aim != Vector2.ZERO and _reaches_target(sim, aim.x, aim.y, location),
					"Unreachable pickup %s in district %d from side %d" % [location, district, side])

func _test_round_upgrades(sim: Duel) -> void:
	sim.start(false, 1)
	for crate in sim.upgrades.duplicate():
		_shot_from(sim, crate.at, Vector2.ZERO)
	assert(sim.upgrades.is_empty())
	assert(sim.has_upgrade(0, Duel.Upgrade.MEGA) and sim.has_upgrade(0, Duel.Upgrade.CLUSTER))
	assert(sim.active_upgrades[1] == 0)

	for side in [0, 1, 0]:
		sim.projectiles.clear()
		sim.turn = side
		sim.begin_turn()
		sim.throw()
		assert(sim.projectiles.size() == (3 if side == 0 else 1))
		assert(sim.projectiles.all(func(banana: Dictionary) -> bool: return banana.mega == (side == 0)))
	sim.round_number += 1
	sim.new_round()
	assert(sim.active_upgrades == [0, 0], "A new round clears the collected upgrades")
	assert(sim.upgrades.size() == 2)

func _test_cover_and_breaching(sim: Duel) -> void:
	sim.start(false, 1)
	var center := sim.player_center(0)
	var cover := Rect2(192, 288, Duel.TILE, 72)
	sim._add_terrain(cover)
	_shot_from(sim, Vector2(205, center.y), Vector2(-240, 0))
	assert(sim.hearts[0] == 3, "A blast cannot hurt a fighter all the way through intact cover")
	_shot_from(sim, center + Vector2(23, 0), Vector2(-240, 0))
	assert(sim.hearts[0] == 2, "The next shot can hit after the cover is destroyed")

	sim.start(false, 1)
	sim.angle = 61.0
	sim.power = 85.0
	sim.throw()
	sim.turn = 1
	sim.begin_turn()
	assert(sim.angle == Duel.DEFAULT_ANGLE and sim.power == Duel.DEFAULT_POWER)
	sim.turn = 0
	sim.begin_turn()
	assert(sim.angle == 61.0 and sim.power == 85.0, "Follow-up shots reuse each fighter's previous settings")

	sim.start(true, 2, 2)
	sim.random.seed = 851
	sim.wind = 0.0
	sim.slow_motion = false
	sim.turn = 1
	assert(sim.needs_breach())
	for attempt in 8:
		sim.projectiles.clear()
		sim.begin_turn()
		sim.cpu_aim()
		for tick in 520:
			sim.advance(Duel.STEP)
			if sim.phase != "flight":
				break
		if not sim.needs_breach():
			break
	assert(not sim.needs_breach(), "The CPU should open a lane in the bulkhead by tunneling")
	assert(sim.clear_aim(sim.player_center(0), 1) != Vector2.ZERO, "A clear lob becomes available once the cover comes down")

func _test_terrain_tactics(sim: Duel) -> void:
	sim.slow_motion = false
	for side in 2:
		sim.start(false, 1, 2)
		sim.turn = side
		sim.wind = 0.0
		sim.gates.clear()
		sim.upgrades.clear()
		var seam_center := sim.breach_seam.get_center()
		var staging_x := sim.breach_seam.position.x - 4.0 if side == 0 else sim.breach_seam.end.x + 4.0
		var aim := sim.clear_aim(Vector2(staging_x, seam_center.y))
		assert(aim != Vector2.ZERO, "Both fighters should be able to aim at the seam")
		for stage in [1, 2]:
			_fire_aimed(sim, aim)
			assert(sim.breach_stage == stage, "Each impact advances the marked wall seam one stage")
			assert(sim._solid(seam_center) == (stage == 1), "The crack should open only after the follow-up")
		assert(not sim.needs_breach())
		assert(sim.clear_aim(sim.player_center(1 - side)) != Vector2.ZERO, "The opened seam makes a new lob possible")

	for fighter in 2:
		for wind in [-38.0, 0.0, 38.0]:
			sim.start(false, 1, 2)
			sim.turn = 1 - fighter
			sim.wind = wind
			sim.gates.clear()
			sim.upgrades.clear()
			var seam := sim.breach_seam.get_center()
			sim._blast_terrain(seam, 35.0)
			sim._blast_terrain(seam, 35.0)
			var feet := sim.players[fighter]
			var ledge := sim.buildings[1 if fighter == 0 else 7].position.y
			var girder: Rect2 = sim.obstacles[3 + fighter * 2].box
			var staging_x := girder.end.x + 4.0 if fighter == 0 else girder.position.x - 4.0
			var aim := sim.clear_aim(Vector2(staging_x, girder.get_center().y))
			assert(aim != Vector2.ZERO and sim._has_footing(feet) and ledge > feet.y)
			_fire_aimed(sim, aim)
			assert(sim.is_falling(fighter), "An opposing shot should be able to take out the support")
			for tick in 160:
				sim.advance(Duel.STEP)
			assert(is_equal_approx(sim.players[fighter].y, ledge) and sim.hearts[fighter] == 3,
				"A dropped perch should still have its lower landing ledge")

	for side in 2:
		sim.start(false, 1, 0)
		sim.turn = side
		sim.wind = 27.0 if side == 0 else -27.0
		var vent := sim.updraft
		var target := sim.player_center(1 - side)
		var vent_aim := sim.clear_aim(target)
		assert(vent_aim != Vector2.ZERO and _reaches_target(sim, vent_aim.x, vent_aim.y, target))
		var ticks := 155 if side == 0 else 184
		var seconds := ticks * Duel.STEP
		var with_lift := sim.trajectory(56.0, 85.0, seconds)
		sim.updraft = Rect2()
		var without_lift := sim.trajectory(56.0, 85.0, seconds)
		assert(with_lift.y < without_lift.y - 85.0, "The steam chute must visibly lift shots from either side")
		assert(not _reaches_target(sim, vent_aim.x, vent_aim.y, target), "The updraft should open a distinct shot")
		sim.updraft = vent
		sim.gates.clear()
		sim.upgrades.clear()
		sim.terrain.clear()
		sim.angle = 56.0
		sim.power = 85.0
		var draft_entries := [0]
		var count_entries := func(kind: String, _at: Vector2, _count: int) -> void:
			if kind == "draft":
				draft_entries[0] += 1
		sim.shot_event.connect(count_entries)
		sim.throw()
		for tick in ticks:
			sim._step()
		sim.shot_event.disconnect(count_entries)
		var actual: Vector2 = sim.projectiles[0].at
		assert(actual.distance_to(with_lift) < 0.02, "The prediction must match an actual shot through the updraft")
		assert(draft_entries[0] == 1 and not sim.projectiles[0].in_updraft, "A pass should cue once as the banana enters")

func _fire_aimed(sim: Duel, aim: Vector2) -> void:
	sim.begin_turn()
	sim.angle = aim.x
	sim.power = aim.y
	sim.throw()
	for tick in 520:
		sim.advance(Duel.STEP)
		if sim.phase != "flight":
			break

func _test_match_formats(sim: Duel) -> void:
	sim.start(true, 1)
	sim.turn = 1
	_impact_throw(sim, [0, 0, 0], Duel.Upgrade.CLUSTER)
	assert(sim.solo_lost() and sim.score == [0, 1], "A CPU level win ends the solo run")

	sim.start(true, 1)
	for i in range(5):
		_impact_throw(sim, [1, 1, 1], Duel.Upgrade.CLUSTER)
		assert(not sim.solo_lost() and sim.phase == "round")
		assert(sim.solo_points() == (i + 1) * 100)
		sim.round_number += 1
		sim.new_round()
	_impact_throw(sim, [0, 0, 0], Duel.Upgrade.CLUSTER)
	assert(sim.solo_lost() and sim.solo_points() == 500)

	sim.start(false, 1)
	var victims := [1, 0, 0, 1, 0]
	assert(victims.size() == Duel.BEST_OF_LEVELS)
	for i in victims.size():
		var victim: int = victims[i]
		_impact_throw(sim, [victim, victim, victim], Duel.Upgrade.CLUSTER)
		assert(not sim.solo_lost())
		if i < victims.size() - 1:
			assert(sim.phase == "round")
			sim.round_number += 1
			sim.new_round()
	assert(sim.phase == "match" and sim.round_number == 5 and sim.score == [2, 3])
	assert(sim.solo_points() == 0, "Local versus does not contribute arcade points")
