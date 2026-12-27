extends RefCounted

const GARDEN := preload("res://art/surfaces/garden.hdr")
const CLOTH := preload("res://cloth.gdshader")
const COUNTER := preload("res://countertop.gdshader")
const LIME := preload("res://art/surfaces/lime.jpg")
const RELIEF := preload("res://art/surfaces/lime_relief.jpg")
const TIMBER := preload("res://timber.gdshader")
const SUN := Vector3(-0.46, 0.57, -0.78)


static func sky(room: Node3D, windows: Array, villa: bool) -> void:
	var world := WorldEnvironment.new()
	var env := Environment.new()
	var panorama := PanoramaSkyMaterial.new()
	panorama.panorama = GARDEN
	panorama.energy_multiplier = 0.70
	env.sky = Sky.new()
	env.sky_rotation.y = 1.35
	env.sky.sky_material = panorama
	env.sky.radiance_size = Sky.RADIANCE_SIZE_128
	env.background_mode = Environment.BG_SKY
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("d3def7")
	env.ambient_light_sky_contribution = 0.0
	env.ambient_light_energy = 0.14
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.25
	if RenderingServer.get_current_rendering_method() == "forward_plus":
		env.ssao_enabled = true
		env.ssao_radius = 2.25
		env.ssao_intensity = 3.4
		env.ssao_detail = 0.95
		env.ssao_light_affect = 0.32
		env.ssil_enabled = true
		env.ssil_radius = 5.0
		env.ssil_intensity = 0.5
	env.glow_enabled = true
	env.glow_intensity = 0.46
	env.glow_hdr_threshold = 1.75
	env.fog_enabled = true
	env.fog_sky_affect = 0.06
	env.fog_density = 0.00062 if villa else 0.00038
	env.fog_light_color = Color("fff0da")
	env.fog_light_energy = 0.55
	env.fog_sun_scatter = 0.15
	world.environment = env
	room.add_child(world)
	var sun := DirectionalLight3D.new()
	sun.light_color = Color("ffe0b3")
	sun.light_energy = 4.2 if villa else 3.1
	sun.basis = Basis.looking_at(-SUN)
	sun.shadow_enabled = true
	sun.shadow_normal_bias = 0.6
	sun.shadow_bias = 0.024
	sun.shadow_blur = 1.35
	sun.directional_shadow_max_distance = 135
	sun.directional_shadow_blend_splits = true
	room.add_child(sun)
	for position: Vector3 in windows:
		lamp(room, position, Color("dceaff"), 2.4, 38, false)


static func lamp(
	room: Node3D, at: Vector3, tint: Color, energy: float, reach: float, shadows: bool
) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = tint
	light.light_energy = energy
	light.omni_attenuation = 0.72
	light.omni_range = reach
	light.light_specular = 0.18
	light.shadow_enabled = shadows
	if OS.has_feature("mobile"):
		# Keep moving players out of the room lamps' cached shadow maps.
		light.shadow_caster_mask = 1
	light.shadow_blur = 1.65
	light.shadow_normal_bias = 0.4
	room.add_child(light)


static func finish(room, floor_mat: ShaderMaterial, walls: ShaderMaterial) -> void:
	var oak := ShaderMaterial.new()
	oak.shader = TIMBER
	oak.set_shader_parameter("wood", preload("res://art/surfaces/oak.jpg"))
	oak.set_shader_parameter("relief", preload("res://art/surfaces/oak_relief.jpg"))
	walls.set_shader_parameter("lime", LIME)
	walls.set_shader_parameter("relief", RELIEF)
	floor_mat.set_shader_parameter("rock", LIME)
	floor_mat.set_shader_parameter("relief", RELIEF)
	var walnut := oak.duplicate() as ShaderMaterial
	walnut.set_shader_parameter("stain", Color("995f42"))
	var solid := {
		room.paint(room.TEAK): oak, room.paint(room.WALNUT): walnut, room.paint(room.PLASTER): walls
	}
	room.paint(room.IRON).albedo_color = Color("29292a")
	room.paint(room.IRON).metallic = 0.62
	room.paint(room.IRON).roughness = 0.32
	room.paint(room.BRASS).metallic = 0.78
	room.paint(room.BRASS).roughness = 0.28
	var planes: Array[ShaderMaterial] = [floor_mat]
	var surfaces := {walls: true, floor_mat: true, oak: true, walnut: true}
	var field := preload("res://radiance.gd").new(room.extent)
	for child in room.get_children():
		if child is OmniLight3D:
			field.lights.append(child)
		if not child is MeshInstance3D:
			continue
		var item := child as MeshInstance3D
		var mat := item.material_override
		if solid.has(mat):
			mat = solid[mat]
			item.material_override = mat
		if mat is ShaderMaterial:
			if mat.shader == COUNTER:
				mat.set_shader_parameter("stone", preload("res://art/surfaces/stone.jpg"))
				mat.set_shader_parameter("relief", preload("res://art/surfaces/stone_relief.jpg"))
			if mat.shader == CLOTH:
				mat.set_shader_parameter("weft", preload("res://art/surfaces/cloth.jpg"))
				mat.set_shader_parameter("relief", preload("res://art/surfaces/cloth_relief.jpg"))
			if mat.shader == preload("res://pool.gdshader"):
				planes.append(mat)
			if mat.shader in [CLOTH, COUNTER]:
				surfaces[mat] = true
		if mat is ShaderMaterial and mat in planes:
			item.layers = (1 << 16) | preload("res://room_mirror.gd").REFLECTED
			continue
		if item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			continue
		var bounds := item.transform * item.get_aabb()
		if bounds.end.y <= 0.0:
			item.layers = 1 << 16
			continue
		if (
			bounds.size.length_squared() > 8
			and (
				bounds.size[bounds.size.min_axis_index()] > 0.17
				or item.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			)
		):
			field.block(bounds, mat == oak or mat == walnut)
	if DisplayServer.get_name() == "headless":
		return
	if OS.has_feature("mobile"):
		preload("res://static_room.gd").bake(room, room.extent, floor_mat)
	var volume := field.bake(SUN)
	for material: ShaderMaterial in surfaces:
		material.set_shader_parameter("field", volume)
		material.set_shader_parameter("volume_size", field.span)
	room.reflections = preload("res://floor_view.gd").new(planes)
	room.add_child(room.reflections)
