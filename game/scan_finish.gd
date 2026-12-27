extends RefCounted

const FLOOR_SCALE := 2
const PATCH := 4.0
var floor_map: Image
var grain: Image
var wall_map: Image
var points := PackedVector3Array()
var colors := PackedColorArray()


func measure(path: String, survey) -> void:
	if points.is_empty():
		return
	var size: Vector2i = survey.extent
	var origin := Vector3(survey._origin.x, 0, survey._origin.y)
	var floor_bins := PackedVector4Array()
	floor_bins.resize(size.x * size.y * FLOOR_SCALE * FLOOR_SCALE)
	var walls := PackedVector4Array()
	walls.resize(size.x * size.y)
	var bounds := Rect2(Vector2.ZERO, size)
	for i in points.size():
		var p := points[i] - origin
		var at := Vector2(p.x, p.z)
		if not bounds.has_point(at):
			continue
		var c := colors[i]
		var sample := Vector4(c.r, c.g, c.b, 1)
		if absf(p.y) <= 0.38:
			var bin := Vector2i(at * FLOOR_SCALE)
			floor_bins[bin.x + bin.y * size.x * FLOOR_SCALE] += sample
		elif p.y >= 16.0:
			var cell := Vector2i(((at + survey._origin) / survey.CELL).floor())
			if survey._partitions.get(cell, 0.0) >= 2:
				walls[int(p.x) + int(p.z) * size.x] += sample
	floor_map = _field(size * FLOOR_SCALE, floor_bins, survey.floor_tint, 2)
	wall_map = _field(size, walls, Color("eadacc"), 3)
	_photos(path, survey, origin)


static func _field(size: Vector2i, bins: PackedVector4Array, fallback: Color, blur: int) -> Image:
	var field := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGBA8)
	var total := 0
	for i in bins.size():
		var sample := bins[i]
		if sample.w == 0:
			continue
		var rgb := sample / sample.w
		var tint := Color(rgb.x, rgb.y, rgb.z)
		tint.v = clampf(tint.v * 1.14, 0.13, 0.96)
		field.set_pixel(i % size.x, i / size.x, tint)
		total += 1
	if total < 32:
		return null
	# Average premultiplied colour and observation density together across holes.
	field.resize(size.x / blur, size.y / blur, Image.INTERPOLATE_TRILINEAR)
	for y in field.get_height():
		for x in field.get_width():
			var value := field.get_pixel(x, y)
			var confidence := smoothstep(0.025, 0.42, value.a)
			var color := value / value.a if value.a > 0 else fallback
			color.a = confidence
			field.set_pixel(x, y, color)
	field.generate_mipmaps()
	return field


func _photos(path: String, survey, origin: Vector3) -> void:
	var file := FileAccess.open(path.path_join("transforms.json"), FileAccess.READ)
	if not file or file.get_length() > 1048576:
		return
	var meta = JSON.parse_string(file.get_as_text())
	if not meta is Dictionary or not meta.get("frames") is Array:
		return
	var cameras: Array[Dictionary] = []
	for frame in meta.frames.slice(0, 48):
		var camera := _camera(frame, survey._rotation, origin + Vector3.UP * survey._floor_y * 10)
		if not camera.is_empty():
			cameras.append(camera)
	for obj in survey.objects:
		if obj.has("surface"):
			_pattern(path, cameras, survey, obj, origin)
	if floor_map:
		grain = _floor_patch(path, cameras, survey)
	for screen in survey.details.screens.slice(0, 4):
		if not screen.lit:
			continue
		var right := Vector3.RIGHT.rotated(Vector3.UP, screen.yaw)
		var across: Vector3 = right * screen.size.x * 0.82
		var down: Vector3 = Vector3.DOWN * screen.size.y * 0.82
		var candidates := []
		for cam in cameras:
			var dir: Vector3 = cam.eye - screen.center
			var angle := absf(dir.normalized().dot(right.cross(Vector3.UP)))
			if angle < 0.32 or dir.length() > 45:
				continue
			if survey.context.occluded(cam.eye + origin, screen.center + origin):
				continue
			if _covers(cam, screen.center, across, down):
				candidates.append([angle / maxf(dir.length_squared(), 1), cam])
		candidates.sort_custom(func(a, b): return a[0] > b[0])
		for candidate in candidates.slice(0, 3):
			var photo := _rectify(
				path, candidate[1], screen.center, across, down, Vector2i(160, 90)
			)
			if photo and _matches_display(photo):
				screen.photo = photo
				break


func _calibrated(frame: Dictionary, matrix: Variant) -> bool:
	if not matrix is Array or matrix.size() != 4:
		return false
	for row in matrix:
		if not row is Array or row.size() != 4:
			return false
		for v in row:
			if not v is float or not is_finite(v) or absf(v) > 100:
				return false
	for key in ["fl_x", "fl_y", "cx", "cy", "w", "h"]:
		if not frame.get(key) is float or not is_finite(frame[key]) or frame[key] <= 0:
			return false
	if (
		frame.w != 640
		or frame.h != 480
		or frame.cx > 640
		or frame.cy > 480
		or maxf(frame.fl_x, frame.fl_y) > 2000
	):
		return false
	return true


func _camera(frame: Variant, rotation: Basis, offset: Vector3) -> Dictionary:
	if not frame is Dictionary or not frame.get("file_path") is String:
		return {}
	var name: String = frame.file_path
	if not name.match("view-???.jpg") or name != name.get_file():
		return {}
	var matrix = frame.get("transform_matrix")
	if not _calibrated(frame, matrix):
		return {}
	var cols := PackedVector3Array()
	for i in 4:
		cols.append(rotation * Vector3(matrix[0][i], matrix[1][i], matrix[2][i]))
	var pose := Basis(cols[0], cols[1], cols[2])
	if not (pose.transposed() * pose).is_equal_approx(Basis.IDENTITY):
		return {}
	var eye := cols[3] * 10.0 - offset
	var basis := Basis(cols[0] * frame.fl_x, -cols[1] * frame.fl_y, -cols[2]).transposed()
	return {
		"name": name,
		"eye": eye,
		"forward": -cols[2],
		"project": Transform3D(basis, -(basis * eye)),
		"center": Vector2(frame.cx, frame.cy)
	}


func _covers(cam: Dictionary, center: Vector3, across: Vector3, down: Vector3) -> bool:
	for sign_x in [-0.5, 0.5]:
		for sign_y in [-0.5, 0.5]:
			var q: Vector3 = cam.project * (center + across * sign_x + down * sign_y)
			if q.z < 1:
				return false
			var pixel: Vector2 = Vector2(q.x, q.y) / q.z + cam.center
			if not Rect2(1, 1, 638, 478).has_point(pixel):
				return false
	return true


func _photo(path: String, cam: Dictionary) -> Image:
	var file := FileAccess.open(path.path_join(cam.name), FileAccess.READ)
	if not file or file.get_length() > 512000:
		return null
	var source := Image.new()
	if source.load_jpg_from_buffer(file.get_buffer(file.get_length())) != OK:
		return null
	if source.get_size() != Vector2i(640, 480):
		return null
	return source


func _rectify(
	path: String, cam: Dictionary, at: Vector3, across: Vector3, down: Vector3, size: Vector2i
) -> Image:
	var source := _photo(path, cam)
	if not source:
		return null
	var photo := Image.create_empty(size.x, size.y, false, Image.FORMAT_RGB8)
	var dx: Vector3 = cam.project.basis * across / size.x
	var dy: Vector3 = cam.project.basis * down / size.y
	var corner: Vector3 = cam.project * (at - (across + down) * 0.5) + (dx + dy) * 0.5
	for y in size.y:
		var p := corner + dy * y
		for x in size.x:
			var uv := Vector2i(Vector2(p.x, p.y) / p.z + cam.center)
			photo.set_pixel(x, y, source.get_pixelv(uv))
			p += dx
	photo.generate_mipmaps()
	return photo


func _matches_display(photo: Image) -> bool:
	var matches := 0
	for y in range(5, 90, 10):
		for x in range(5, 160, 10):
			var c := photo.get_pixel(x, y)
			if c.b > c.r + 0.09 and c.b > c.g + 0.04:
				matches += 1
	return matches > 72


func _floor_patch(path: String, cameras: Array[Dictionary], survey) -> Image:
	var choices := []
	var across := Vector3.RIGHT * PATCH
	var down := Vector3.BACK * PATCH
	for cam in cameras:
		if cam.forward.y > -0.42 or cam.eye.y < 4:
			continue
		var at: Vector3 = cam.eye - cam.forward * (cam.eye.y / cam.forward.y)
		var uv := Vector2(at.x, at.z) / Vector2(survey.extent)
		var pixel := Vector2i(uv * Vector2(floor_map.get_size()))
		var area := Rect2i(Vector2i.ZERO, floor_map.get_size()).grow(-2)
		if not area.has_point(pixel) or not _covers(cam, at, across, down):
			continue
		var ok := 0
		var sum := Color(0, 0, 0, 0)
		for y in range(-2, 3):
			for x in range(-2, 3):
				var color := floor_map.get_pixelv(pixel + Vector2i(x, y))
				if color.a > 0.65:
					sum += color
					ok += 1
		if ok >= 20:
			choices.append([-cam.forward.y * ok, cam, at, sum / ok])
	choices.sort_custom(func(a, b): return a[0] > b[0])
	for choice in choices.slice(0, 4):
		var patch := _rectify(path, choice[1], choice[2], across, down, Vector2i(96, 96))
		if not patch:
			continue
		var bad := 0
		for y in range(0, 96, 4):
			for x in range(0, 96, 4):
				var delta: Color = patch.get_pixel(x, y) * 1.14 - choice[3]
				if maxf(absf(delta.r), maxf(absf(delta.g), absf(delta.b))) > 0.16:
					bad += 1
		if bad < 24:
			return patch
	return null


func wall_color(front: Vector3, fallback: Color) -> Color:
	if not wall_map:
		return fallback
	var cell := Vector2i(floori(front.x / 3), floori(front.z / 3))
	if not Rect2i(Vector2i.ZERO, wall_map.get_size()).has_point(cell):
		return fallback
	var sample := wall_map.get_pixelv(cell)
	if sample.a < 0.45:
		return fallback
	sample.a = 1
	return sample.lightened(0.05)


func _pattern(
	path: String, cameras: Array[Dictionary], survey, obj: Dictionary, origin: Vector3
) -> void:
	var rect: Rect2 = obj.rect
	var center := Vector3(rect.get_center().x, obj.height, rect.get_center().y)
	var candidates := []
	for cam in cameras:
		var ray: Vector3 = center - cam.eye
		if ray.y > -2.5 or ray.length() > 40:
			continue
		var dir := ray.normalized()
		var facing := dir.dot(cam.forward)
		if facing < 0.72 or survey.context.occluded(cam.eye + origin, center + origin):
			continue
		candidates.append([-dir.y * pow(facing, 4) / ray.length(), cam])
	candidates.sort_custom(func(a, b): return a[0] > b[0])
	for candidate in candidates.slice(0, 2):
		var cam: Dictionary = candidate[1]
		var source := _photo(path, cam)
		if not source:
			continue
		var field: Image = obj.surface.duplicate()
		var size := field.get_size() * 4
		field.resize(size.x, size.y, Image.INTERPOLATE_BILINEAR)
		var start := Vector3(rect.position.x, obj.height, rect.position.y)
		var dx: Vector3 = cam.project.basis.x * rect.size.x / size.x
		var dy: Vector3 = cam.project.basis.z * rect.size.y / size.y
		var corner: Vector3 = cam.project * start + (dx + dy) * 0.5
		var count := 0
		for y in size.y:
			for x in size.x:
				var q := corner + dx * x + dy * y
				if q.z < 1:
					continue
				var uv := Vector2(q.x, q.y) / q.z + Vector2(cam.center)
				if not Rect2(1, 1, 638, 478).has_point(uv):
					continue
				var measured := field.get_pixel(x, y)
				if measured.a < 0.2:
					continue
				var pixel := source.get_pixelv(Vector2i(uv))
				pixel.v = minf(pixel.v * 1.14, 0.98)
				var diff := pixel - measured
				# Ignore occluders and specular highlights that disagree with the surface.
				var weight := (
					1.0
					- smoothstep(0.10, 0.27, maxf(absf(diff.r), maxf(absf(diff.g), absf(diff.b))))
				)
				if weight <= 0:
					continue
				var mixed := measured.lerp(pixel, 0.72 * weight)
				mixed.a = measured.a
				field.set_pixel(x, y, mixed)
				count += 1
		if count >= size.x * size.y / 16:
			field.generate_mipmaps()
			obj.surface = field
			return
