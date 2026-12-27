extends RefCounted

enum State { ROAM, SEARCH, DUEL, EVADE }
const REACH := [19.0, 31.0]
const MARKSMAN := 3
const WINDUP := 0.42
const MEMORY_TIME := 2.3
var weapon: int
var windup := 0.0
var state := State.ROAM
var focus := -1
var last_seen := Vector3.ZERO
var destination := Vector3.ZERO
var memory := 0.0
var reaction := 0.0
var think := 0.0
var change := 0.0
var side := 1.0
var volley := 0
var shot := Vector3.ZERO
var _movement := Vector3.ZERO
var _rest := 0.0
var _retreat_in := 0.0
var _last_progress := Vector3.INF
var _progress_in := 0.0
var _incoming := Vector3.ZERO
var _turn_in := 0.0
var _visits := 0
var _dodge_in := 0.0
var _previous := -1
var _aim_point := Vector3.ZERO


func _init(slot: int) -> void:
	weapon = int(slot == MARKSMAN)


func alert(who, origin: Vector3) -> void:
	if state == State.DUEL and _dodge_in <= 0:
		_dodge_in = 1.3
		change = 0
		think = 0
		if windup == 0 and randf() < 0.3:
			who.jump()
	if focus < 0 and state != State.EVADE:
		_incoming = origin
		_turn_in = 0.52


func _observe(who, players) -> int:
	var best := INF
	var pick := -1
	for other in players:
		if other.team == who.team or other.charge == 0:
			continue
		var delta: Vector3 = other.position - who.position
		var distance := delta.length()
		if distance > 29 or (distance > 2.6 and -who.basis.z.dot(delta.normalized()) < 0.34):
			continue
		var score := distance - (3.0 if other.slot == focus else 0.0)
		if other.shield > 0:
			score += 8
		if score < best and who.sees(other):
			best = score
			pick = other.slot
	return pick


func _cover(who) -> Vector3:
	var best := INF
	var spot: Vector3 = who.position
	var grid: AStarGrid2D = who.arena.grid
	var here: Vector2i = who.arena.cell_at(who.position)
	if is_instance_valid(who.arena.pickups):
		for drop in who.arena.pickups.drops:
			if drop.kind != "health" or drop.wait > 0 or drop.position.y > 0.3:
				continue
			var cell: Vector2i = who.arena.cell_at(drop.position)
			if here.distance_squared_to(cell) > 100 or grid.is_point_solid(cell):
				continue
			var path := grid.get_id_path(here, cell)
			if not path.is_empty() and path.size() <= 12 and path.size() * 0.4 < best:
				best = path.size() * 0.4
				spot = drop.position
	for i in 16:
		var probe: Vector3 = (
			who.position + Vector3.RIGHT.rotated(Vector3.UP, i * TAU / 16) * (4 + i % 4)
		)
		var cell: Vector2i = who.arena.cell_at(probe)
		if grid.is_point_solid(cell):
			continue
		var point := grid.get_point_position(cell)
		var candidate := Vector3(point.x, 0, point.y)
		if who.clear_path(last_seen + who.EYE, candidate + who.EYE):
			continue
		var path := grid.get_id_path(here, cell)
		if not path.is_empty() and path.size() < best and path.size() <= 10:
			best = path.size()
			spot = candidate
	return spot


func _patrol(who, ally) -> Vector3:
	var room = who.arena
	var center: Vector3 = room.rally if "rally" in room else Vector3.ZERO
	if center == Vector3.ZERO:
		center = room.starts[0].lerp(room.starts[2], 0.5)
	var opening := _visits == 0
	_visits += 1
	var best := -INF
	var result := center
	var stops: Array[Vector3] = [center]
	for path in room.routes.paths:
		if path.end.distance_to(center) < 19:
			stops.append(path.end)
	if room.pickups:
		for drop in room.pickups.drops:
			if drop.wait <= 0 and drop.position.distance_to(center) < 24:
				stops.append(drop.position)
	for point in stops:
		var distance: float = point.distance_to(who.position)
		if distance < 3 or (opening and point.distance_to(center) > 10):
			continue
		var sight: bool = who.clear_path(point + who.EYE, center + who.EYE)
		if opening and not sight:
			continue
		var score := randf_range(0.0, 3.0) - distance * 0.13
		if opening:
			score += 5 if point == center else 0
		elif point.distance_to(destination) < 2:
			continue
		if ally.charge > 0 and ally.brain:
			score += minf(10.0, point.distance_to(ally.brain.destination)) * 0.34
		if who.slot == MARKSMAN and point.y > 1 and sight:
			score += 6
		if score > best:
			best = score
			result = point
	return result


func _flank(who, contact: Vector3) -> Vector3:
	var grid: AStarGrid2D = who.arena.grid
	var start: Vector2i = who.arena.cell_at(who.position)
	var axis: Vector3 = who.position.direction_to(contact).cross(Vector3.UP).normalized()
	if who.slot == MARKSMAN:
		for path in who.arena.routes.paths:
			var travel: float = who.position.distance_to(path.start)
			if travel > 12 or path.end.distance_to(contact) > REACH[weapon] - 1:
				continue
			if who.clear_path(path.end + who.EYE, contact + who.EYE):
				return path.end
	for offset: float in [5.5, -5.5]:
		var cell: Vector2i = who.arena.cell_at(contact + axis * offset)
		if grid.is_point_solid(cell):
			continue
		var pos := grid.get_point_position(cell)
		var point := Vector3(pos.x, 0, pos.y)
		if (
			point.distance_to(who.position) < 2
			or not who.clear_path(point + who.EYE, contact + who.EYE)
		):
			continue
		var route := grid.get_id_path(start, cell)
		if not route.is_empty() and route.size() < who.position.distance_to(contact) + 10:
			return point
	return contact


func _search(who, ally) -> void:
	if focus >= 0:
		_previous = focus
	focus = -1
	if memory > 0 and who.position.distance_to(last_seen) > 0.9:
		state = State.SEARCH
		destination = last_seen
	elif state != State.ROAM or change <= 0 or who.position.distance_to(destination) < 1:
		state = State.ROAM
		# A teammate can call out a sighting, never grant a firing lock through cover.
		if ally.charge > 0 and ally.brain and ally.brain.state == State.DUEL:
			destination = _flank(who, ally.brain.last_seen)
			change = 1.4
		else:
			destination = _patrol(who, ally)
			change = maxf(4.2, who.position.distance_to(destination) / 4.2)


func _decide(who, players) -> void:
	if state == State.EVADE and change > 0 and who.charge < who.CHARGE:
		if (
			who.position.distance_to(destination) > 0.8
			or not who.clear_path(last_seen + who.EYE, who.position + who.EYE)
		):
			return
	var seen := _observe(who, players)
	if seen == -1:
		_search(who, players[who.slot ^ 1])
		return
	if focus != seen:
		if seen == _previous and memory > MEMORY_TIME - 0.55:
			reaction = 0.12
		else:
			reaction = randf_range(0.22, 0.34) if who.slot == 2 else randf_range(0.33, 0.48)
		_previous = -1
		windup = 0
		volley = 0
		change = 0
	focus = seen
	_turn_in = 0
	last_seen = players[focus].position
	memory = MEMORY_TIME
	if windup < WINDUP - 0.1:
		_aim_point = last_seen + players[focus].velocity.slide(Vector3.UP) * 0.055
	# Break for cover between attacks, never halfway through a burst.
	if (
		who.charge <= 2
		and who.cooldown > 0.28
		and volley == 0
		and who.is_on_floor()
		and who.position.y < 0.3
		and _retreat_in <= 0
	):
		_retreat_in = 3.8
		var cover := _cover(who)
		if cover.distance_to(who.position) > 1:
			state = State.EVADE
			destination = cover
			change = who.HEAL_DELAY + 0.45
			focus = -1
			return
	state = State.DUEL
	if change <= 0:
		side = -side if randf() < 0.8 else side
		change = randf_range(0.8, 1.55)
		_rest = randf_range(0.12, 0.27)
	_movement = _strafe(who, players[who.slot ^ 1])


func _strafe(who, ally) -> Vector3:
	var delta: Vector3 = last_seen - who.position
	delta.y = 0
	var spacing: float = [0.0, 9.0, 4.5, 13.5][who.slot]
	var toward := delta.normalized()
	var forward := toward * clampf((delta.length() - spacing) * 0.31, -0.85, 1.0)
	# Plant to shoot and run between bursts, so each phase is readable and punishable.
	var planted: bool = windup > 0 or (reaction < 0.1 and (volley > 0 or who.cooldown < 0.1))
	var strafe: float = 0.56 if planted else [0.0, 0.95, 0.85, 1.0][who.slot]
	if planted:
		forward *= 0.45
	var cross_step := toward.cross(Vector3.UP) * side * (0.12 if _rest > 0 else strafe)
	var away: Vector3 = who.position - ally.position
	if ally.charge > 0 and away.length() < 2.5:
		away.y = 0
		forward += away.normalized() * (1 - away.length() / 2.5)
	for attempt: int in [1, -1, 0]:
		var motion := (forward + cross_step * attempt).limit_length()
		if who.test_move(who.transform, motion * 1.35):
			continue
		if who.position.y > 0.4:
			var ahead: Vector3 = who.position + motion * 1.5
			if who.clear_path(ahead + Vector3.UP * 0.2, ahead - Vector3.UP * 0.6):
				continue
		if attempt < 0:
			side = -side
		return motion
	return Vector3.ZERO


func step(who, players, dt: float) -> void:
	think -= dt
	memory -= dt
	reaction -= dt
	change -= dt
	_rest -= dt
	_retreat_in -= dt
	_dodge_in -= dt
	if think <= 0:
		_decide(who, players)
		think = randf_range(0.10, 0.16)
	if state != State.DUEL:
		if _turn_in > 0:
			_turn_in -= dt
			_face(who, _incoming - who.position, dt)
			who.walk(Vector3.ZERO, dt)
			return
		who.model.aim_pitch = 0.0
		if state == State.EVADE and who.position.distance_to(destination) <= 0.8:
			_face(who, last_seen - who.position, dt)
			who.walk(Vector3.ZERO, dt)
		else:
			_advance(who, dt)
		return
	var delta: Vector3 = last_seen - who.position
	who.model.aim_pitch = atan2(delta.y, Vector2(delta.x, delta.z).length())
	if delta.length() > REACH[weapon] - 1:
		who.chase(last_seen, dt)
		return
	_face(who, delta, dt)
	who.walk(_movement, dt)


func _advance(who, dt: float) -> void:
	_progress_in -= dt
	if _progress_in <= 0:
		if who.position.distance_to(_last_progress) < 0.48:
			change = 0
			memory = 0
			who.route.clear()
			who.rethink = 0
			if who.is_on_wall():
				who.jump()
		_last_progress = who.position
		_progress_in = 0.7
	who.chase(destination, dt)


func _face(who, delta: Vector3, dt: float) -> void:
	who.rotation.y = rotate_toward(who.rotation.y, atan2(-delta.x, -delta.z), dt * 5.4)


func _can_aim(who, players) -> bool:
	if state != State.DUEL or focus < 0:
		return false
	var target = players[focus]
	var delta: Vector3 = last_seen - who.position
	if target.charge == 0 or target.shield > 0 or delta.length() > REACH[weapon]:
		return false
	var facing: float = -who.basis.z.dot(Vector3(delta.x, 0, delta.z).normalized())
	return facing >= 0.99 and who.sees(target)


func shoot(who, players, dt := 0.0) -> int:
	if who.cooldown > 0 or not _can_aim(who, players):
		windup = 0
		return -1
	if weapon == 1:
		windup += dt
		if windup < WINDUP:
			return -1
		windup = 0
		who.cooldown = randf_range(0.55, 0.76)
	else:
		if reaction > 0:
			return -1
		if volley == 0:
			volley = 3 if who.slot == 2 else randi_range(2, 3)
		volley -= 1
		who.cooldown = randf_range(0.44, 0.66) if volley == 0 else randf_range(0.19, 0.22)
	var spread: float = (0.009 if weapon == 1 else 0.025) + 0.002 * who.velocity.length()
	var cone := Vector2.from_angle(randf() * TAU) * sqrt(randf()) * spread
	var aim: Vector3 = _aim_point - who.position + Vector3.UP - who.EYE
	shot = (aim.normalized() + who.basis.x * cone.x + Vector3.UP * cone.y).normalized()
	return focus
