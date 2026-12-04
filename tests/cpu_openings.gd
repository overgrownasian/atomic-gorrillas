extends SceneTree

const Duel = preload("res://scripts/duel.gd")
const SEED_COUNT := 24

func _initialize() -> void:
	var sim := Duel.new()
	var losses := [0, 0, 0]
	var damage_turns := [0, 0, 0]
	var open_arenas := 0
	for district in Duel.LAYOUTS.size():
		sim.start(true, 1, district)
		if sim.needs_breach():
			continue
		open_arenas += 1
		for difficulty in 3:
			for sample in SEED_COUNT:
				var damage := _opening_damage(sim, difficulty, district, 18102 + sample * 7)
				damage_turns[difficulty] += int(damage > 0)
				losses[difficulty] += int(damage == Duel.MAX_HEARTS)
	var trials := open_arenas * SEED_COUNT
	assert(float(losses[1]) / trials < 0.05, "Normal should rarely end the level on its opening throw")
	assert(damage_turns[0] < damage_turns[1] and damage_turns[1] < damage_turns[2],
		"Opening damage frequency should rise with difficulty")
	print("CPU opening losses across %d seeds per difficulty: %s" % [trials, losses])
	quit()

func _opening_damage(sim: Duel, difficulty: int, district: int, seed_value: int) -> int:
	sim.start(true, difficulty, district)
	sim.random.seed = seed_value
	sim.new_round()
	sim.slow_motion = false
	sim.turn = 1
	sim.begin_turn()
	sim.cpu_aim()
	for _tick in range(1200):
		sim.advance(Duel.STEP)
		if sim.phase in ["aim", "round", "match"]:
			return Duel.MAX_HEARTS - sim.hearts[0]
	assert(false, "CPU opening should reach the next turn or finish the level")
	return 0
