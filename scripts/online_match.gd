extends RefCounted

signal send_packet(packet: Dictionary)
signal round_started
signal failed(reason: String)

const Duel = preload("res://scripts/duel.gd")

const VERSION := 1
const RESPONSE_TIMEOUT := 30.0
const MAX_SEQUENCE := 2147483647
const TILE_COLUMNS := 96
const TILE_ROWS := 72
const TILE_Y_OFFSET := 32

# A reliable, ordered data channel carries the guest's requests and the host's accepted shots and snapshots.
var side := -1

var _duel: Duel
var _opening_district := 0
var _session := ""
var _board := 0
var _shot := 0
var _started := false
var _stopped := false
var _ready := false
var _shot_in_progress := false
var _awaiting_shot := false
var _local_next := false
var _guest_next := false
var _pending_state: Dictionary = {}
var _remaining := -1.0

func init(duel: Duel, is_host: bool, opening_district := 0) -> void:
	_duel = duel
	side = 0 if is_host else 1
	_opening_district = posmod(opening_district, Duel.LAYOUTS.size())
	_duel.local_side = side
	_set_ready(false)

func start() -> void:
	if _started or _stopped or _duel == null:
		return
	_started = true
	_remaining = RESPONSE_TIMEOUT
	if side == 0:
		_session = "%08x%08x%08x" % [randi(), randi(), randi()]
		_duel.start(false, 1, _opening_district)
		_new_host_board()
	else:
		_apply_pending_state()

func has_board() -> bool:
	return _board > 0

func can_aim() -> bool:
	return has_board() and _ready and _duel.can_aim()

func can_next() -> bool:
	return has_board() and _ready and not _local_next and _stable() and _duel.phase in ["round", "match"]

func wants_next() -> bool:
	return _local_next

func request_throw() -> bool:
	if not can_aim() or not _valid_aim(_duel.angle, _duel.power):
		return false
	if side == 0:
		_accept_shot(_duel.angle, _duel.power)
	else:
		_awaiting_shot = true
		_set_ready(false)
		_remaining = RESPONSE_TIMEOUT
		_send("shoot", {"shot": _shot + 1, "turn": side, "angle": _duel.angle, "power": _duel.power})
	return true

func request_next() -> bool:
	if not can_next():
		return false
	_local_next = true
	if side == 0:
		_maybe_next_board()
	else:
		_send("next")
	return true

func advance(delta: float) -> void:
	if not _started or _stopped:
		return
	if _remaining >= 0.0:
		_remaining -= delta
		if _remaining <= 0.0:
			_fail("Opponent timed out. Reconnect to play again.")
			return
	if has_board():
		_duel.advance(delta)
	if side == 0:
		if _shot_in_progress and _stable():
			_shot_in_progress = false
			_send_state()
	else:
		_apply_pending_state()

func receive(packet: Dictionary) -> void:
	if _stopped or _duel == null or (side == 0 and not _started):
		return
	var kind: Variant = packet.get("kind")
	if not kind in (["ready", "shoot", "next"] if side == 0 else ["state", "shot"]):
		return
	var session: Variant = packet.get("session")
	if not session is String or session.length() != 24 or (not _session.is_empty() and session != _session):
		return
	if packet.get("v") != VERSION:
		_fail("Different game versions. Reload both devices.")
		return
	if not _whole(packet.get("board"), 1, MAX_SEQUENCE) or not _whole(packet.get("shot"), 0, MAX_SEQUENCE):
		return
	if side == 0:
		if packet.board == _board:
			_receive_from_guest(packet)
	elif kind == "state":
		_receive_state(packet)
	elif _ready or _awaiting_shot:
		_receive_shot(packet)

func _receive_from_guest(packet: Dictionary) -> void:
	match packet.kind:
		"ready":
			if packet.shot == _shot and not _shot_in_progress:
				_set_ready(true)
				_remaining = -1.0
		"shoot":
			if _ready and _duel.phase == "aim" and _duel.turn == 1 and _valid_shot(packet):
				_accept_shot(float(packet.angle), float(packet.power))
		"next":
			if _ready and packet.shot == _shot and _duel.phase in ["round", "match"]:
				_guest_next = true
				_maybe_next_board()

func _receive_shot(packet: Dictionary) -> void:
	if packet.board != _board or _duel.phase != "aim" or not _valid_shot(packet):
		return
	_awaiting_shot = false
	_remaining = RESPONSE_TIMEOUT
	_begin_shot(float(packet.angle), float(packet.power))

func _receive_state(packet: Dictionary) -> void:
	if not _pending_state.is_empty() or packet.shot != _shot:
		return
	var first_board: bool = not has_board() and packet.board == 1
	var next_board: bool = has_board() and packet.board == _board + 1 and _local_next
	var settled_shot: bool = packet.board == _board and _shot_in_progress
	if not (first_board or next_board or settled_shot):
		return
	var data := _decode_state(packet.get("data"))
	if data.is_empty():
		_fail("Invalid match state. Start a new match.")
		return
	if first_board or next_board:
		var expected_level := _duel.round_number + 1 if next_board and _duel.phase == "round" else 1
		if data.level != expected_level or data.phase != "aim":
			_fail("Level out of sync. Start a new match.")
			return
	elif data.level != _duel.round_number or data.district != _duel.first_district:
		return
	_pending_state = {"board": int(packet.board), "session": packet.session, "data": data}
	_apply_pending_state()

func _apply_pending_state() -> void:
	# The guest plays the accepted throw to completion before replacing its predicted board.
	if not _started or _pending_state.is_empty() or (has_board() and not _stable()):
		return
	var new_board: bool = _pending_state.board != _board
	_board = _pending_state.board
	_session = _pending_state.session
	_restore_state(_pending_state.data, new_board)
	_pending_state.clear()
	_shot_in_progress = false
	_remaining = -1.0
	_set_ready(true)
	if new_board:
		_local_next = false
		round_started.emit()
	_send("ready")

func _accept_shot(angle: float, power: float) -> void:
	_begin_shot(angle, power)
	_send("shot", {"turn": _duel.turn, "angle": angle, "power": power})

func _begin_shot(angle: float, power: float) -> void:
	_shot += 1
	_shot_in_progress = true
	_set_ready(false)
	_duel.angle = angle
	_duel.power = power
	_duel.accumulator = 0.0
	_duel.throw()

func _maybe_next_board() -> void:
	if not (_local_next and _guest_next):
		return
	if _duel.phase == "match":
		_duel.start(false, 1, _opening_district)
	else:
		_duel.round_number += 1
		_duel.new_round()
	_new_host_board()

func _new_host_board() -> void:
	_board += 1
	_local_next = false
	_guest_next = false
	_duel.local_side = side
	_set_ready(false)
	round_started.emit()
	_send_state()

func _send_state() -> void:
	_remaining = RESPONSE_TIMEOUT
	_send("state", {"data": _capture_state()})

func _send(kind: String, values: Dictionary = {}) -> void:
	var packet := {"v": VERSION, "session": _session, "kind": kind, "board": _board, "shot": _shot}
	packet.merge(values, true)
	send_packet.emit(packet)

func _set_ready(ready: bool) -> void:
	_ready = ready
	_duel.online_waiting = not ready

func _stable() -> bool:
	return _duel.phase in ["aim", "round", "match"] and _duel.slow <= 0.0 and not _duel.is_falling(0) and not _duel.is_falling(1)

func _fail(reason: String) -> void:
	_stopped = true
	_set_ready(false)
	failed.emit(reason)

func _valid_shot(packet: Dictionary) -> bool:
	return packet.shot == _shot + 1 and _whole(packet.get("turn"), _duel.turn, _duel.turn) \
		and _valid_aim(packet.get("angle"), packet.get("power"))

func _valid_aim(angle: Variant, power: Variant) -> bool:
	return _number(angle, Duel.MIN_ANGLE, Duel.MAX_ANGLE) and _number(power, Duel.MIN_POWER, Duel.MAX_POWER)

func _capture_state() -> Dictionary:
	var holes := PackedByteArray()
	for cell: Vector2i in _duel.holes:
		if not _duel.terrain.has(cell):
			continue
		var index := (cell.y + TILE_Y_OFFSET) * TILE_COLUMNS + cell.x
		holes.append(index & 255)
		holes.append(index >> 8)
	var crates: Array = []
	for crate in _duel.upgrades:
		crates.append([crate.at.x, crate.at.y, crate.kind])
	return {
		"district": _duel.first_district, "level": _duel.round_number, "wind": _duel.wind,
		"players": _encode_positions(_duel.players), "gates": _encode_positions(_duel.gates), "crates": crates,
		"holes": "" if holes.is_empty() else Marshalls.raw_to_base64(holes), "perched": _duel.perched.duplicate(), "breach": _duel.breach_stage,
		"score": _duel.score.duplicate(), "hearts": _duel.hearts.duplicate(), "upgrades": _duel.active_upgrades.duplicate(),
		"angles": _duel.last_angles.duplicate(), "powers": _duel.last_powers.duplicate(), "turn": _duel.turn,
		"phase": _duel.phase, "winner": _duel.point_winner, "fallen": _duel.fallen_fighter,
	}

func _decode_state(value: Variant) -> Dictionary:
	if not value is Dictionary:
		return {}
	if not _whole(value.get("district"), 0, Duel.LAYOUTS.size() - 1) or not _whole(value.get("level"), 1, Duel.BEST_OF_LEVELS) \
		or not _number(value.get("wind"), -38.0, 38.0) or not _whole(value.get("breach"), 0, 2) \
		or not _whole(value.get("turn"), 0, 1) or not _whole(value.get("winner"), -1, 1) \
		or not _whole(value.get("fallen"), -1, 1) or not value.get("phase") in ["aim", "round", "match"]:
		return {}
	if not _number_pair(value.get("score"), 0, Duel.LEVELS_TO_WIN, true) or not _number_pair(value.get("hearts"), 0, Duel.MAX_HEARTS, true) \
		or not _number_pair(value.get("upgrades"), 0, Duel.Upgrade.MEGA | Duel.Upgrade.CLUSTER, true) \
		or not _number_pair(value.get("angles"), Duel.MIN_ANGLE, Duel.MAX_ANGLE) or not _number_pair(value.get("powers"), Duel.MIN_POWER, Duel.MAX_POWER):
		return {}
	var completed: bool = value.phase != "aim"
	var total: int = int(value.score[0]) + int(value.score[1])
	if completed != (value.winner >= 0) or total != int(value.level) - (0 if completed else 1):
		return {}
	var perched: Variant = value.get("perched")
	if not perched is Array or perched.size() != 2 or not perched[0] is bool or not perched[1] is bool:
		return {}
	var players: Variant = value.get("players")
	var gates: Variant = value.get("gates")
	var crates: Variant = value.get("crates")
	if not players is Array or players.size() != 2 or not gates is Array or gates.size() > 2 or not crates is Array or crates.size() > 2:
		return {}
	for point in players:
		if not _valid_position(point, 2, Duel.FALL_LIMIT + Duel.FIGHTER_HEIGHT):
			return {}
	for point in gates:
		if not _valid_position(point, 2, Duel.SIZE.y):
			return {}
	for point in crates:
		if not _valid_position(point, 3, Duel.SIZE.y) or not _whole(point[2], Duel.Upgrade.MEGA, Duel.Upgrade.CLUSTER):
			return {}
	var holes: Variant = value.get("holes")
	if not holes is String or holes.length() > ceili(TILE_COLUMNS * TILE_ROWS * 2.0 / 3.0) * 4 or holes.length() % 4 != 0:
		return {}
	var packed := PackedByteArray() if holes.is_empty() else Marshalls.base64_to_raw(holes)
	if (not holes.is_empty() and packed.is_empty()) or packed.size() % 2 != 0:
		return {}
	var restored: Dictionary = value.duplicate()
	restored.holes = packed
	return restored

func _restore_state(data: Dictionary, new_board: bool) -> void:
	if new_board:
		_duel.solo = false
		_duel.first_district = int(data.district)
		_duel.round_number = int(data.level)
		_duel.new_round(false)
	_duel.players.assign(_decode_positions(data.players))
	_duel.gates.assign(_decode_positions(data.gates))
	_duel.upgrades.clear()
	for crate in data.crates:
		_duel.upgrades.append({"at": Vector2(crate[0], crate[1]), "kind": int(crate[2])})
	_duel.holes.clear()
	for i in range(0, data.holes.size(), 2):
		var index: int = data.holes.decode_u16(i)
		var cell := Vector2i(index % TILE_COLUMNS, floori(float(index) / TILE_COLUMNS) - TILE_Y_OFFSET)
		if _duel.terrain.has(cell):
			_duel.holes[cell] = true
	_duel.projectiles.clear()
	_duel.fall_speed = [0.0, 0.0]
	_duel.accumulator = 0.0
	_duel.countdown = 0.0
	_duel.slow = 0.0
	_duel.wind = float(data.wind)
	_duel.perched.assign(data.perched)
	_duel.breach_stage = int(data.breach)
	_duel.score = [int(data.score[0]), int(data.score[1])]
	_duel.hearts = [int(data.hearts[0]), int(data.hearts[1])]
	_duel.active_upgrades.assign([int(data.upgrades[0]), int(data.upgrades[1])])
	_duel.last_angles.assign(data.angles)
	_duel.last_powers.assign(data.powers)
	_duel.turn = int(data.turn)
	_duel.angle = _duel.last_angles[_duel.turn]
	_duel.power = _duel.last_powers[_duel.turn]
	_duel.phase = data.phase
	_duel.point_winner = int(data.winner)
	_duel.fallen_fighter = int(data.fallen)
	_duel.message = ""
	if _duel.point_winner >= 0:
		_duel.message = _duel.fighter_name(_duel.point_winner) + (" WINS!" if _duel.phase == "match" else " WINS THE LEVEL!")

func _encode_positions(positions: Array[Vector2]) -> Array:
	var encoded: Array = []
	for point in positions:
		encoded.append([point.x, point.y])
	return encoded

func _decode_positions(encoded: Array) -> Array[Vector2]:
	var positions: Array[Vector2] = []
	for point in encoded:
		positions.append(Vector2(point[0], point[1]))
	return positions

func _valid_position(value: Variant, size: int, max_y: float) -> bool:
	return value is Array and value.size() == size and _number(value[0], 0, Duel.SIZE.x) and _number(value[1], 0, max_y)

func _number_pair(value: Variant, low: float, high: float, integers := false) -> bool:
	if not value is Array or value.size() != 2:
		return false
	if integers:
		return _whole(value[0], low, high) and _whole(value[1], low, high)
	return _number(value[0], low, high) and _number(value[1], low, high)

func _whole(value: Variant, low: float, high: float) -> bool:
	return _number(value, low, high) and floorf(float(value)) == float(value)

func _number(value: Variant, low: float, high: float) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value) >= low and float(value) <= high
