extends SceneTree

const Duel = preload("res://scripts/duel.gd")
const OnlineMatch = preload("res://scripts/online_match.gd")

var host_duel := Duel.new()
var guest_duel := Duel.new()
var host := OnlineMatch.new()
var guest := OnlineMatch.new()
var to_host: Array[Dictionary] = []
var to_guest: Array[Dictionary] = []

func _initialize() -> void:
	host.send_packet.connect(func(packet: Dictionary) -> void: to_guest.append(_json_copy(packet)))
	guest.send_packet.connect(func(packet: Dictionary) -> void: to_host.append(_json_copy(packet)))
	host.init(host_duel, true, 2)
	guest.init(guest_duel, false)
	host.start()
	assert(host.has_board() and not host.can_aim())
	var initial := to_guest[0].duplicate(true)
	_deliver_guest()
	assert(not guest.has_board(), "Opening state waits for the receiver to start")
	guest.start()
	assert(guest.has_board() and not guest.can_aim())
	_deliver_host()
	assert(host.can_aim() and not guest.can_aim() and not guest_duel.can_aim())
	assert(host_duel.district == 2 and _same_board())

	var spoof := {"v": initial.v, "session": initial.session, "kind": "shoot", "board": initial.board,
		"shot": 1, "turn": 0, "angle": 44.0, "power": 80.0}
	host.receive(spoof)
	assert(host.can_aim() and host_duel.projectiles.is_empty(), "A guest may not throw as Pink")
	host_duel.angle = 15.0
	host_duel.power = 20.0
	assert(host.request_throw() and not host.request_throw() and not guest.request_throw())
	var accepted := to_guest[0].duplicate(true)
	_deliver_guest()
	guest.receive(accepted)
	assert(guest_duel.projectiles.size() == 1, "A replay must not launch a second projectile")
	for tick in 450:
		host.advance(1.0 / 60.0)
		if not to_guest.is_empty():
			break
	assert(not to_guest.is_empty())
	_deliver_guest()
	assert(guest_duel.phase == "flight" and not guest.can_aim(), "Host state must wait until guest animation finishes")
	_pump_until_idle()
	assert(guest.can_aim() and guest_duel.can_aim() and _same_board() and not host.can_aim())

	for invalid in [{"angle": 86.0}, {"power": -4.0}, {"turn": 0}, {"shot": 1}, {"board": 2}, {"session": "000000000000000000000000"}]:
		var forged := spoof.duplicate()
		forged.merge({"shot": 2, "turn": 1}, true)
		forged.merge(invalid, true)
		host.receive(forged)
		assert(host_duel.phase == "aim" and host_duel.projectiles.is_empty(), "Reject stale or invalid guest shots")
	guest_duel.angle = 15.0
	guest_duel.power = 20.0
	assert(guest.request_throw() and not guest.request_throw() and not guest_duel.can_aim())
	var requested := to_host[0].duplicate(true)
	_deliver_host()
	host.receive(requested)
	assert(host_duel.phase == "flight" and host_duel.projectiles.size() == 1)
	_deliver_guest()
	_pump_until_idle()
	assert(host.can_aim() and _same_board())

	var winners := [0, 1, 0, 1, 0]
	for level in winners.size():
		assert(host_duel.round_number == level + 1 and _same_board())
		var active := host if host_duel.turn == 0 else guest
		var acting_duel := host_duel if active == host else guest_duel
		acting_duel.angle = 15.0
		acting_duel.power = 20.0
		assert(active.request_throw())
		_exchange()
		# Force a host-side knockout so the guest's own flight instead predicts an ordinary miss.
		var winner: int = winners[level]
		host_duel.hearts[1 - winner] = 0
		host_duel._finish_level(winner)
		_pump_until_idle()
		assert(_same_board() and guest_duel.point_winner == winner, "Host score and winning result replace guest prediction")
		assert(host.can_next() and guest.can_next())
		var first := host if level % 2 == 0 else guest
		var second := guest if first == host else host
		assert(first.request_next() and first.wants_next() and not first.can_next())
		_exchange()
		assert(host_duel.round_number == level + 1, "Both sides must be ready before proceeding")
		assert(second.request_next())
		_pump_until_idle()
		assert(_same_board())
	assert(host_duel.round_number == 1 and host_duel.score == [0, 0] and host.can_aim())
	guest.receive(initial)
	assert(_same_board(), "An old opening snapshot cannot rewind the rematch")

	var waiting := OnlineMatch.new()
	var failures: Array[String] = []
	waiting.failed.connect(func(reason: String) -> void: failures.append(reason))
	waiting.init(Duel.new(), false)
	waiting.start()
	waiting.advance(31.0)
	assert(failures.size() == 1 and not waiting.can_aim(), "An unresponsive connection times out with a notice")
	var version_mismatch := OnlineMatch.new()
	version_mismatch.failed.connect(func(reason: String) -> void: failures.append(reason))
	version_mismatch.init(Duel.new(), false)
	version_mismatch.start()
	initial.v += 1
	version_mismatch.receive(initial)
	assert(failures.size() == 2 and not version_mismatch.has_board(), "A protocol mismatch gets a reload notice")
	print("Online board synchronization, live shots, input validation, best-of-five and rematch passed.")
	quit()

func _json_copy(packet: Dictionary) -> Dictionary:
	return JSON.parse_string(JSON.stringify(packet))

func _deliver_host() -> void:
	while not to_host.is_empty():
		host.receive(to_host.pop_front())

func _deliver_guest() -> void:
	while not to_guest.is_empty():
		guest.receive(to_guest.pop_front())

func _exchange() -> void:
	_deliver_host()
	_deliver_guest()

func _pump_until_idle() -> void:
	for tick in 1500:
		_exchange()
		host.advance(1.0 / 60.0)
		guest.advance(1.0 / 99.0)
		if to_host.is_empty() and to_guest.is_empty() and not host_duel.online_waiting and not guest_duel.online_waiting:
			return
	assert(false, "The two simulations failed to reach a common turn boundary")

func _same_board() -> bool:
	if host_duel.district != guest_duel.district or host_duel.round_number != guest_duel.round_number \
		or host_duel.phase != guest_duel.phase or host_duel.turn != guest_duel.turn or host_duel.players != guest_duel.players \
		or host_duel.wind != guest_duel.wind or host_duel.gates != guest_duel.gates or host_duel.upgrades != guest_duel.upgrades \
		or host_duel.score != guest_duel.score or host_duel.hearts != guest_duel.hearts or host_duel.breach_stage != guest_duel.breach_stage \
		or host_duel.active_upgrades != guest_duel.active_upgrades:
		return false
	for cell in host_duel.terrain:
		if host_duel.holes.has(cell) != guest_duel.holes.has(cell):
			return false
	return true
