extends RefCounted

const WIDTH := 64
const HEIGHT := 48
var locations := {}
var cameras: Array[Dictionary] = []
var points := PackedVector3Array()
var colors := PackedColorArray()


func add(frame: Dictionary, view: Dictionary, right: Vector3) -> void:
	var eye: Vector3 = view.eye
	var forward: Vector3 = view.forward
	var lens = frame.get("lens")
	if (
		not lens is Array
		or lens.size() != 4
		or not lens.all(func(n): return n is float and is_finite(n))
	):
		return
	if (
		not right.is_finite()
		or not is_equal_approx(right.length(), 1.0)
		or absf(right.dot(forward)) > 0.01
	):
		return
	if not frame.get("labels") is Dictionary or not frame.get("mask") is String:
		return
	if lens[0] <= 0 or lens[1] <= 0 or frame.mask.length() != WIDTH * HEIGHT * 4 / 3:
		return
	var mask := Marshalls.base64_to_raw(frame.mask)
	if mask.size() != WIDTH * HEIGHT:
		return
	var basis := Basis(right * lens[0], forward.cross(right) * lens[1], forward).transposed()
	cameras.append(
		{
			"view": view,
			"eye": eye,
			"projection": Transform3D(basis, -(basis * eye)),
			"center": Vector2(lens[2], lens[3]),
			"mask": mask,
			"labels": frame.labels
		}
	)


func resolve(objects: Array[Dictionary], origin: Vector2, context) -> void:
	if points.is_empty():
		cameras.clear()
		return
	var matches := {}
	for camera in cameras:
		var groups := _visible(camera)
		for id in groups:
			var hits: Array = groups[id]
			if hits.size() < 14:
				continue
			var labels: Dictionary = camera.labels[str(id)]
			if not labels.is_empty():
				_locate(camera.view, hits, labels)
			var best := -1
			var strength := 0.20
			for i in objects.size():
				var obj := objects[i]
				if obj.get("step", false):
					continue
				var center: Vector2 = obj.rect.get_center() + origin
				var target := Vector3(center.x, obj.height, center.y)
				if target.distance_squared_to(camera.eye) > 40 * 40:
					continue
				var inside := 0
				var footprint := Rect2(obj.rect.position + origin, obj.rect.size).grow(0.4)
				for index in hits:
					var pos := points[index]
					if (
						absf(pos.y - obj.height) < 2.5
						and footprint.has_point(Vector2(pos.x, pos.z))
					):
						inside += 1
				var fraction := float(inside) / hits.size()
				if (
					inside >= 10
					and fraction > strength
					and not context.occluded(camera.eye, target)
				):
					best = i
					strength = fraction
			if best < 0:
				continue
			if not matches.has(best):
				matches[best] = []
			matches[best].append(
				{"hits": hits, "eye": camera.eye, "labels": camera.labels[str(id)]}
			)
	for i in matches:
		_refine(objects[i], matches[i], origin)
	points.clear()
	colors.clear()
	cameras.clear()


func _locate(view: Dictionary, hits: Array, labels: Dictionary) -> void:
	# A small subject must not label every nearby object in the frame.
	var center := Vector3.ZERO
	for axis in 3:
		var coordinates := PackedFloat32Array()
		for index in hits:
			coordinates.append(points[index][axis])
		coordinates.sort()
		center[axis] = coordinates[coordinates.size() / 2]
	var close := 0
	for index in hits:
		var delta := points[index] - center
		if Vector2(delta.x, delta.z).length_squared() < 36:
			close += 1
	if close < hits.size() * 0.6:
		return
	for label in labels:
		if not view.has("focus"):
			view.focus = {}
		if not view.focus.has(label):
			view.focus[label] = []
		view.focus[label].append(center)
		if not locations.has(label):
			locations[label] = []
		locations[label].append({"eye": view.eye, "center": center})


func supports(label: String, target: Vector3) -> bool:
	var nearby: Array = []
	for location in locations.get(label, []):
		var distance: float = target.distance_to(location.center)
		if distance < 6:
			return true
		if distance < 14:
			nearby.append(location)
	for first in nearby:
		for second in nearby:
			if (
				first.center.distance_to(second.center) < 3
				and first.eye.distance_to(second.eye) > 0.5
			):
				return false
	return true


func _visible(camera: Dictionary) -> Dictionary:
	var nearest := PackedInt32Array()
	nearest.resize(WIDTH * HEIGHT)
	nearest.fill(-1)
	var projected: PackedVector3Array = camera.projection * points
	var mask: PackedByteArray = camera.mask
	var center: Vector2 = camera.center
	# A mask pixel belongs to the nearest measured surface along its ray.
	for i in projected.size():
		var p := projected[i]
		if p.z < 1.5 or p.z > 38:
			continue
		var x := floori(p.x / p.z + center.x)
		var y := floori(p.y / p.z + center.y)
		if x < 0 or y < 0 or x >= WIDTH or y >= HEIGHT:
			continue
		var pixel := x + WIDTH * y
		if mask[pixel] and (nearest[pixel] < 0 or p.z < projected[nearest[pixel]].z):
			nearest[pixel] = i
	var groups := {}
	for pixel in nearest.size():
		if nearest[pixel] < 0:
			continue
		var id := mask[pixel]
		if not camera.labels.get(str(id)) is Dictionary:
			continue
		if not groups.has(id):
			groups[id] = []
		groups[id].append(nearest[pixel])
	return groups


func _refine(obj: Dictionary, matches: Array, origin: Vector2) -> void:
	var eyes: Array[Vector3] = []
	var votes := {}
	var seen := {}
	var raised := PackedFloat32Array()
	var samples := PackedFloat32Array()
	var tint := Color(0, 0, 0, 0)
	var footprint := Rect2(obj.rect.position + origin, obj.rect.size)
	for match_data in matches:
		if eyes.any(func(p): return p.distance_to(match_data.eye) < 1.2):
			continue
		var surface_points := []
		for index in match_data.hits:
			var pos := points[index]
			if footprint.has_point(Vector2(pos.x, pos.z)) and absf(pos.y - obj.height) <= 1:
				surface_points.append(index)
		if surface_points.size() < 6:
			continue
		eyes.append(match_data.eye)
		for index in match_data.hits:
			var p := points[index]
			if (
				footprint.grow(1).has_point(Vector2(p.x, p.z))
				and p.y > obj.height + 1
				and p.y < obj.height + 6
			):
				raised.append(p.y - obj.height)
		for label in match_data.labels:
			var score = match_data.labels[label]
			if score is float and score >= 0.18 and score <= 1:
				votes[label] = votes.get(label, Vector2.ZERO) + Vector2(score, 1)
		for index in surface_points:
			if seen.has(index):
				continue
			seen[index] = true
			samples.append(points[index].y)
			tint += colors[index]
	if eyes.size() < 2 or samples.size() < 16:
		return
	obj.mask_views = eyes.size()
	if raised.size() >= 10:
		raised.sort()
		obj.back_height = raised[raised.size() * 9 / 10]
	obj.local_scores = {}
	for label in votes:
		if votes[label].y >= 2:
			obj.local_scores[label] = votes[label].x
	samples.sort()
	var surface := samples[samples.size() / 2]
	var color := tint / samples.size()
	color.v = clampf(color.v * 1.25, 0.18, 0.95)
	obj.color = obj.color.lerp(color, 0.8)
	if samples[samples.size() * 3 / 4] - samples[samples.size() / 4] < 0.55:
		obj.height = snappedf(surface, 0.1)
		# Keep shared edges of adjoining seats snapped together.
		if not obj.seat or obj.table:
			_fit_edges(obj, seen, origin)


func _fit_edges(obj: Dictionary, seen: Dictionary, origin: Vector2) -> void:
	var box: Rect2 = obj.rect
	var center := box.get_center()
	var quadrants := [0, 0, 0, 0]
	var xs := PackedFloat32Array()
	var zs := PackedFloat32Array()
	for index in seen:
		var pos := points[index]
		if absf(pos.y - obj.height) > 0.55:
			continue
		var p := Vector2(pos.x, pos.z) - origin
		quadrants[int(p.x > center.x) + 2 * int(p.y > center.y)] += 1
		xs.append(p.x)
		zs.append(p.y)
	if quadrants.min() < 4:
		return
	xs.sort()
	zs.sort()
	var cut := xs.size() / 40
	var lower := Vector2(xs[cut], zs[cut]) - Vector2.ONE * 0.3
	var upper := Vector2(xs[-cut - 1], zs[-cut - 1]) + Vector2.ONE * 0.3
	# Refine within one half grid cell per side. Unseen edges stay in place.
	for axis in 2:
		if upper[axis] - lower[axis] < maxf(3, box.size[axis] * 0.78):
			continue
		var start := box.position[axis]
		var finish := box.end[axis]
		if lower[axis] > start and lower[axis] - start < 0.75:
			box.position[axis] = lower[axis]
		if upper[axis] < finish and finish - upper[axis] < 0.75:
			finish = upper[axis]
		box.size[axis] = finish - box.position[axis]
	obj.rect = box
