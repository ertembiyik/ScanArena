extends Control

const INK := Color("0b243f")
const RADIUS := 71.0
const SCALE := 2.65
const MID := Vector2.ONE * RADIUS
var match_view
var _map_id := 0
var _map: TextureRect


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size = MID * 2
	position = Vector2(84, 22)
	_map = TextureRect.new()
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_map.size = size
	_map.show_behind_parent = true
	_map.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_map.material = ShaderMaterial.new()
	_map.material.shader = preload("res://radar.gdshader")
	add_child(_map)


func _cache(room) -> void:
	_map_id = room.get_instance_id()
	var image := Image.create_empty(room.extent.x, room.extent.y, false, Image.FORMAT_L8)
	for x in room.extent.x:
		for y in room.extent.y:
			if not room.grid.is_point_solid(Vector2i(x, y)):
				image.set_pixel(x, y, Color.WHITE)
	_map.texture = ImageTexture.create_from_image(image)


func _draw() -> void:
	if not match_view or match_view.phase != match_view.Phase.PLAY or match_view.exploring:
		return
	var player = match_view.runners[0]
	var room = match_view.arena
	if _map_id != room.get_instance_id():
		_cache(room)
	var yaw: float = player.rotation.y
	var origin: Vector3 = player.position
	_map.material.set_shader_parameter("origin", Vector2(origin.x, origin.z))
	_map.material.set_shader_parameter("heading", yaw)
	_map.material.set_shader_parameter("range_units", RADIUS / SCALE)
	draw_circle(MID, RADIUS, INK, false, 5, true)
	draw_circle(MID, RADIUS - 2, Color("72e4ff"), false, 1.5, true)
	for item in room.pickups.drops:
		if item.wait > 0:
			continue
		var pos := _pin(item.position - origin, yaw)
		if pos.distance_to(MID) > RADIUS - 8:
			continue
		var color: Color = room.pickups.TINT[item.kind]
		draw_circle(pos, 7, INK)
		if item.kind == "health":
			draw_rect(Rect2(pos - Vector2(5, 1.8), Vector2(10, 3.6)), color)
			draw_rect(Rect2(pos - Vector2(1.8, 5), Vector2(3.6, 10)), color)
		elif item.kind == "ammo":
			for i in [-1, 0, 1]:
				draw_rect(Rect2(pos + Vector2(3 * i - 1, -4), Vector2(2, 8)), color)
		else:
			draw_circle(pos, 4.5, color)
	for other in match_view.runners:
		if other.slot == 0 or other.charge <= 0 or (other.team and not other.in_view):
			continue
		var pos := _pin(other.position - origin, yaw)
		if pos.distance_to(MID) <= RADIUS - 8:
			draw_circle(pos, 6, INK)
			draw_circle(pos, 4.5, match_view.COLORS[other.team])
	draw_colored_polygon(
		PackedVector2Array(
			[MID + Vector2(0, -9), MID + Vector2(7, 7), MID + Vector2(0, 4), MID + Vector2(-7, 7)]
		),
		Color.WHITE
	)


func _pin(delta: Vector3, yaw: float) -> Vector2:
	return MID + Vector2(delta.x, delta.z).rotated(yaw) * SCALE
