extends SceneTree

const HighScores = preload("res://scripts/high_scores.gd")

func _initialize() -> void:
	call_deferred("_test")

func _test() -> void:
	var path := "user://atomic-score-test-%d.cfg" % Time.get_ticks_usec()
	var table := HighScores.new(path)
	assert(table.qualifying_rank(0) == 0)
	assert(table.add_score("ABC", 100) == OK)
	assert(table.add_score("XYZ", 100) == OK)
	assert(table.entries[0].initials == "ABC" and table.entries[1].initials == "XYZ")
	assert(table.add_score("A1C", 200) == ERR_INVALID_PARAMETER)
	for i in range(1, 13):
		assert(table.add_score("APE", 100 + i * 100) == OK)
	assert(table.entries.size() == 10)
	assert(table.entries[0].points == 1300 and table.entries[9].points == 400)
	assert(table.qualifying_rank(400) == -1)
	var reloaded := HighScores.new(path)
	reloaded.load_scores()
	assert(reloaded.entries == table.entries)

	var game := preload("res://main.tscn").instantiate()
	game.high_scores = HighScores.new(path + ".ui")
	root.add_child(game)
	game.sound_enabled = false
	game._action("play")
	game.duel._finish_level(0)
	game._action("next")
	game.duel.hearts[0] = 1
	game.duel._record_hit(0)
	for i in 100:
		game._process(0.05)
	assert(game.qualifying_rank == 0 and game.page == "duel", "Keep the initials screen open")
	game._key(KEY_C)
	game._key(KEY_O)
	game._key(KEY_D)
	game._key(KEY_ENTER)
	assert(game.page == "menu" and game.high_scores.entries == [{"initials": "COD", "points": 100}])

	game.high_scores = reloaded
	game._action("play")
	game.duel.hearts[0] = 1
	game.duel._record_hit(0)
	for i in 100:
		game._process(0.05)
	assert(game.qualifying_rank == -1 and game.page == "menu", "Unranked runs still return automatically")

	game.queue_free()
	await process_frame
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(path + ".ui")
	print("Top 10 sorting, ties, save/reload, initials entry, and automatic return passed.")
	quit()
