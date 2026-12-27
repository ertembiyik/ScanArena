extends Node

const REFLECTED := 1 << 17
var panel: MeshInstance3D
var face: Plane
var view := SubViewport.new()
var eye := Camera3D.new()
var silver := ShaderMaterial.new()
var backing: Material


func _init(surface: MeshInstance3D, normal: Vector3) -> void:
	panel = surface
	panel.layers = 1 << 16
	backing = panel.material_override
	face = Plane(normal, panel.position + normal * 0.15)
	view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	view.positional_shadow_atlas_size = 0
	add_child(view)
	eye.cull_mask = REFLECTED
	view.add_child(eye)
	silver.shader = preload("res://mirror.gdshader")
	silver.set_shader_parameter("scene", view.get_texture())


func _ready() -> void:
	# Only static room pieces in front of the glass can enter the reflection pass.
	for child in get_parent().get_children():
		if (
			child is MeshInstance3D
			and child.layers == 1
			and face.distance_to(child.position) > 0.01
		):
			child.layers |= REFLECTED


func _process(_delta: float) -> void:
	var viewport := get_viewport()
	if viewport.disable_3d or not panel.is_visible_in_tree():
		return
	var src := viewport.get_camera_3d()
	if not src or src.projection != Camera3D.PROJECTION_PERSPECTIVE:
		panel.material_override = backing
		return
	var pose := src.global_transform
	var distance := face.distance_to(pose.origin)
	if distance <= 0 or pose.origin.distance_squared_to(panel.position) > 38 * 38:
		panel.material_override = backing
		return
	if not _in_view(src):
		panel.material_override = backing
		return
	var aspect := viewport.get_visible_rect().size.aspect()
	var resolution := Vector2i(384, clampi(roundi(384 / aspect), 128, 512))
	var flip := Basis.from_scale(Vector3.ONE - face.normal.abs() * 2)
	pose.origin -= face.normal * (2 * distance)
	pose.basis = flip * pose.basis * Basis.from_scale(Vector3(-1, 1, 1))
	if (
		panel.material_override == silver
		and view.size == resolution
		and eye.global_transform.is_equal_approx(pose)
		and eye.fov == src.fov
		and eye.keep_aspect == src.keep_aspect
	):
		return
	view.size = resolution
	eye.global_transform = pose
	eye.fov = src.fov
	eye.keep_aspect = src.keep_aspect
	panel.material_override = silver
	view.render_target_update_mode = SubViewport.UPDATE_ONCE


func _in_view(src: Camera3D) -> bool:
	var bounds := panel.global_transform * panel.get_aabb()
	for plane in src.get_frustum():
		if plane.is_point_over(bounds.get_support(-plane.normal)):
			return false
	return true
