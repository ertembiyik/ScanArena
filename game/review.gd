extends Camera3D

const Home := preload("res://home.gd")
var room: Home
var id: String
var problem: String
var target := Vector2.INF
var reveal := 1.0
var confirming_discard := false


func _init(candidate: Home, name_id: String, error: String) -> void:
	room = candidate
	id = name_id
	problem = error


func _ready() -> void:
	if not room:
		return
	get_parent().add_child(room)
	room.cutaway(true)
	if room.starts.size() != 4:
		problem = "Find more open floor and scan it slowly"
	if room.layout.issues.size():
		target = room.layout.issues[0]
	projection = PROJECTION_ORTHOGONAL
	environment = Environment.new()
	environment.background_mode = Environment.BG_COLOR
	environment.background_color = Color("123752")
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("fff8f0")
	environment.ambient_light_energy = 0.62
	_frame()
	get_viewport().size_changed.connect(_frame)
	make_current()
	if DisplayServer.get_name() != "headless":
		create_tween().tween_method(_pose, 1.0, 0.0, 1.15).set_trans(Tween.TRANS_CUBIC).set_ease(
			Tween.EASE_OUT
		)
	else:
		_pose(0.0)


func _frame() -> void:
	_pose(reveal)


func _pose(progress: float) -> void:
	reveal = progress
	var center := Vector3(room.extent.x, 0, room.extent.y) * 0.5
	var top := Vector3.FORWARD if room.extent.x >= room.extent.y else Vector3.LEFT
	top = top.rotated(Vector3.UP, progress * 0.14)
	var lift := Vector3.UP.rotated(top.cross(Vector3.UP), progress * 0.51)
	position = center + lift * 160
	look_at(center, top)
	get_parent().hud.queue_redraw()
	var span := Vector2(room.extent)
	var aspect := get_viewport().get_visible_rect().size.aspect()
	size = (
		maxf(minf(span.x, span.y) / 0.625, maxf(span.x, span.y) / (aspect * 0.82))
		* (1.0 + progress * 0.18)
	)


func marker(p: Vector2) -> Vector2:
	return unproject_position(Vector3(p.x, 0, p.y))


func select(pos: Vector2) -> void:
	if not room:
		return
	for p in room.layout.issues:
		if marker(p).distance_to(pos) < 36:
			target = p
			return
	var ray := project_ray_normal(pos)
	var eye := project_ray_origin(pos)
	var hit := eye - ray * eye.y / ray.y
	var point := Vector2(hit.x, hit.z)
	if Rect2(Vector2.ZERO, room.extent).has_point(point):
		target = point


func aim() -> String:
	if not target.is_finite():
		return ""
	var point := room.layout.world_target(target)
	return "%f,%f" % [point.x, point.y]
