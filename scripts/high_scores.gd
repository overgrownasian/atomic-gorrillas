extends RefCounted

const LIMIT := 10
const INITIAL_COUNT := 3
const SAVE_PATH := "user://atomic-high-scores.cfg"

var entries: Array[Dictionary] = []
var save_path: String

func _init(path: String = SAVE_PATH) -> void:
	save_path = path

func load_scores() -> void:
	entries.clear()
	var file := ConfigFile.new()
	if file.load(save_path) != OK:
		return
	var rows = file.get_value("leaderboard", "entries", [])
	if not rows is Array:
		return
	for row in rows:
		if not row is Dictionary:
			continue
		var initials = row.get("initials")
		var points = row.get("points")
		if not initials is String or not points is int or not _valid_initials(initials):
			continue
		var rank := qualifying_rank(points)
		if rank >= 0:
			entries.insert(rank, {"initials": initials, "points": points})
			if entries.size() > LIMIT:
				entries.pop_back()

# Earlier entries keep their spot when scores tie.
func qualifying_rank(points: int) -> int:
	if points < 0:
		return -1
	for i in entries.size():
		if points > entries[i].points:
			return i
	return entries.size() if entries.size() < LIMIT else -1

func add_score(initials: String, points: int) -> Error:
	var rank := qualifying_rank(points)
	if rank < 0 or not _valid_initials(initials):
		return ERR_INVALID_PARAMETER
	var updated := entries.duplicate()
	updated.insert(rank, {"initials": initials, "points": points})
	if updated.size() > LIMIT:
		updated.pop_back()

	var file := ConfigFile.new()
	file.set_value("leaderboard", "entries", updated)
	var pending_path := save_path + ".tmp"
	var result := file.save(pending_path)
	if result == OK:
		result = DirAccess.rename_absolute(pending_path, save_path)
	if result == OK:
		entries.assign(updated)
	return result

func _valid_initials(initials: String) -> bool:
	if initials.length() != INITIAL_COUNT:
		return false
	for i in INITIAL_COUNT:
		var letter := initials.unicode_at(i)
		if letter < 65 or letter > 90:
			return false
	return true
