extends SceneTree

const Home := preload("res://home.gd")
const Lanes := preload("res://lanes.gd")
const Survey := preload("res://survey.gd")
const Pickups := preload("res://pickups.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	var args := OS.get_cmdline_user_args()
	_check(not args.is_empty(), "Expected one or more regression scans")
	for folder in args:
		var survey := Survey.new()
		var error := survey.load_scan(folder)
		_check(error.is_empty(), error)
		if error.is_empty():
			var room := Home.new(survey)
			root.add_child(room)
			await physics_frame
			await physics_frame
			_check(room.starts.size() == 4, "Missing team starts")
			if room.starts.size() == 4:
				_layout(room)
			room.free()
	print("Layout failures = ", failures)
	quit(1 if failures else 0)


func _layout(room: Home) -> void:
	var state := room.get_world_3d().direct_space_state
	var center := room.cell_at(room.rally)
	for i in 4:
		var start: Vector3 = room.starts[i]
		var top := PhysicsRayQueryParameters3D.create(
			start + Vector3.UP, start + Vector3.UP * 13, 1
		)
		_check(state.intersect_ray(top).is_empty(), "Starts underneath furniture")
		var route := room.grid.get_point_path(room.cell_at(start), center)
		_check(not route.is_empty(), "Cannot reach meeting point")
		for j in 4:
			if j == i:
				continue
			var enemy: Vector3 = room.starts[j]
			_check(start.distance_to(enemy) >= 3.5, "Overlapping starts")
			if i < 2 and j >= 2:
				var ray := PhysicsRayQueryParameters3D.create(
					start + Lanes.EYE, enemy + Lanes.EYE, 1
				)
				_check(not state.intersect_ray(ray).is_empty(), "Opening line of fire")
	for options in room.returns:
		_check(options.size() > 2, "No fallback spawn")
		for point in options:
			_check(
				not room.grid.get_id_path(room.cell_at(point), center).is_empty(),
				"Unreachable alternate spawn"
			)
	var supplies := Pickups.new()
	room.add_child(supplies)
	supplies.install(room)
	var visible := 0
	for drop in supplies.drops:
		if Lanes.clear_view(room, room.starts[0], drop.position):
			visible += 1
		for spawn in room.starts:
			_check(spawn.distance_to(drop.position) >= 8, "Supplies crowd spawn")
	_check(visible < 2, "Too many supplies visible at spawn")
	var lane := room.grid.get_point_path(room.cell_at(room.starts[0]), room.cell_at(room.starts[2]))
	var distance := 0.0
	for i in range(1, lane.size()):
		distance += lane[i - 1].distance_to(lane[i])
	_check(distance >= 40 and distance <= 80, "Team separation outside expected range")
	print(
		room.extent,
		" starts ",
		room.starts,
		" walk ",
		distance,
		" supplies ",
		supplies.drops.size(),
		" visible ",
		visible
	)
