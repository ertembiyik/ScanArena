extends RefCounted

var instances := preload("res://scan_instances.gd").new()
var views: Array[Dictionary] = []
var mirrors: Array[Dictionary] = []
var _features := {}
var _barriers: Array[AABB] = []


func read(path: String, rotation: Basis, floor_y: float) -> void:
	var files := DirAccess.get_files_at(path)
	for name in files:
		if not name.begins_with("camera-"):
			continue
		if name.ends_with(".vision.json"):
			if name.replace(".vision.json", ".objects.json") in files:
				continue
		elif not name.ends_with(".objects.json"):
			continue
		var file := FileAccess.open(path.path_join(name), FileAccess.READ)
		if not file or file.get_length() > 1048576:
			continue
		var frames = JSON.parse_string(file.get_as_text())
		if not frames is Array:
			continue
		for frame in frames:
			if not frame is Dictionary or not frame.get("scores") is Dictionary:
				continue
			var eye := _vector(frame.get("eye"))
			var forward := _vector(frame.get("forward"))
			if (
				not eye.is_finite()
				or eye.length() > 100
				or not is_equal_approx(forward.length(), 1.0)
			):
				continue
			var pos := (rotation * eye - Vector3.UP * floor_y) * 10
			var view := {"eye": pos, "forward": rotation * forward, "scores": frame.scores}
			views.append(view)
			var segment = frame.get("segmentation")
			if segment is Dictionary:
				instances.add(segment, view, rotation * _vector(segment.get("right")))


func _vector(values: Variant) -> Vector3:
	if values is Array and values.size() == 3 and values.all(func(x): return x is float):
		return Vector3(values[0], values[1], values[2])
	return Vector3.INF


func set_walls(walls: Array[Rect2], origin: Vector2) -> void:
	for wall in walls:
		var p := wall.position + origin
		_barriers.append(AABB(Vector3(p.x, 0, p.y), Vector3(wall.size.x, 28, wall.size.y)))


func votes(point: Vector3) -> Dictionary:
	var totals := {}
	var counts := {}
	for view in views:
		var ray: Vector3 = point - view.eye
		if ray.length_squared() > 35 * 35:
			continue
		var weight := clampf((ray.normalized().dot(view.forward) - 0.8) * 5, 0, 1)
		if weight <= 0.0 or view.scores.is_empty():
			continue
		if occluded(view.eye, point):
			continue
		for label in view.scores:
			if view.has("focus") and view.focus.has(label):
				var centers: Array = view.focus[label]
				if not centers.any(func(p): return p.distance_to(point) < 6):
					continue
			var score = view.scores[label]
			if score is float and score >= 0.18 and score <= 1.0:
				totals[label] = totals.get(label, 0.0) + weight * score
				counts[label] = counts.get(label, 0) + 1
	for label in totals.keys():
		if counts[label] < 2:
			totals.erase(label)
	return totals


func occluded(eye: Vector3, point: Vector3) -> bool:
	for wall in _barriers:
		if not wall.grow(1.6).has_point(point) and wall.intersects_segment(eye, point) != null:
			return true
	return false


func sample(cell: Vector2i, y: float, label: int, area: float) -> void:
	if views.is_empty() or y < 2 or y > 12 or label not in [4, 5]:
		return
	var key := Vector4i(cell.x, cell.y, roundi(y), label)
	_features[key] = _features.get(key, 0.0) + area


func trim_reflections(upper: Dictionary, layers: Array, cell_size: float) -> void:
	if views.size() < 4 or _features.size() < 30:
		_features.clear()
		return
	# Only consider long wall lines outside the entire camera path.
	for axis in 2:
		var lo := INF
		var hi := -INF
		for view in views:
			var p: float = view.eye[axis * 2] / cell_size
			lo = minf(lo, p)
			hi = maxf(hi, p)
		var lines := {}
		for key: Vector2i in upper:
			if upper[key] > 2.0:
				lines[key[axis]] = lines.get(key[axis], 0) + 1
		for side in [-1, 1]:
			var best := 0.0
			var plane := 0
			for line: int in lines:
				if lines[line] < 12:
					continue
				var edge: int = line + (1 if side < 0 else 0)
				if (edge - (lo if side < 0 else hi)) * side < 0.75:
					continue
				var score := _reflection_score(axis, edge, side)
				if score > best:
					best = score
					plane = edge
			if best == 0:
				continue
			mirrors.append({"axis": axis, "side": side, "edge": plane})
			for layer in layers:
				for key: Vector2i in layer.keys():
					if (key[axis] + 0.5 - plane) * side > 0.0:
						layer.erase(key)
	_features.clear()


func _reflection_score(axis: int, plane: int, side: int) -> float:
	var area := 0.0
	var match_area := 0.0
	var span := {}
	var levels := {}
	for key: Vector4i in _features:
		if (key[axis] + 0.5 - plane) * side < 3:
			continue
		var amount := minf(_features[key], 2.25)
		area += amount
		var other := key
		other[axis] = 2 * plane - 1 - key[axis]
		for shift in [0, -1, 1]:
			var near := other
			near[axis] += shift
			if _features.has(near):
				match_area += amount
				span[key[1 - axis]] = true
				levels[key.z] = true
				break
	if span.size() < 6 or levels.size() < 3 or match_area < maxf(22, area * 0.52):
		return 0.0
	return match_area
