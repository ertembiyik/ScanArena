extends RefCounted

const EYE := preload("res://runner.gd").EYE
const DIRECTIONS := [
	Vector2i.LEFT,
	Vector2i.RIGHT,
	Vector2i.UP,
	Vector2i.DOWN,
	Vector2i(1, 1),
	Vector2i(-1, 1),
	Vector2i(1, -1),
	Vector2i(-1, -1)
]


static func _floor(point: Vector2) -> Vector3:
	return Vector3(point.x, 0, point.y)


static func clear_view(room, a: Vector3, b: Vector3) -> bool:
	for obstacle: AABB in room.obstacles:
		if obstacle.intersects_segment(a + EYE, b + EYE) != null:
			return false
	return true


static func _space(grid: AStarGrid2D, cell: Vector2i) -> int:
	var exits := 0
	for d: Vector2i in DIRECTIONS:
		for radius in range(1, 6):
			var test := cell + d * radius
			if not grid.is_in_boundsv(test) or grid.is_point_solid(test):
				break
			exits += 1
	return exits


static func _sites(room, cells: Array[Vector2i]) -> Array:
	var sites := []
	var stride := maxi(1, ceili(cells.size() / 4000.0))
	var overhead: Array[AABB] = room.obstacles.filter(
		func(b: AABB): return b.position.y > 1.7 and b.position.y < 14
	)
	for i in range(0, cells.size(), stride):
		var c := cells[i]
		var p := _floor(room.grid.get_point_position(c))
		var score := float(_space(room.grid, c))
		for box in overhead:
			if box.grow(1.0).has_point(Vector3(p.x, box.position.y, p.z)):
				score -= 100
				break
		sites.append({"p": p, "score": score})
	sites.sort_custom(func(a, b): return a.score > b.score)
	return sites


static func _teams(sites: Array, spacing := 6) -> Array:
	var teams := []
	var taken := {}
	for site in sites:
		var p: Vector3 = site.p
		var bucket := Vector2i(p.x / spacing, p.z / spacing)
		if taken.has(bucket):
			continue
		var best := -INF
		var pair := {}
		for other in sites:
			if other.score < best:
				break
			var dist := p.distance_to(other.p)
			if dist < 3.6:
				continue
			var score: float = other.score - absf(dist - 6) * 3
			if score > best:
				best = score
				pair = {"p": p, "ally": other.p, "quality": site.score + score}
		if not pair.is_empty():
			teams.append(pair)
			taken[bucket] = true
		if teams.size() >= 64:
			break
	return teams


static func _layouts(teams: Array) -> Array:
	var layouts := []
	for i in teams.size():
		var a: Dictionary = teams[i]
		for j in range(i + 1, teams.size()):
			var b: Dictionary = teams[j]
			var d: float = a.p.distance_to(b.p)
			if (
				minf(
					minf(d, a.ally.distance_to(b.ally)),
					minf(a.p.distance_to(b.ally), a.ally.distance_to(b.p))
				)
				< 3.5
			):
				continue
			var score: float = (a.quality + b.quality) * 0.5 - absf(d - 55)
			layouts.append({"a": a, "b": b, "score": score})
	layouts.sort_custom(func(a, b): return a.score > b.score)
	return layouts


static func _evaluate(room, plan: Dictionary) -> float:
	var a: Dictionary = plan.a
	var b: Dictionary = plan.b
	var score: float = plan.score
	# An open route and a clear shot are different tests at runner height.
	for x in [a.p, a.ally]:
		for y in [b.p, b.ally]:
			if clear_view(room, x, y):
				score -= 120
	var route: PackedVector2Array = room.grid.get_point_path(room.cell_at(a.p), room.cell_at(b.p))
	if route.is_empty():
		return -INF
	var distance := 0.0
	for k in range(1, route.size()):
		distance += route[k - 1].distance_to(route[k])

	# Bots running at 5.9 units per second reach the midpoint in about five seconds.
	score -= absf(distance - 60) * 1.7
	var middle := route[route.size() >> 1]
	score += _space(room.grid, Vector2i(middle)) * 0.5
	var approach := mini(15, route.size() >> 1)
	if clear_view(room, _floor(route[approach]), _floor(route[-1 - approach])):
		score -= 12
	plan.rally = _floor(middle)
	return score


static func _headroom(room, origin: Vector3, target: Vector3) -> int:
	var yaw := facing(room, origin, target)
	var blocked := 0
	for offset: float in [-0.6, 0.0, 0.6]:
		var tip := origin + Vector3.UP * 10 + Vector3.FORWARD.rotated(Vector3.UP, yaw + offset) * 10
		for box: AABB in room.obstacles:
			if box.position.y > 1.7 and box.intersects_segment(origin + EYE, tip) != null:
				blocked += 1
				break
	return blocked


static func opening(room, cells: Array[Vector2i]) -> void:
	var sites := _sites(room, cells)
	var layouts := _layouts(_teams(sites))
	if layouts.is_empty():
		layouts = _layouts(_teams(sites, 1))
	var top := -INF
	for plan: Dictionary in layouts.slice(0, 48):
		var score := _evaluate(room, plan)
		if score > top:
			top = score
			room.starts = [plan.a.p, plan.a.ally, plan.b.p, plan.b.ally]
			room.rally = plan.rally
	if room.starts.is_empty():
		return
	var blue: Vector3 = room.starts[0]
	var orange: Vector3 = room.starts[2]
	if _headroom(room, blue, orange) > _headroom(room, orange, blue):
		room.starts = room.starts.slice(2) + room.starts.slice(0, 2)
	room.returns = [room.starts.slice(0, 2), room.starts.slice(2)]
	for team in 2:
		var options: Array = room.returns[team]
		var home: Vector3 = options[0]
		for site in sites:
			var p: Vector3 = site.p
			if (
				site.score < 0
				or home.distance_to(p) > 32
				or home.distance_to(p) > p.distance_to(room.starts[2 - 2 * team])
			):
				continue
			if (
				not options.any(func(other: Vector3): return other.distance_to(p) < 11)
				and p.distance_to(room.rally) > 10
				and room.grid.get_id_path(room.cell_at(p), room.cell_at(home)).size() <= 40
			):
				options.append(p)
			if options.size() >= 5:
				break


static func facing(room, from: Vector3, target: Vector3) -> float:
	var start: Vector2i = room.cell_at(from)
	var route: PackedVector2Array = room.grid.get_point_path(start, room.cell_at(target))
	var aim := target - from
	for i in range(mini(16, route.size() - 1), 0, -1):
		var step := _floor(route[i])
		if clear_view(room, from, step):
			aim = step - from
			break
	return atan2(-aim.x, -aim.z)
