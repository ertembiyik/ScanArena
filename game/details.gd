extends RefCounted

var lit := {}
var dark := {}
var screens: Array[Dictionary] = []


func sample(p: Vector3, rgb: Vector4) -> void:
	if p.y < 7 or p.y > 22.5:
		return
	var cloud := dark
	if rgb.x + rgb.y + rgb.z > 165:
		if rgb.z < rgb.x + 28 or rgb.z < rgb.y + 15:
			return
		cloud = lit
	var key := Vector3i((p / 1.5).floor())
	if not cloud.has(key):
		cloud[key] = []
	cloud[key].append(p)


func fit_screens(origin: Vector2, extent: Vector2i, context) -> void:
	_find_panels(dark, origin, extent, null)
	_find_panels(lit, origin, extent, context)


func _find_panels(cloud: Dictionary, origin: Vector2, extent: Vector2i, context) -> void:
	for start: Vector3i in cloud.keys():
		if not cloud.has(start):
			continue
		var queue := [start]
		var points: Array = []
		while not queue.is_empty():
			var key: Vector3i = queue.pop_back()
			if not cloud.has(key):
				continue
			var group: Array = cloud[key]
			cloud.erase(key)
			if group.size() < 2:
				continue
			points.append_array(group)
			for x in range(-1, 2):
				for y in range(-1, 2):
					for z in range(-1, 2):
						var near := key + Vector3i(x, y, z)
						if cloud.has(near):
							queue.append(near)
		if points.size() >= 90:
			_panel(points, origin, extent, context)


func _panel(points: Array, origin: Vector2, extent: Vector2i, context) -> void:
	var mean := Vector3.ZERO
	for p: Vector3 in points:
		mean += p
	mean /= points.size()
	var axis := Vector2.ZERO
	for p: Vector3 in points:
		var d := p - mean
		axis += Vector2(d.x * d.x - d.z * d.z, 2 * d.x * d.z)
	var yaw := -axis.angle() * 0.5
	var box := AABB(Vector3.ZERO, Vector3.ZERO)
	for p: Vector3 in points:
		box = box.expand((p - mean).rotated(Vector3.UP, -yaw))
	if context:
		# Glare leaves a fringe of stray depth samples around lit displays.
		var depths := PackedFloat32Array()
		for p: Vector3 in points:
			depths.append((p - mean).rotated(Vector3.UP, -yaw).z)
		depths.sort()
		var trim := depths.size() / 20
		box.position.z = depths[trim]
		box.size.z = depths[-trim - 1] - box.position.z
	var size := box.size
	if size.x < 7 or size.x > 25 or size.y < 4 or size.z > 2.1:
		return
	if absf(size.x / size.y - 1.72) > 0.34 or points.size() < size.x * size.y * 1.8:
		return
	var center := mean + box.get_center().rotated(Vector3.UP, yaw) - Vector3(origin.x, 0, origin.y)
	if context and context.votes(mean).get("screen", 0.0) < 0.45:
		return
	if screens.any(func(s): return s.center.distance_to(center) < 4.0):
		return
	if Rect2(Vector2.ZERO, extent).has_point(Vector2(center.x, center.z)):
		screens.append(
			{
				"center": center,
				"yaw": yaw,
				"lit": context != null,
				"size": Vector3(size.x, size.y, 0.36)
			}
		)


func mark_steps(objects: Array[Dictionary]) -> void:
	for middle in objects:
		var r: Rect2 = middle.rect
		if minf(r.size.x, r.size.y) > 4.6 or maxf(r.size.x, r.size.y) < 5.5:
			continue
		var axis := 0 if r.size.x < r.size.y else 1
		var adjacent := {}
		for other in objects:
			var q: Rect2 = other.rect
			var rise: float = other.height - middle.height
			var delta := q.get_center() - r.get_center()
			if absf(rise) < 1.1 or absf(rise) > 2.6 or absf(delta[1 - axis]) > 1.6:
				continue
			if (
				absf(delta[axis]) < 1.9
				or absf(delta[axis]) > 4.7
				or absf(q.size[1 - axis] - r.size[1 - axis]) > 2
			):
				continue
			adjacent[signi(int(delta[axis]))] = other
		if (
			adjacent.size() == 2
			and (adjacent[-1].height - middle.height) * (adjacent[1].height - middle.height) < 0
		):
			for step in [middle, adjacent[-1], adjacent[1]]:
				step.step = true
