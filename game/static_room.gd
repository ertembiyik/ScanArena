extends RefCounted

const CONTACT := preload("res://contact.gdshader")
const CELL := 24.0


static func bake(room: Node3D, extent: Vector2i, floor_mat: ShaderMaterial) -> void:
	var density := minf(6.0, 1536.0 / maxi(extent.x, extent.y))
	var size := Vector2i((Vector2(extent) * density).ceil())
	var image := Image.create_empty(size.x, size.y, false, Image.FORMAT_L8)
	image.fill(Color.WHITE)
	var scale := Vector2(size) / Vector2(extent)
	for child in room.get_children():
		var item := child as MeshInstance3D
		if not item or not is_equal_approx(item.position.y, 0.012):
			continue
		if item.material_override is ShaderMaterial and item.material_override.shader == CONTACT:
			_stamp(image, scale, item)
			item.free()
	image.generate_mipmaps()
	floor_mat.set_shader_parameter("contact", ImageTexture.create_from_image(image))


static func _stamp(image: Image, scale: Vector2, item: MeshInstance3D) -> void:
	var footprint: Vector2 = item.get_instance_shader_parameter("footprint")
	var softness: float = item.get_instance_shader_parameter("softness")
	var half := footprint * 0.5
	var center := Vector2(item.position.x, item.position.z)
	var bounds := item.transform * item.get_aabb()
	var low := Vector2i((Vector2(bounds.position.x, bounds.position.z) * scale).floor()).max(
		Vector2i.ZERO
	)
	var end := Vector2i((Vector2(bounds.end.x, bounds.end.z) * scale).ceil()).min(image.get_size())
	var angle := item.rotation.y
	for y in range(low.y, end.y):
		for x in range(low.x, end.x):
			var delta := ((Vector2(x, y) + Vector2.ONE * 0.5) / scale - center).rotated(angle)
			var distance := (delta.abs() - half).max(Vector2.ZERO).length()
			var fade := 1.0 - smoothstep(0.0, softness, distance)
			var light := image.get_pixel(x, y).r * (1.0 - 0.47 * fade * fade)
			image.set_pixel(x, y, Color(light, light, light))


static func batch(room: Node3D, excluded: Dictionary) -> void:
	var groups := {}
	for child in room.get_children():
		var item := child as MeshInstance3D
		if not item or item in excluded or not item.mesh is BoxMesh or item.get_child_count():
			continue
		if item.layers != 1 or item.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			continue
		var mat := item.material_override as StandardMaterial3D
		if not mat or mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED or not item.visible:
			continue
		var key := [mat, (item.position / CELL).floor()]
		if not groups.has(key):
			groups[key] = []
		groups[key].append(item)
	var cube := BoxMesh.new()
	for items: Array in groups.values():
		if items.size() < 3:
			continue
		var instances := MultiMesh.new()
		instances.transform_format = MultiMesh.TRANSFORM_3D
		instances.mesh = cube
		instances.instance_count = items.size()
		var batch := MultiMeshInstance3D.new()
		batch.material_override = items[0].material_override
		for i in items.size():
			var piece: MeshInstance3D = items[i]
			instances.set_instance_transform(i, piece.transform.scaled_local(piece.mesh.size))
			piece.free()
		batch.multimesh = instances
		room.add_child(batch)
