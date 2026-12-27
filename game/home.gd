extends "res://interior.gd"

const RoomLight := preload("res://room_light.gd")
const Survey := preload("res://survey.gd")
const Glass := preload("res://glass.gdshader")
var layout: Survey
var rally := Vector3.ZERO
var roof: MeshInstance3D
var shell_parts: Dictionary[MeshInstance3D, Transform3D] = {}
var overhead: Array[MeshInstance3D] = []
var fills: Array[MeshInstance3D] = []
var _mirror: Node
var _floor_material := ShaderMaterial.new()
var _wall_finish: ShaderMaterial


func _init(survey: Survey) -> void:
	layout = survey
	extent = survey.extent


func _ready() -> void:
	super()
	_shell()
	for item in get_children():
		if item is MeshInstance3D and item.position.y > 1.0 and item != roof:
			shell_parts[item as MeshInstance3D] = item.transform
	_furniture()
	layout.decor.furnish(self)
	_bake_room()
	if _mirror:
		add_child(_mirror)
	if OS.has_feature("mobile"):
		var excluded := shell_parts.duplicate()
		excluded[roof] = roof.transform
		preload("res://static_room.gd").batch(self, excluded)
	_spawns()
	if not starts.is_empty():
		routes.generate(self)


func _shell() -> void:
	var mid := Vector3(extent.x, 0, extent.y) * 0.5
	var size := Vector3(extent.x, 0.4, extent.y)
	_floor_material.shader = preload("res://tiles.gdshader")
	_floor_material.set_shader_parameter("floor_tint", layout.floor_tint)
	box(mid - Vector3.UP * 0.2, size, SAND).material_override = _floor_material
	var windows: Array[Vector3] = []

	roof = box(mid + Vector3.UP * 28, size, SAND)
	for direction: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
		var along := direction.cross(Vector3.UP)
		var length := absf(along.dot(size))
		var offset := absf(direction.dot(mid))
		var edge := mid + direction * (offset + 0.24)
		var panel := furnish(
			edge + Vector3.UP * 14,
			along.abs() * length + direction.abs() * 0.5 + Vector3.UP * 28,
			PLASTER
		)
		panel.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_windows(edge, along, direction, length, windows)
		rounded(
			edge - direction * 0.31 + Vector3.UP * 0.53,
			along.abs() * length + direction.abs() * 0.24 + Vector3.UP * 1.12,
			Color("8b7b6e"),
			0.07
		)
		box(
			edge - direction * 0.29 + Vector3.UP * 27.4,
			along.abs() * length + direction.abs() * 0.23 + Vector3.UP * 0.68,
			TEAK
		)
	Daylight.sky(self, windows, false)
	for r in layout.gaps:
		var center := r.get_center()
		fills.append(
			furnish(Vector3(center.x, 13.95, center.y), Vector3(r.size.x, 27.9, r.size.y), PLASTER)
		)
	for r in _visible_headers():
		var c := r.get_center()
		var front := Vector3(c.x, 24, c.y)
		var span := Vector3(r.size.x, 8, r.size.y)
		overhead.append(box(front, span, PLASTER))
		overhead.append(
			box(front - Vector3.UP * 3.9, Vector3(span.x + 0.12, 0.27, span.z + 0.12), WALNUT)
		)
	for r in layout.walls:
		var p := r.get_center()
		if minf(minf(p.x, p.y), minf(extent.x - p.x, extent.y - p.y)) < 0.75:
			continue
		furnish(Vector3(p.x, 13.95, p.y), Vector3(r.size.x, 27.9, r.size.y), PLASTER)
		if OS.has_feature("mobile"):
			var occluder := OccluderInstance3D.new()
			var box_shape := BoxOccluder3D.new()
			box_shape.size = Vector3(r.size.x, 27.9, r.size.y) * 0.98
			occluder.occluder = box_shape
			occluder.position = Vector3(p.x, 13.95, p.y)
			add_child(occluder)
		if layout.has_curtains(r):
			_curtain(r)
		box(Vector3(p.x, 0.54, p.y), Vector3(r.size.x + 0.24, 1.08, r.size.y + 0.24), SAND)


func _visible_headers() -> Array[Rect2]:
	var runs := layout.headers.duplicate()
	for obj in layout.objects:
		if obj.kind != "counter":
			continue
		# Upper cupboard faces can also register as overhead wall strips.
		var axis := 0 if obj.back.y else 1
		var area: Rect2 = obj.rect
		for i in range(runs.size() - 1, -1, -1):
			var r: Rect2 = runs[i]
			if r.size[axis] < r.size[1 - axis] or not area.intersects(r):
				continue
			if (
				r.position[1 - axis] < area.position[1 - axis]
				or r.end[1 - axis] > area.end[1 - axis]
			):
				continue
			runs.remove_at(i)
			var left := r
			left.size[axis] = area.position[axis] - r.position[axis]
			if left.has_area():
				runs.append(left)
			var right := r
			right.position[axis] = area.end[axis]
			right.size[axis] = r.end[axis] - right.position[axis]
			if right.has_area():
				runs.append(right)
	return runs


func _bake_room() -> void:
	_wall_finish = RoomLight.bake(extent, obstacles, _floor_material)
	var finish := layout.finish
	if finish.floor_map:
		_floor_material.set_shader_parameter(
			"measured", ImageTexture.create_from_image(finish.floor_map)
		)
		_floor_material.set_shader_parameter("use_map", true)
	if finish.grain:
		_floor_material.set_shader_parameter("grain", ImageTexture.create_from_image(finish.grain))
		_floor_material.set_shader_parameter("use_grain", true)
	if finish.wall_map:
		_wall_finish.set_shader_parameter(
			"measured", ImageTexture.create_from_image(finish.wall_map)
		)
		_wall_finish.set_shader_parameter("use_map", true)
	RoomLight.illuminate(self)
	Daylight.finish(self, _floor_material, _wall_finish)


func raise_walls(fraction: float) -> void:
	var height := lerpf(0.18, 1.0, fraction)
	for item in shell_parts:
		var original := shell_parts[item]
		item.transform = original.scaled(Vector3(1, height, 1)) if fraction < 1 else original


func cutaway(enabled: bool) -> void:
	roof.visible = not enabled
	raise_walls(0.0 if enabled else 1.0)
	for part in overhead:
		part.visible = not enabled
	for fill in fills:
		fill.material_override = paint(NAVY) if enabled else _wall_finish


func _windows(
	edge: Vector3, along: Vector3, direction: Vector3, length: float, windows: Array
) -> void:
	var panes := maxi(1, roundi(length / 11))
	var width := length / panes
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://window.gdshader")
	glass.set_shader_parameter("garden", Daylight.GARDEN)
	for i in panes:
		var mid := edge + along * width * (i + 0.5 - panes * 0.5) - direction * 0.34
		if not layout.open_edge(mid):
			var shade := box(
				mid + direction * 0.5 + Vector3.UP * 14,
				along.abs() * (width + 0.08) + direction.abs() * 1.1 + Vector3.UP * 28,
				PLASTER
			)
			shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			continue
		if (
			windows.size() < 8
			and not windows.any(func(p): return p.distance_to(mid + Vector3.UP * 13) < 21)
		):
			windows.append(mid - direction * 2.0 + Vector3.UP * 13)
		var lens := box(
			mid + Vector3.UP * 14,
			along.abs() * width + direction.abs() * 0.08 + Vector3.UP * 25.9,
			SAND
		)
		lens.material_override = glass
		lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		for side in [-1, 1]:
			box(mid + Vector3.UP * 14 + along * width * 0.5 * side, Vector3(0.29, 26.2, 0.29), IRON)
			box(
				mid + Vector3.UP * (14 + side * 12.96),
				along.abs() * width + direction.abs() * 0.34 + Vector3.UP * 0.34,
				IRON
			)


func _furniture() -> void:
	if layout.finish.floor_map:
		paint(TEAK).albedo_color = Color("e4ceaf")
		paint(WALNUT).albedo_color = Color("b79276")
		paint(IRON).albedo_color = Color("221f27")
		paint(IRON).roughness = 0.36
	for screen in layout.details.screens:
		var panel: Vector3 = screen.size
		var front := Vector3.BACK.rotated(Vector3.UP, screen.yaw)
		furnish(screen.center, panel, IRON, 0.14, screen.yaw)
		var photo := ImageTexture.create_from_image(screen.photo) if screen.has("photo") else null
		for side in [-1, 1]:
			var face: Vector3 = screen.center + front * side * 0.19
			var glass := Vector3(panel.x - 0.4, panel.y - 0.42, 0.045)
			var display := rounded(face, glass, IRON, 0.02)
			display.rotation.y = screen.yaw
			var finish := ShaderMaterial.new()
			finish.shader = Glass
			finish.set_shader_parameter("lit", screen.lit)
			finish.set_shader_parameter("panel", Vector2(glass.x, glass.y))
			if photo:
				finish.set_shader_parameter("picture", photo)
				finish.set_shader_parameter("has_picture", true)
			display.material_override = finish
			ball(
				face + front * side * 0.06 - Vector3.UP * (panel.y / 2 - 0.1),
				Vector3.ONE * 0.11,
				JADE
			)
	for obj in layout.objects:
		var r: Rect2 = obj.rect
		var pos := r.get_center()
		var base := Vector3(pos.x, 0, pos.y)
		var h: float = obj.height
		var tint: Color = obj.color
		var back := Vector3(obj.back.x, 0, obj.back.y)
		var width := back.cross(Vector3.UP).abs()
		var dims := Vector3(r.size.x, 0, r.size.y)
		var length := width.dot(dims)
		var depth := back.abs().dot(dims)
		var top := base + Vector3.UP * h
		if obj.kind == "step":
			var block := dims + Vector3.UP * h
			furnish(base + Vector3.UP * h * 0.5, block, tint.lerp(PLASTER, 0.35), 0.09)
			rounded(top, dims + Vector3(0.05, 0.14, 0.05), tint.lightened(0.24), 0.06)
			landing(base + Vector3.UP * h * 0.5, block)
		elif obj.kind in ["bed", "sofa"]:
			_upholstery(top, dims, width, back, tint, obj)
		elif obj.kind in ["table", "chair"]:
			_table(top, dims, width, back, obj)
		elif obj.kind == "coffee":
			_coffee(top, minf(length, depth) * 0.5, obj)
		elif obj.kind == "laundry":
			_washer(top, dims, width, back)
		elif obj.kind == "vanity":
			_vanity(top, dims, width, back, obj)
		elif obj.kind == "plant":
			var pot := minf(depth, 4.0)
			houseplant(base, pot)
			solid(base + Vector3.UP * pot * 0.5, Vector3(pot, pot, pot))
		elif obj.kind == "block":
			furnish(base + Vector3.UP * h / 2, dims + Vector3.UP * h, TEAK, 0.18)
			landing(base + Vector3.UP * h / 2, dims + Vector3.UP * h)
		else:
			var block := dims + Vector3.UP * h
			furnish(base + Vector3.UP * h / 2, block, WALNUT, 0.16)
			var counter: bool = obj.kind == "counter"
			var worktop := furnish(top, dims + Vector3.UP * 0.26, IRON if counter else TEAK, 0.1)
			if counter:
				_surface(worktop, obj)
				_cupboards(top, width, back, length, depth, obj)
			landing(top, dims + Vector3.UP * 0.26)
			var count := maxi(1, roundi(length / 4.7))
			for i in count:
				var face := (
					base - back * (depth / 2 + 0.035) + width * length * ((i + 0.5) / count - 0.5)
				)
				rounded(
					face + Vector3.UP * h / 2,
					width * (length / count - 0.12) + back.abs() * 0.13 + Vector3.UP * (h - 0.62),
					obj.get("trim", TEAK),
					0.05
				)
				var pull := face + Vector3.UP * (h - 0.98) - back * 0.16
				if counter:
					box(
						pull,
						width * (0.68 * length / count) + back.abs() * 0.13 + Vector3.UP * 0.12,
						IRON
					)
				else:
					ball(pull, Vector3.ONE * 0.23, BRASS)


func _surface(item: MeshInstance3D, obj: Dictionary) -> void:
	if not obj.has("surface"):
		return
	var material := item.material_override as ShaderMaterial
	if not material:
		var base := item.material_override as StandardMaterial3D
		material = ShaderMaterial.new()
		material.shader = preload("res://countertop.gdshader")
		material.set_shader_parameter("dye", base.albedo_color)
		item.material_override = material
	var rect: Rect2 = obj.rect
	var area := Vector4(rect.position.x, rect.position.y, 1.0 / rect.size.x, 1.0 / rect.size.y)
	material.set_shader_parameter("footprint", area)
	material.set_shader_parameter("average", obj.tone)
	material.set_shader_parameter("scan_color", ImageTexture.create_from_image(obj.surface))


func _upholstery(
	top: Vector3, dims: Vector3, width: Vector3, back: Vector3, tint: Color, obj: Dictionary
) -> void:
	var bed: bool = obj.kind == "bed"
	var rise: float = obj.get("pillow_rise", 1.45) if bed else obj.get("pad_height", 3.47)
	var length := width.dot(dims)
	var depth := absf(back.dot(dims))
	var cloth := tint.lerp(Color("fff7f2"), 0.58 if bed else 0.33)
	var count := 2 if bed else maxi(1, roundi(length / 6))
	var seats := make_seat(top, dims, width, cloth, 1 if bed else count)
	if not bed:
		for pad in seats:
			_surface(pad, obj)
	var inset: float = obj.get("pillow_center", 2.38) if bed else 1.24
	var pillow_depth: float = obj.get("pillow_depth", 3.92) if bed else 2.38
	var offset := top + back * (depth / 2 - inset)
	for i in count:
		var at := offset + width * length * ((i + 0.5) / count - 0.5)
		var cushion := (
			width * (length / count - (0.49 if bed else 0.06))
			+ back.abs() * pillow_depth
			+ Vector3.UP * rise
		)
		var tone := MILK if bed else cloth.lightened(0.1)
		var pillow := furnish(at + Vector3.UP * cushion.y * 0.48, cushion, tone, 0.65)
		pillow.rotate(Vector3.UP.cross(back), -0.13 if bed else 0.105)
		fabric(pillow, cushion, tone)
		if bed:
			pillow.material_override.set_shader_parameter("pillow", true)
		contact(at, cushion.x * 0.9, cushion.z * 0.9, 0.7)
	if not bed:
		_join_corner(top, width, back, length, depth, cloth)
		for arm in obj.get("arms", []):
			var side := Vector3(arm.side.x, 0, arm.side.y)
			var size: Vector3 = width * 1.42 + back.abs() * (depth - 2.45) + Vector3.UP * arm.height
			var at := top + side * (length / 2 - 0.74) - back * 1.2 + Vector3.UP * size.y / 2
			var rest := furnish(at, size, cloth, 0.46)
			fabric(rest, size, cloth)
			landing(at, size)
	if bed:
		var tuck := inset + pillow_depth * 0.48
		var duvet_size := width * (length + 0.76) + back.abs() * (depth - tuck) + Vector3.UP * 0.55
		var foot := top - back * (tuck * 0.5 + 0.14) + Vector3.UP * 0.18
		var linen := cloth.lightened(0.2)
		var cover := rounded(foot, duvet_size, linen, 0.27)
		fabric(cover, duvet_size, linen)
		cover.material_override.set_shader_parameter("quilt", true)
		_surface(cover, obj)
		for side in [-1, 1]:
			var edge: Vector3 = foot + width * side * (length * 0.5 + 0.12) - Vector3.UP * 1.17
			var drop := width * 0.52 + back.abs() * (depth - tuck - 0.12) + Vector3.UP * 2.71
			var skirt := rounded(edge, drop, linen, 0.25)
			fabric(skirt, drop, linen)
			skirt.material_override.set_shader_parameter("drape", width)
		var fold := width * (length + 0.85) + back.abs() * 2.28 + Vector3.UP * 0.54
		var hem := top + back * (depth / 2 - tuck - 1.18) + Vector3.UP * 0.53
		var cuff := rounded(hem, fold, cloth, 0.27)
		fabric(cuff, fold, cloth)
		cuff.material_override.set_shader_parameter("quilt", true)
		_surface(cuff, obj)
		var headboard := furnish(
			top + back * (depth / 2 - 0.33) + Vector3.UP * 1.68,
			width * length + back.abs() * 0.64 + Vector3.UP * 4.1,
			TEAK,
			0.23
		)
		if obj.has("trim"):
			var oak: StandardMaterial3D = paint(TEAK).duplicate()
			oak.albedo_color = obj.trim.lightened(0.28)
			headboard.material_override = oak
		for light: Vector2 in obj.get("reading_lights", []):
			_reading_light(top + width * light.x + Vector3.UP * light.y + back * depth * 0.5, back)


func _reading_light(at: Vector3, back: Vector3) -> void:
	var p := Vector2(at.x, at.z)
	var ray := Vector2(back.x, back.z)
	for wall in layout.walls:
		if not wall.has_point(p + ray * 1.4) and not wall.has_point(p + ray * 0.5):
			continue
		var reach := (wall.get_center() - p).dot(ray) - wall.size.dot(ray.abs()) * 0.5
		var mount := at + back * (reach - 0.09)
		var black := Color("25232c")
		rounded(mount, Vector3(0.48, 0.75, 0.48), black, 0.12)
		var aim := (Vector3.DOWN - back * 0.36).normalized()
		var hinge := mount - back * 0.41
		rail(mount, hinge, 0.18, BRASS)
		var shade := tube(hinge + aim * 0.33, 0.25, 0.92, black, 1.18)
		shade.quaternion = Quaternion(Vector3.DOWN, aim)
		var bulb := tube(hinge + aim * 0.8, 0.21, 0.025, MILK)
		bulb.quaternion = shade.quaternion
		return


func _join_corner(
	top: Vector3, width: Vector3, back: Vector3, length: float, depth: float, cloth: Color
) -> void:
	# Continue a perpendicular backrest only where two seats share the same outside edge.
	for obj in layout.objects:
		var side := Vector3(obj.back.x, 0, obj.back.y)
		if obj.kind != "sofa" or absf(obj.height - top.y) > 0.25 or side.abs() != width:
			continue
		var join := top + side * length * 0.5 - back * depth * 0.5
		var corner := Vector2(join.x, join.z)
		var r: Rect2 = obj.rect
		var into := Vector2(back.x, back.z)
		var facing := Vector2(side.x, side.z)
		var end := r.get_center() + (into + facing) * r.size * 0.5
		if end.distance_to(corner) > 0.1:
			continue
		var span := depth - 2.45
		if span < 1.0:
			continue
		var dims: Vector3 = (
			back.abs() * span + width * 2.38 + Vector3.UP * obj.get("pad_height", 3.47)
		)
		var center := join - side * 1.24 + back * (span * 0.5) + Vector3.UP * dims.y * 0.48
		var pad := furnish(center, dims, cloth, 0.65)
		pad.rotate(Vector3.UP.cross(side), 0.105)
		fabric(pad, dims, cloth.lightened(0.1))
		return


func _table(top: Vector3, dims: Vector3, width: Vector3, back: Vector3, obj: Dictionary) -> void:
	var chair: bool = obj.kind == "chair"
	var tint: Color = obj.color
	var rise: float = obj.get("back_height", 3.57)
	var board := dims + Vector3.UP * 0.42
	var surface := tint.lerp(Color("1c1c23"), 0.55 if chair else 0.34)
	rise = clampf(rise, 2.5, 5.0)
	var lounge := chair and top.y < 5.5 and rise >= 3.8 and minf(dims.x, dims.z) >= 5
	if lounge:
		surface = surface.darkened(0.32)
		rounded(top - Vector3.UP * 0.5, dims + Vector3.UP, surface, 0.42)
	var slab := furnish(top - Vector3.UP * 0.21, board, surface, 0.16)
	if chair:
		fabric(slab, board, surface)
	else:
		var finish: StandardMaterial3D = paint(surface).duplicate()
		finish.roughness = 0.5
		finish.metallic_specular = 0.21
		finish.clearcoat_enabled = true
		finish.clearcoat = 0.11
		slab.material_override = finish
		rounded(top - Vector3.UP * 0.48, board - Vector3(0.18, 0.12, 0.18), TEAK, 0.14)
	_surface(slab, obj)
	landing(top - Vector3.UP * 0.21, board)
	contact(Vector3(top.x, 0, top.z), dims.x * 0.68, dims.z * 0.68, 3.4)
	var depth := absf(back.dot(dims))
	var length := width.dot(dims)
	for i in [-1, 1]:
		var center: Vector3 = top + width * i * (length / 2 - 0.5)
		for j in [-1, 1]:
			var foot: Vector3 = center + back * j * (depth / 2 - 0.46) - Vector3.UP * 0.25
			var center_leg := foot - Vector3.UP * foot.y / 2
			contact(Vector3(foot.x, 0, foot.z), 0.34, 0.34, 0.75)
			tube(center_leg, 0.135 if chair else 0.23, foot.y, IRON, 0.72)
			solid(center_leg, Vector3(0.32, foot.y, 0.32))
		if lounge:
			var arm := center + Vector3.UP * rise * 0.42
			furnish(arm, back.abs() * depth + width * 0.65 + Vector3.UP * 0.58, surface, 0.25)
			var post := arm - back * (depth * 0.5 - 0.46) - Vector3.UP * rise * 0.21
			furnish(post, Vector3(0.3, rise * 0.42, 0.3), IRON)
	if chair:
		var frame := width * length + Vector3.UP * rise + back.abs() * 0.62
		var shell := furnish(
			top + back * (depth / 2 - 0.46) + Vector3.UP * rise * 0.5, frame, surface, 0.3
		)
		fabric(shell, frame, surface)
		shell.material_override.set_shader_parameter("curve", back)


func _spawns() -> void:
	var seen: Dictionary = {}
	var largest: Array[Vector2i] = []
	for x in extent.x:
		for z in extent.y:
			var start := Vector2i(x, z)
			if seen.has(start) or grid.is_point_solid(start):
				continue
			var cells: Array[Vector2i] = [start]
			seen[start] = true
			var i := 0
			while i < cells.size():
				for d in Survey.NEIGHBORS:
					var next: Vector2i = cells[i] + d
					if (
						grid.is_in_boundsv(next)
						and not seen.has(next)
						and not grid.is_point_solid(next)
					):
						seen[next] = true
						cells.append(next)
				i += 1
			if cells.size() > largest.size():
				largest = cells
	if largest.size() < 110:
		return
	var candidates := largest.filter(
		func(c: Vector2i):
			return Survey.NEIGHBORS.all(
				func(d): return grid.is_in_boundsv(c + d) and not grid.is_point_solid(c + d)
			)
	)
	preload("res://lanes.gd").opening(self, candidates)


func _coffee(top: Vector3, radius: float, obj: Dictionary) -> void:
	var center := top - Vector3.UP * 0.16
	_surface(tube(center, radius, 0.32, obj.color.lerp(IRON, 0.55)), obj)
	hoop(top - Vector3.UP * (top.y - 0.1), radius * 0.88, 0.09, IRON)
	for side in 3:
		var offset := Vector3.RIGHT.rotated(Vector3.UP, side * TAU / 3) * radius * 0.88
		var foot := top + offset
		foot.y = 0
		furnish(foot + Vector3.UP * (top.y / 2), Vector3(0.17, top.y, 0.17), IRON)
	contact(Vector3(top.x, 0, top.z), radius * 1.7, radius * 1.7, 2)
	var body := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = 0.32
	hit.shape = shape
	body.add_child(hit)
	add_child(body)
	body.position = center
	obstacles.append(
		AABB(center - Vector3(radius, 0.16, radius), Vector3(2 * radius, 0.32, 2 * radius))
	)
	landing(center, Vector3(1.41 * radius, 0.32, 1.41 * radius))


func _cupboards(
	top: Vector3, width: Vector3, back: Vector3, length: float, depth: float, obj: Dictionary
) -> void:
	var oven: int = obj.oven
	if oven != 0:
		_oven(top + width * oven * (length / 2 - 2.8), width, back, depth)
	var rear := top + back * (depth / 2 - 0.18)
	furnish(
		rear + Vector3.UP * 4, width * length + back.abs() * 0.33 + Vector3.UP * 8, Color("35434a")
	)
	var n := maxi(2, roundi(length / 5))
	var span := length / n
	var strip := paint(Color("ffdeac"))
	strip.emission_enabled = true
	strip.emission = Color("ffcc86")
	strip.emission_energy_multiplier = 3.5
	var lamp := rear + Vector3.UP * 5.9 - back * 2.9 - width * oven * span * 0.5
	Daylight.lamp(self, lamp, Color("ffdda0"), 3.6, 10.0, false)
	for i in n:
		if (oven == -1 and i == 0) or (oven == 1 and i == n - 1):
			continue
		var center := rear + width * ((i + 0.5) * span - length / 2) - back * 1.95
		var size := width * (span - 0.06) + back.abs() * 3.8 + Vector3.UP * 9.2
		var front := center + Vector3.UP * 11.1 - back * 1.9
		var finish: Color = obj.get("doors", layout.finish.wall_color(front, TEAK))
		furnish(center + Vector3.UP * 11.1, size, finish, 0.13)
		var facing := width * (span - 0.11) + back.abs() * 0.17 + Vector3.UP * 9.18
		rounded(front, facing, finish, 0.08)
		rounded(
			center + Vector3.UP * 6.47 - back * 1.55,
			width * (span - 0.16) + back.abs() * 0.32 + Vector3.UP * 0.13,
			Color("ffdeac"),
			0.04
		)


func _vanity(top: Vector3, dims: Vector3, width: Vector3, back: Vector3, obj: Dictionary) -> void:
	var length := width.dot(dims)
	var depth := back.abs().dot(dims)
	var board := dims + Vector3.UP * 0.6
	_surface(furnish(top - Vector3.UP * 0.3, board, IRON, 0.12), obj)
	landing(top - Vector3.UP * 0.3, board)
	var rear := top + back * (depth * 0.5 - 0.17)
	var height := 26.0 - top.y
	var glass := furnish(
		rear + Vector3.UP * (height / 2),
		width * length + back.abs() * 0.3 + Vector3.UP * height,
		Color("96b4b9")
	)
	if not _mirror and DisplayServer.get_name() != "headless":
		_mirror = preload("res://room_mirror.gd").new(glass, -back)
	furnish(
		rear - Vector3.UP * (top.y / 2),
		width * length + back.abs() * 0.3 + Vector3.UP * top.y,
		TEAK
	)
	for side in [-1, 1]:
		var leg: Vector3 = top + width * side * (length * 0.5 - 0.25)
		leg.y = 13
		furnish(leg, width * 0.5 + Vector3.UP * 26 + back.abs() * depth, TEAK, 0.11)


func _washer(top: Vector3, dims: Vector3, width: Vector3, back: Vector3) -> void:
	var size := dims + Vector3.UP * top.y
	var center := top - Vector3.UP * (top.y / 2)
	furnish(center, size, Color("e4ebee"), 0.26)
	landing(center, size)
	var face := center - back * (back.abs().dot(dims) * 0.5 + 0.06)
	var radius := width.dot(dims) * 0.34
	var ring := hoop(face, radius, 0.25, IRON)
	ring.quaternion = Quaternion(Vector3.UP, back)
	tube(face, radius, 0.12, NAVY).quaternion = ring.quaternion
	rounded(
		face + Vector3.UP * 3.1,
		width * (width.dot(dims) - 0.36) + back.abs() * 0.18 + Vector3.UP * 1.1,
		SAND,
		0.08
	)
	rounded(
		face + Vector3.UP * 3.1 - back * 0.12 + width * 1.2,
		width * 1.9 + back.abs() * 0.15 + Vector3.UP * 0.58,
		IRON,
		0.07
	)


func _oven(top: Vector3, width: Vector3, back: Vector3, depth: float) -> void:
	var tower := top + Vector3.UP * ((26 - top.y) / 2)
	furnish(tower, width * 5.65 + back.abs() * depth + Vector3.UP * (26 - top.y), TEAK, 0.09)
	var face := top - back * (depth * 0.5 + 0.13)
	rounded(
		face + Vector3.UP * 3.2, width * 5.49 + Vector3.UP * 6.1 + back.abs() * 0.31, IRON, 0.14
	)
	var glass := rounded(
		face + Vector3.UP * 2.68 - back * 0.18,
		width * 4.92 + Vector3.UP * 3.6 + back.abs() * 0.09,
		Color("111e2a"),
		0.04
	)
	var window := ShaderMaterial.new()
	window.shader = Glass
	window.set_shader_parameter("panel", Vector2(4.92, 3.6))
	glass.material_override = window
	for i in 3:
		var rack := face + Vector3.UP * (1.48 + i * 0.36) - back * 0.235
		rail(rack - width * 1.95, rack + width * 1.95, 0.045, Color("646068"))
	rail(
		face + Vector3.UP * 4.7 - width * 2.2 - back * 0.42,
		face + Vector3.UP * 4.7 + width * 2.2 - back * 0.42,
		0.24,
		SAND
	)
	for i in range(-1, 2):
		ball(face + Vector3.UP * 5.6 - back * 0.23 + width * i * 1.48, Vector3.ONE * 0.43, BRASS)


func _curtain(r: Rect2) -> void:
	var along := Vector3.RIGHT if r.size.x > r.size.y else Vector3.BACK
	var normal := Vector3.UP.cross(along)
	var center := Vector3(r.get_center().x, 13, r.get_center().y)
	if (center - Vector3(extent.x, 0, extent.y) / 2).dot(normal) > 0:
		normal = -normal
	var length := maxf(r.size.x, r.size.y)
	var face := normal.abs().dot(Vector3(r.size.x, 0, r.size.y)) * 0.5
	var count := ceili(length / 1.24)
	var spacing := length / count
	for i in count:
		var pos := center + along * ((i + 0.5) * spacing - length / 2)
		var edge := face
		for gap in layout.gaps:
			if not gap.has_point(Vector2(pos.x, pos.z)):
				continue
			var mid := Vector3(gap.get_center().x, 0, gap.get_center().y)
			var reach := normal.abs().dot(Vector3(gap.size.x, 0, gap.size.y)) * 0.5
			edge = maxf(edge, (mid - pos).dot(normal) + reach)
		pos += normal * (edge + 0.08 + 0.14 * cos(i * PI))
		var size := along * (spacing + 0.28) + Vector3.UP * 25.8 + normal.abs() * 0.78
		var fold := rounded(pos, size, LINEN, 0.38)
		fabric(fold, size, Color("cbbda8").darkened(0.105 if i % 2 else 0.0))
