extends "res://toys.gd"

const IRON := Color("21303a")
const TEAK := Color("c98851")
const WALNUT := Color("955137")
const PLASTER := Color("ffe9c5")
const LINEN := Color("eac994")
const SAND := Color("fff2d9")
const BRASS := Color("efae54")
const Daylight := preload("res://daylight.gd")
const TILE := 1.0
const CLEARANCE := 0.53
var pickups: Node3D
var reflections: Node
var grid := AStarGrid2D.new()
var extent := Vector2i.ZERO
var obstacles: Array[AABB] = []
var cushions: Dictionary[AABB, MeshInstance3D] = {}
var surfaces: Array[AABB] = []
var routes := preload("res://routes.gd").new()
var starts: Array = []
var returns: Array = []
var _springs: Dictionary[MeshInstance3D, Tween] = {}
var _rounded := {}
var _contact := ShaderMaterial.new()


func _ready() -> void:
	_contact.shader = preload("res://contact.gdshader")
	grid.region = Rect2i(Vector2i.ZERO, extent)
	grid.cell_size = Vector2.ONE * TILE
	grid.offset = grid.cell_size / 2
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	var mid := Vector3(extent.x * 0.5, -0.5, extent.y * 0.5)
	var floor_body := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	hit.shape = BoxShape3D.new()
	hit.shape.size = Vector3(extent.x, 1, extent.y)
	hit.position = mid
	floor_body.add_child(hit)
	add_child(floor_body)


func cell_at(pos: Vector3) -> Vector2i:
	var cell := Vector2i(floori(pos.x / TILE), floori(pos.z / TILE)).clamp(
		Vector2i.ZERO, extent - Vector2i.ONE
	)
	if not grid.is_point_solid(cell):
		return cell
	var best := INF
	var result := cell
	for x in range(cell.x - 2, cell.x + 3):
		for z in range(cell.y - 2, cell.y + 3):
			var candidate := Vector2i(x, z)
			if grid.is_in_boundsv(candidate) and not grid.is_point_solid(candidate):
				var dist := grid.get_point_position(candidate).distance_squared_to(
					Vector2(pos.x, pos.z)
				)
				if dist < best:
					result = candidate
					best = dist
	return result


func solid(center: Vector3, size: Vector3, yaw := 0.0) -> StaticBody3D:
	var body := StaticBody3D.new()
	var hit := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	hit.shape = shape
	body.add_child(hit)
	add_child(body)
	body.position = center
	body.rotation.y = yaw
	var bounds := body.transform * AABB(-size / 2, size)
	obstacles.append(bounds)
	if center.y - size.y / 2 > 1.7:
		return body
	for cell in footprint(center, size, yaw):
		grid.set_point_solid(cell)
	return body


func footprint(center: Vector3, size: Vector3, yaw := 0.0) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var half := Vector2(size.x, size.z) * 0.5 + Vector2.ONE * CLEARANCE
	var radius := ceili(half.length())
	var middle := Vector2(center.x, center.z)
	var cells := (
		Rect2i(Vector2i(middle) - Vector2i.ONE * radius, Vector2i.ONE * (2 * radius + 1))
		. intersection(grid.region)
	)
	for x in range(cells.position.x, cells.end.x):
		for z in range(cells.position.y, cells.end.y):
			var cell := Vector2i(x, z)
			var offset := (grid.get_point_position(cell) - middle).rotated(yaw).abs()
			if offset.x <= half.x and offset.y <= half.y:
				result.append(cell)
	return result


func make_seat(
	top: Vector3, dims: Vector3, width: Vector3, color: Color, count: int
) -> Array[MeshInstance3D]:
	var pads: Array[MeshInstance3D] = []
	var base := Vector3(top.x, 0, top.z)
	var height := minf(top.y * 0.34, 1.32)
	var frame := dims + Vector3.UP * (top.y - height)
	var support := rounded(base + Vector3.UP * frame.y / 2, frame, color, 0.35)
	fabric(support, frame, color.darkened(0.07))
	contact(base, dims.x, dims.z)
	var body := dims + Vector3.UP * top.y
	solid(top - Vector3.UP * top.y / 2, body)
	landing(top - Vector3.UP * top.y / 2, body)
	var span := dims.dot(width)
	var size := body - width * (span - span / count + 0.06)
	size.y = height
	for i in count:
		var at := top + width * span * ((i + 0.5) / count - 0.5)
		var pad := rounded(at - Vector3.UP * height * 0.5, size, color, 0.41)
		fabric(pad, size, color)
		pad.material_override.set_shader_parameter("seat", true)
		cushions[AABB(at - size / 2, size)] = pad
		pads.append(pad)
	return pads


func fabric(item: MeshInstance3D, size: Vector3, color: Color) -> void:
	var cloth := ShaderMaterial.new()
	cloth.shader = preload("res://cloth.gdshader")
	cloth.set_shader_parameter("dye", color)
	cloth.set_shader_parameter("half_size", size * 0.5)
	item.material_override = cloth


func soft_at(pos: Vector3) -> bool:
	for cushion in cushions:
		if cushion.grow(0.05).has_point(pos):
			return true
	return false


func compress(pos: Vector3, weight: float) -> void:
	for bounds in cushions:
		if not bounds.grow(0.05).has_point(pos):
			continue
		var pad := cushions[bounds]
		if _springs.has(pad) and _springs[pad].is_valid():
			_springs[pad].kill()
		var spring := pad.create_tween()
		_springs[pad] = spring
		var rest := bounds.position.y
		var dip := weight * 0.22
		spring.tween_property(pad, "scale:y", 1.0 - dip, 0.065)
		spring.parallel().tween_property(pad, "position:y", rest - bounds.size.y * dip * 0.5, 0.065)
		spring.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		spring.tween_property(pad, "scale:y", 1.0, 0.31)
		spring.parallel().tween_property(pad, "position:y", rest, 0.31)
		return


func landing(center: Vector3, size: Vector3) -> void:
	surfaces.append(AABB(center - size / 2, size))


func furnish(
	center: Vector3, size: Vector3, color: Color, bevel := 0.0, yaw := 0.0
) -> MeshInstance3D:
	var item := rounded(center, size, color, bevel) if bevel > 0 else box(center, size, color)
	item.rotation.y = yaw
	if center.y - size.y / 2 < 0.04 and minf(size.x, size.z) > 0.5:
		contact(Vector3(center.x, 0, center.z), size.x, size.z, 2.3, yaw)
	solid(center, size, yaw)
	return item


func rounded(pos: Vector3, size: Vector3, color: Color, radius: float) -> MeshInstance3D:
	var key := Vector4(size.x, size.y, size.z, radius)
	if not _rounded.has(key):
		_rounded[key] = _bevel(size, radius)
	var item := MeshInstance3D.new()
	item.mesh = _rounded[key]
	item.material_override = paint(color)
	add_child(item)
	item.position = pos
	return item


func _bevel(size: Vector3, radius: float) -> ArrayMesh:
	var block := BoxMesh.new()
	var steps := 4 if OS.has_feature("mobile") else 5
	block.subdivide_width = steps * 2 - 1
	block.subdivide_depth = steps * 2 - 1
	block.subdivide_height = steps * 2 - 1
	var arrays := block.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var half := size * 0.5
	radius = minf(radius, half[half.min_axis_index()] * 0.99)
	var inner := half - Vector3.ONE * radius
	for i in vertices.size():
		var p := vertices[i] * steps
		# Keep the same interior grid for cloth while using fewer bevel rings on mobile.
		var edge := p.clampf(-1, 1) * inner
		var normal := (p.sign() * (p.abs() - Vector3.ONE).max(Vector3.ZERO)).normalized()
		vertices[i] = edge + normal * radius
		normals[i] = normal
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


func rail(start: Vector3, end: Vector3, width: float, color: Color) -> MeshInstance3D:
	var bar := box((start + end) * 0.5, Vector3(width, width, start.distance_to(end)), color)
	bar.look_at(end, Vector3.RIGHT if (end - start).normalized().abs().y > 0.999 else Vector3.UP)
	return bar


func contact(
	pos: Vector3, width: float, depth: float, softness := 2.2, yaw := 0.0
) -> MeshInstance3D:
	var shade := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(width, depth) + Vector2.ONE * softness * 2
	shade.mesh = plane
	shade.layers = 1 << 16
	shade.material_override = _contact
	shade.set_instance_shader_parameter("footprint", Vector2(width, depth))
	shade.set_instance_shader_parameter("softness", softness)
	shade.position = pos + Vector3.UP * 0.012
	shade.rotation.y = yaw
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(shade)
	return shade


func vessel(base: Vector3, size: float, color: Color) -> void:
	ball(base + Vector3.UP * size * 0.42, Vector3(0.79, 0.89, 0.79) * size, color)
	tube(base + Vector3.UP * size * 0.79, 0.22 * size, 0.4 * size, color, 1.6)
	tube(base + Vector3.UP * size, 0.26 * size, 0.075 * size, color)
	tube(base + Vector3.UP * size * 1.04, 0.19 * size, 0.01 * size, IRON)


func hoop(pos: Vector3, radius: float, thickness: float, color: Color) -> MeshInstance3D:
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - thickness
	mesh.outer_radius = radius + thickness
	mesh.rings = 36
	mesh.ring_segments = 8
	return piece(mesh, pos, color)


func laptop(at: Vector3, yaw := 0.0) -> Node3D:
	var computer := Node3D.new()
	add_child(computer)
	var base := rounded(Vector3.UP * 0.07, Vector3(3.1, 0.14, 2.1), IRON, 0.06)
	var keys := box(Vector3(0, 0.15, 0.35), Vector3(2.8, 0.02, 1.15), IRON)
	keys.material_override = _panel(false)
	var trackpad := box(Vector3(0, 0.15, -0.6), Vector3(1.12, 0.02, 0.62), Color("495767"))
	var lid := rounded(Vector3(0, 1.05, 1.28), Vector3(3.1, 1.95, 0.12), IRON, 0.05)
	lid.rotation.x = 0.26
	var screen := box(Vector3(0, 1.06, 1.2), Vector3(2.9, 1.7, 0.025), IRON)
	screen.rotation.x = lid.rotation.x
	screen.material_override = _panel(true)
	for item in [base, keys, trackpad, lid, screen]:
		item.reparent(computer, false)
	contact(Vector3.ZERO, 3.1, 2.1, 0.55).reparent(computer, false)
	computer.position = at
	computer.rotation.y = yaw
	return computer


func _panel(screen: bool) -> StandardMaterial3D:
	var image := Image.create_empty(256, 128, false, Image.FORMAT_RGB8)
	image.fill(Color("1d2537") if screen else Color("647484"))
	if screen:
		for i in 11:
			var ink := Color("7ab8dd") if i % 3 else Color("efb688")
			image.fill_rect(Rect2i(19 + i % 3 * 6, 12 + 10 * i, 48 + (47 * i) % 142, 4), ink)
	else:
		for x in 12:
			for y in 5:
				image.fill_rect(Rect2i(4 + x * 21, 4 + y * 25, 17, 20), Color("152030"))
	image.generate_mipmaps()
	var material := StandardMaterial3D.new()
	material.albedo_texture = ImageTexture.create_from_image(image)
	material.uv1_scale = Vector3(3, 2, 1)
	material.roughness = 0.5
	return material


func _plant(at: Vector3, height: float) -> void:
	var fern := preload("res://art/fern_02/fern_02.gltf").instantiate()
	var choice := absi(roundi(at.x * 7 + at.z)) % fern.get_child_count()
	var clump := fern.get_child(choice) as MeshInstance3D
	fern.remove_child(clump)
	fern.free()
	clump.position = at
	clump.rotation.y = at.x * 8.37 + at.z
	clump.scale = Vector3.ONE * height / clump.get_aabb().size.y
	add_child(clump)


func houseplant(base: Vector3, width: float) -> void:
	var plant := preload("res://art/potted_plant_02/potted_plant_02.gltf").instantiate() as Node3D
	plant.position = base
	plant.rotation.y = base.x * 0.8
	plant.scale = Vector3.ONE * width / 0.474
	add_child(plant)
	contact(base, width * 0.74, width * 0.74, 1.1)
