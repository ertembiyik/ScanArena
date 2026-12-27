extends RefCounted

const SAMPLES := 2


static func bake(
	extent: Vector2i, obstacles: Array[AABB], floor_material: ShaderMaterial
) -> ShaderMaterial:
	var size := extent * SAMPLES
	var field := Image.create_empty(size.x, size.y, false, Image.FORMAT_L8)
	var bounds := Rect2i(Vector2i.ZERO, size)
	for block: AABB in obstacles:
		if block.position.y > 2 or block.end.y < 1:
			continue
		var start := Vector2(block.position.x, block.position.z) * SAMPLES
		var end := Vector2(block.end.x, block.end.z) * SAMPLES
		var rect := Rect2i(Vector2i(start.floor()), Vector2i(end.ceil() - start.floor()))
		if bounds.intersects(rect):
			field.fill_rect(rect.intersection(bounds), Color.WHITE)
	# Mip levels approximate the fraction of nearby floor hidden from the sky.
	field.generate_mipmaps()
	var occlusion := ImageTexture.create_from_image(field)
	var plaster := ShaderMaterial.new()
	plaster.shader = preload("res://plaster.gdshader")
	for surface in [floor_material, plaster]:
		surface.set_shader_parameter("cover", occlusion)
		surface.set_shader_parameter("room_size", Vector2(extent))
	return plaster


static func illuminate(home) -> void:
	var anchors: Array[Vector3] = []
	for obj in home.layout.objects:
		if anchors.size() >= 5:
			break
		if obj.kind not in ["bed", "sofa", "table", "counter", "vanity"]:
			continue
		var rect: Rect2 = obj.rect
		if rect.get_area() < 48:
			continue
		var mid := rect.get_center()
		var lamp := Vector3(mid.x, 21, mid.y)
		if obj.kind in ["counter", "vanity"]:
			lamp -= Vector3(obj.back.x, 0, obj.back.y) * 4
		if anchors.any(func(p): return p.distance_to(lamp) < 15):
			continue
		anchors.append(lamp)
		preload("res://daylight.gd").lamp(home, lamp, Color("ffdbab"), 4.2, 32, anchors.size() <= 3)
