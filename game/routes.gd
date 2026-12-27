extends RefCounted

const GRAVITY := 28.0
const WIDTH := 2.5
const SAG := 0.14
const LOAD_TIME := 0.06
const PAD_DISTANCE := 3.55
const AQUA := Color("52ffe6")
const MANGO := Color("ffb634")
const INK := Color("153554")
var paths: Array[Dictionary] = []


func generate(room) -> void:
	var low_count := 0
	var limit := clampi(room.extent.x * room.extent.y / 670, 2, 10)
	var order: Array = room.surfaces.duplicate()
	if "rally" in room:
		order.sort_custom(
			func(a: AABB, b: AABB): return _value(a, room.rally) > _value(b, room.rally)
		)
	else:
		order.sort_custom(func(a: AABB, b: AABB): return a.size.x * a.size.z > b.size.x * b.size.z)
	for surface: AABB in order:
		if paths.size() >= limit:
			break
		if surface.end.y > 11.5 or surface.end.y < 1.8:
			continue
		var steps := surface.end.y <= 5.2 and low_count % 2 == 0
		var path := _find(room, surface, steps)
		if path.is_empty() and steps:
			path = _find(room, surface, false)
		if path.is_empty():
			continue
		if surface.end.y <= 5.2:
			low_count += 1
		paths.append(path)
		if path.steps:
			_stairs(room, path)
		else:
			_pad(room, path)


func _value(surface: AABB, center: Vector3) -> float:
	var area := surface.size.x * surface.size.z
	return sqrt(area) + 14.0 * (1.0 - smoothstep(8, 40, center.distance_to(surface.get_center())))


func _find(room, surface: AABB, steps: bool) -> Dictionary:
	var h := surface.end.y
	var reach := h * 1.55 + 0.95 if steps else PAD_DISTANCE
	for out: Vector3 in [Vector3.FORWARD, Vector3.BACK, Vector3.LEFT, Vector3.RIGHT]:
		var across := out.cross(Vector3.UP)
		var span := absf(surface.size.dot(across))
		var depth := absf(surface.size.dot(out))
		if span < 2.7 or depth < 2.4:
			continue
		for fraction in [0.0, -0.25, 0.25, -0.4, 0.4]:
			var offset: float = span * fraction
			if absf(offset) > span * 0.5 - 1.25:
				continue
			var edge := surface.get_center() + out * depth * 0.5 + across * offset
			edge.y = 0
			var start := edge + out * reach
			var end := edge - out * minf(1.35, depth / 2) + Vector3.UP * h
			var margin := across.abs() * 1.42
			var outer := start + out * 1.55
			var box := AABB(edge + out * 0.03, Vector3.ZERO).expand(outer)
			box.position -= margin
			box.size += margin * 2 + Vector3.UP * (h + 4.1)
			if not _free(room, box, start, steps) or not _connected(room, start, -out, h, steps):
				continue
			var landing := AABB(end - Vector3(0.8, -0.04, 0.8), Vector3(1.6, 4.05, 1.6))
			landing = landing.expand(edge + Vector3.UP * (h + 0.04) + margin * 0.64)
			landing = landing.expand(edge + Vector3.UP * (h + 0.04) - margin * 0.64)
			var blocked := false
			for obstacle: AABB in room.obstacles:
				if obstacle.intersects(landing):
					blocked = true
					break
			if not blocked:
				return {
					"start": start,
					"end": end,
					"dir": -out,
					"steps": steps,
					"area": box,
					"surface": surface
				}
	return {}


func _free(room, box: AABB, start: Vector3, steps: bool) -> bool:
	if (
		box.position.x < 0
		or box.position.z < 0
		or box.end.x > room.extent.x
		or box.end.z > room.extent.y
		or ("rally" in room and box.grow(1).has_point(room.rally))
	):
		return false
	for path in paths:
		if path.area.grow(0.8).intersects(box) or path.start.distance_to(start) < 7:
			return false
	for obstacle: AABB in room.obstacles:
		if obstacle.intersects(box):
			return false
	if (
		steps
		and (
			box.grow(0.6).intersects_segment(
				room.starts[0] + Vector3.UP, room.starts[2] + Vector3.UP
			)
			!= null
		)
	):
		return false
	for pos: Vector3 in room.starts + room.returns[0] + room.returns[1]:
		if box.grow(0.75).has_point(pos) or pos.distance_to(start) < 2.5:
			return false
	return true


func _connected(room, start: Vector3, dir: Vector3, h: float, steps: bool) -> bool:
	var origin: Vector2i = room.cell_at(room.starts[0])
	if not steps:
		return not room.grid.get_id_path(origin, room.cell_at(start)).is_empty()
	var base := start + dir * 0.95
	var bounds := dir.cross(Vector3.UP).abs() * WIDTH + dir.abs() * h * 1.55 + Vector3.UP * h
	var cells: Array[Vector2i] = []
	for cell in room.footprint(base + dir * h * 1.55 * 0.5, bounds):
		if not room.grid.is_point_solid(cell):
			room.grid.set_point_solid(cell)
			cells.append(cell)
	var connected := true
	var goals: Array = room.starts + room.returns[0] + room.returns[1] + [start]
	if "rally" in room:
		goals.append(room.rally)
	for path in paths:
		goals.append(path.start)
	for p: Vector3 in goals:
		if room.grid.get_id_path(origin, room.cell_at(p)).is_empty():
			connected = false
			break
	for c in cells:
		room.grid.set_point_solid(c, false)
	return connected


func _stairs(room, path: Dictionary) -> void:
	var dir: Vector3 = path.dir
	var side := dir.cross(Vector3.UP)
	var h: float = path.end.y
	var n := ceili(h / 0.45)
	var rise := h / n
	var run := rise * 1.55
	var base: Vector3 = path.start + dir * 0.95
	var points := PackedVector3Array()
	for sign_x in [-1, 1]:
		var a: Vector3 = base + side * sign_x * WIDTH / 2
		points.append(a)
		points.append(a + dir * run * n)
		points.append(a + dir * run * n + Vector3.UP * h)
	var bounds := side.abs() * WIDTH + dir.abs() * run * n + Vector3.UP * h
	var body: StaticBody3D = room.solid(base + dir * run * n * 0.5 + Vector3.UP * h / 2, bounds)
	var wedge := ConvexPolygonShape3D.new()
	for i in points.size():
		points[i] -= body.position
	wedge.points = points
	body.get_child(0).shape = wedge
	for i in n:
		var p := base + dir * (i + 0.5) * run
		var y := rise * (i + 0.64)
		room.rounded(
			p + Vector3.UP * y / 2, side.abs() * WIDTH + dir.abs() * run + Vector3.UP * y, INK, 0.06
		)
		room.rounded(
			p + Vector3.UP * y,
			side.abs() * (WIDTH + 0.08) + dir.abs() * run + Vector3.UP * 0.13,
			MANGO,
			0.06
		)
		for s in [-1, 1]:
			room.box(
				p + Vector3.UP * (y + 0.07) + side * s * 0.94,
				side.abs() * 0.16 + dir.abs() * run + Vector3.UP * 0.02,
				AQUA
			)
		if i % 3 == 0:
			_arrow(room, p + Vector3.UP * (y + 0.1), dir, INK, 0.55)


func _arrow(room, center: Vector3, dir: Vector3, color: Color, size: float) -> void:
	for sign_x in [-1, 1]:
		var tail: Vector3 = center + (dir.cross(Vector3.UP) * sign_x * 0.64 - dir * 0.23) * size
		room.rail(tail, center + dir * 0.22 * size, 0.13 * size, color)


func _pad(room, path: Dictionary) -> void:
	var p: Vector3 = path.start
	room.contact(p, 1.8, 1.8, 1.05)
	room.tube(p + Vector3.UP * 0.023, 1.29, 0.046, INK)
	room.hoop(p + Vector3.UP * 0.12, 1.14, 0.15, INK)
	room.hoop(p + Vector3.UP * 0.19, 1.14, 0.134, MANGO)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://pad.gdshader")
	mat.set_shader_parameter("travel", 0.0)
	mat.set_shader_parameter("pulse", 0.0)
	var membrane := PlaneMesh.new()
	membrane.size = Vector2(2.1, 2.1)
	membrane.subdivide_width = 15
	membrane.subdivide_depth = 15
	var mesh: MeshInstance3D = room.piece(membrane, p + Vector3.UP * 0.21, INK)
	mesh.rotation.y = atan2(-path.dir.x, -path.dir.z)
	mesh.material_override = mat
	mesh.extra_cull_margin = SAG
	mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	path.membrane = mesh
	room.hoop(p + Vector3.UP * 0.21, 0.99, 0.045, AQUA)
	for i in 8:
		var d := Vector3(cos(i * PI / 4), 0, sin(i * PI / 4))
		room.ball(p + d * 1.14 + Vector3.UP * 0.3, Vector3(0.14, 0.08, 0.14), room.MILK)


func spring(path: Dictionary) -> void:
	var mesh: MeshInstance3D = path.membrane
	var mat: ShaderMaterial = mesh.material_override
	if path.has("animation") and path.animation.is_valid():
		path.animation.kill()
	var tween := mesh.create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
	path.animation = tween
	tween.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	tween.tween_property(mat, "shader_parameter/travel", -SAG, LOAD_TIME)
	tween.parallel().tween_property(mat, "shader_parameter/pulse", 1.0, LOAD_TIME)
	tween.tween_property(mat, "shader_parameter/travel", SAG * 0.6, 0.072)
	tween.parallel().tween_property(mat, "shader_parameter/pulse", 0.52, 0.072)
	tween.tween_property(mat, "shader_parameter/travel", -SAG * 0.16, 0.09)
	tween.parallel().tween_property(mat, "shader_parameter/pulse", 0.13, 0.09)
	tween.tween_property(mat, "shader_parameter/travel", 0.0, 0.11)
	tween.parallel().tween_property(mat, "shader_parameter/pulse", 0.0, 0.11)


func pad_at(pos: Vector3) -> Dictionary:
	if pos.y < 0.3:
		for path in paths:
			if not path.steps and pos.distance_squared_to(path.start) < 0.88:
				return path
	return {}


func to_surface(goal: Vector3) -> Dictionary:
	for path in paths:
		if path.surface.grow(0.7).has_point(goal) and absf(path.end.y - goal.y) < 0.7:
			return path
	return {}


static func launch(from: Vector3, to: Vector3) -> Vector3:
	var offset := to - from
	var up := sqrt(2 * GRAVITY * (offset.y + 2.1))
	var duration := (up + sqrt(2 * GRAVITY * 2.1)) / GRAVITY
	return Vector3(offset.x / duration, up, offset.z / duration)
