extends Node

var interval := 1
var _surfaces: Array[ShaderMaterial]
var _view := SubViewport.new()
var _lens := Camera3D.new()
var _active := false
var _last_tick := -1


func _init(surfaces: Array[ShaderMaterial]) -> void:
	_surfaces = surfaces
	_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	_view.positional_shadow_atlas_size = 0
	_view.use_hdr_2d = true
	add_child(_view)
	_lens.cull_mask = 1 | 2
	_view.add_child(_lens)


func _ready() -> void:
	for surface in _surfaces:
		surface.set_shader_parameter("reflection", _view.get_texture())


func _process(_dt: float) -> void:
	var viewport := get_viewport()
	var camera := viewport.get_camera_3d()
	var active: bool = (
		not viewport.disable_3d
		and get_parent().is_visible_in_tree()
		and camera
		and camera.projection == Camera3D.PROJECTION_PERSPECTIVE
		and camera.global_position.y > 0
	)
	if active != _active:
		_active = active
		_last_tick = -1
		for surface in _surfaces:
			surface.set_shader_parameter("reflecting", active)
	if not active:
		return
	# Floor reflections include players, which advance once per physics tick.
	var tick := Engine.get_physics_frames()
	if OS.has_feature("mobile") and _last_tick >= 0 and tick - _last_tick < interval:
		return
	_last_tick = tick
	var projection := (
		camera.get_camera_projection() * Projection(camera.global_transform.affine_inverse())
	)
	for surface in _surfaces:
		surface.set_shader_parameter("reflection_projection", projection)
	var rect := viewport.get_visible_rect()
	var width := 456 if OS.has_feature("mobile") else 896
	_view.size = Vector2i(width, maxi(1, roundi(width / rect.size.aspect())))
	var pose := camera.global_transform
	pose.origin.y = -pose.origin.y
	var flip := Basis.from_scale(Vector3(1, -1, 1))
	pose.basis = flip * pose.basis * flip
	_lens.global_transform = pose
	_lens.keep_aspect = camera.keep_aspect
	_lens.fov = camera.fov
	_lens.near = camera.near
	_lens.far = camera.far
	_view.render_target_update_mode = SubViewport.UPDATE_ONCE
