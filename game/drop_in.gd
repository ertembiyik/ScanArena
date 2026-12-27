extends Camera3D

const DURATION := 1.95
var elapsed := 0.0
var destination: Transform3D
var room
var marker := ColorRect.new()
var origin: Vector3
var heading: float


func _init(arena, player_view: Camera3D) -> void:
	room = arena
	destination = player_view.global_transform
	var span := Vector2(room.extent)
	origin = Vector3(span.x, 0, span.y) * 0.5
	var along := PI / 2 if span.y > span.x else 0.0
	var player_yaw := destination.basis.get_euler().y
	if absf(angle_difference(along, player_yaw)) > PI / 2:
		along += PI
	heading = along + clampf(angle_difference(along, player_yaw), -0.2, 0.2)
	near = player_view.near
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("102d46")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("fff5eb")
	environment.ambient_light_energy = 0.66


func _ready() -> void:
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(marker)
	marker.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
	marker.material = ShaderMaterial.new()
	marker.material.shader = preload("res://drop_in.gdshader")
	room.cutaway(true)
	make_current()
	advance(0)


func advance(dt: float) -> bool:
	elapsed = minf(DURATION, elapsed + dt)
	var t := elapsed / DURATION
	var screen := get_viewport().get_visible_rect().size
	var span := Vector2(room.extent)
	var height := minf(span.x, span.y)
	var wide := maxf(span.x, span.y)
	height = maxf(height * 1.15, wide / screen.aspect() * 0.94) + 12
	var focus := smoothstep(0.04, 0.66, t)
	var zoom := smoothstep(0.14, 0.97, t)
	var pitch := lerpf(-1.34, -PI * 0.5, focus)
	pitch = lerpf(pitch, destination.basis.get_euler().x, smoothstep(0.64, 1, t))
	var yaw := lerp_angle(heading, destination.basis.get_euler().y, focus)
	rotation = Vector3(pitch, yaw, 0)
	var center := origin.lerp(destination.origin, focus)
	fov = 66 + 6 * zoom + 9 * sin(PI * zoom)
	var distance := lerpf(height, 0.0, zoom)
	position = center + Vector3.UP * distance
	position += basis.z.slide(Vector3.UP) * distance * (1 - focus)
	if t > 0.48 and not room.roof.visible:
		room.raise_walls(smoothstep(0.48, 0.77, t))
	if not room.roof.visible and position.y < 22 and t >= 0.77:
		room.cutaway(false)
		environment = null
	marker.material.set_shader_parameter("progress", t)
	if t < 0.66:
		marker.material.set_shader_parameter(
			"beacon", unproject_position(destination.origin) / screen
		)
	return elapsed >= DURATION


func finish() -> void:
	room.cutaway(false)
	queue_free()
