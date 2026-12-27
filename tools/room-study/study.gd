extends SceneTree

const Survey := preload("res://survey.gd")
const Home := preload("res://home.gd")

var viewport := SubViewport.new()
var camera := Camera3D.new()
var dir: String
var views: Dictionary
var room_basis: Transform3D
var style: ShaderMaterial


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() < 2:
		push_error("Pass the scan directory and reconstruction directory after --")
		quit(1)
		return
	dir = args[1]
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(dir.path_join("views.json")))
	if not parsed is Dictionary or parsed.is_empty():
		push_error("Missing comparison views")
		quit(1)
		return
	views = parsed
	var survey := Survey.new()
	var error := survey.load_scan(args[0])
	if not error.is_empty():
		push_error(error)
		quit(1)
		return
	viewport.size = Vector2i(768, 576)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.own_world_3d = true
	viewport.msaa_3d = Viewport.MSAA_2X
	root.add_child(viewport)
	var home := Home.new(survey)
	viewport.add_child(home)
	room_basis = Transform3D(
		survey._rotation.scaled(Vector3.ONE * 10.0),
		-Vector3(survey._origin.x, 10.0 * survey._floor_y, survey._origin.y)
	)
	viewport.add_child(camera)
	camera.current = true
	if not args.has("--skip-baseline"):
		await _capture("base")
	home.free()
	if args.has("--baseline"):
		quit()
		return
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.environment.background_mode = Environment.BG_COLOR
	world.environment.background_color = Color("766b5d")
	viewport.add_child(world)
	var model := _model()
	if not model:
		quit(1)
		return
	viewport.add_child(model)
	await _capture("study")
	quit()


func _model() -> MeshInstance3D:
	var data := FileAccess.get_file_as_bytes(dir.path_join("room.bin"))
	if data.is_empty() or data.size() % 72 != 0:
		push_error("Expected three 24-byte corners per triangle")
		return null
	var atlas := Image.load_from_file(dir.path_join("atlas.jpg"))
	if not atlas or atlas.is_empty():
		push_error("Missing photo atlas")
		return null
	var count := data.size() / 24
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = data.slice(0, count * 12).to_vector3_array()
	arrays[Mesh.ARRAY_TEX_UV] = data.slice(count * 12, count * 20).to_vector2_array()
	var image := Image.create_from_data(count, 1, false, Image.FORMAT_RGBA8, data.slice(count * 20))
	image.convert(Image.FORMAT_RGBAF)
	arrays[Mesh.ARRAY_COLOR] = image.get_data().to_color_array()
	var geom := ArrayMesh.new()
	geom.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var model := MeshInstance3D.new()
	model.mesh = geom
	model.transform = room_basis
	model.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	style = ShaderMaterial.new()
	style.shader = Shader.new()
	var source: String = get_script().resource_path.get_base_dir().path_join("finish.gdshader")
	style.shader.code = FileAccess.get_file_as_string(source)
	atlas.generate_mipmaps()
	style.set_shader_parameter("atlas", ImageTexture.create_from_image(atlas))
	model.material_override = style
	return model


func _capture(tag: String) -> void:
	for key in views:
		var view: Dictionary = views[key]
		var m: Array = view.transform
		var b := Basis(
			Vector3(-m[0][0], -m[1][0], -m[2][0]),
			Vector3(-m[0][1], -m[1][1], -m[2][1]),
			Vector3(m[0][2], m[1][2], m[2][2])
		)
		var pose := Transform3D(b, Vector3(m[0][3], m[1][3], m[2][3]))
		camera.transform = (room_basis * pose).orthonormalized()
		camera.fov = rad_to_deg(2 * atan(540.0 / view.intrinsics[1][1]))
		for i in 3:
			await process_frame
			RenderingServer.force_draw(false)
		var path := dir.path_join(tag + "-" + key + ".jpg")
		if viewport.get_texture().get_image().save_jpg(path, 0.96) != OK:
			push_error(path)
			quit(1)
			return
