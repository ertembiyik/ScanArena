extends RefCounted

const SCALE := 4


static func measure(
	obj: Dictionary,
	indices: PackedInt32Array,
	origin: Vector2,
	points: PackedVector3Array,
	colors: PackedColorArray
) -> void:
	var r: Rect2 = obj.rect
	if indices.size() < 32 or not r.has_area() or not obj.has("back"):
		return
	var size := Vector2i((r.size * SCALE).ceil()).min(Vector2i(128, 128))
	if mini(size.x, size.y) < 3:
		return
	var bins := PackedVector4Array()
	bins.resize(size.x * size.y)
	var back: Vector2 = obj.back
	var depth := r.size.dot(back.abs())
	var cushions := PackedFloat32Array()
	var rise := PackedFloat32Array()
	var trim := Color(0, 0, 0, 0)
	var doors := Color(0, 0, 0, 0)
	var top := Color(0, 0, 0, 0)
	var lights: Array[PackedVector2Array] = [PackedVector2Array(), PackedVector2Array()]
	var width := back.orthogonal().abs()
	var span := width.dot(r.size)
	for i in indices:
		var p := Vector2(points[i].x, points[i].z) - origin - r.position
		var h: float = points[i].y - obj.height
		var inset := depth * 0.5 - (p - r.size * 0.5).dot(back)
		var c := colors[i]
		if obj.kind == "bed" and inset >= -1.5 and inset < 0.5 and h > 4.8 and h < 8.5:
			var side := (p - r.size * 0.5).dot(width)
			if absf(side) > span * 0.28 and absf(side) < span * 0.5 and c.v < 0.31:
				lights[int(side > 0)].append(Vector2(side, h))
		if not Rect2(Vector2.ZERO, r.size).has_point(p):
			continue
		if absf(h) <= 0.48:
			var cell := Vector2i(p / r.size * Vector2(size)).clamp(
				Vector2i.ZERO, size - Vector2i.ONE
			)
			bins[cell.y * size.x + cell.x] += Vector4(c.r, c.g, c.b, 1)
			top += c
		elif obj.kind == "bed":
			if inset < 0.85 and h > 1.6 and h < 4.2:
				trim += c
			elif inset > 1.6 and inset < minf(depth * 0.4, 7.5) and h > 0.72 and h < 2.2:
				cushions.append(inset)
				rise.append(h)
		elif obj.kind == "counter":
			if inset > depth - 2.2 and h < -0.6 and h > -6.5 and c.v > 0.2:
				trim += c
			elif h > 7.6 and inset > 1.5 and inset < depth - 0.3:
				doors += c
	if trim.a >= 40:
		obj.trim = _dye(trim)
		if obj.kind == "bed" and obj.get("local_scores", {}).get("bed", 0) > 0.8:
			_paired_lights(obj, lights)
	if doors.a >= 40:
		obj.doors = _dye(doors)
	if cushions.size() >= 48:
		cushions.sort()
		rise.sort()
		var spread := cushions[cushions.size() * 9 / 10] - cushions[cushions.size() / 10]
		if spread > 1.0:
			obj.pillow_depth = clampf(spread * 1.55, 3.2, 5.0)
			obj.pillow_center = clampf(
				cushions[cushions.size() / 2], obj.pillow_depth * 0.5 + 0.65, 5.6
			)
			obj.pillow_rise = clampf(rise[rise.size() * 4 / 5], 0.95, 1.95)
	if top.a < 32:
		return
	var tone := _dye(top)
	var field := preload("res://scan_finish.gd")._field(size, bins, tone, 3)
	if field:
		obj.surface = field
		obj.tone = tone


static func _dye(sum: Color) -> Color:
	var tint := sum / sum.a
	tint.v = clampf(tint.v * 1.17, 0.16, 0.98)
	return tint


static func _paired_lights(obj: Dictionary, groups: Array[PackedVector2Array]) -> void:
	var pair := PackedVector2Array()
	for group in groups:
		if group.size() < 4:
			return
		var center := Vector2.ZERO
		for point in group:
			center += point
		center /= group.size()
		for point in group:
			if point.distance_to(center) > 1.3:
				return
		pair.append(center)
	if absf(pair[0].x + pair[1].x) <= 1.2 and absf(pair[0].y - pair[1].y) <= 0.9:
		obj.reading_lights = pair
