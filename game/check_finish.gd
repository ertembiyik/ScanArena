extends SceneTree

const Finish := preload("res://scan_finish.gd")
const Survey := preload("res://survey.gd")
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	var finish := Finish.new()
	var frame := {
		"file_path": "view-001.jpg",
		"fl_x": 450.0,
		"fl_y": 450.0,
		"cx": 320.0,
		"cy": 240.0,
		"w": 640.0,
		"h": 480.0,
		"transform_matrix":
		[[1.0, 0.0, 0.0, 1.0], [0.0, 1.0, 0.0, 2.0], [0.0, 0.0, 1.0, 3.0], [0.0, 0.0, 0.0, 1.0]]
	}
	var camera := finish._camera(frame, Basis.IDENTITY, Vector3(10, 20, 30))
	_check(camera.eye == Vector3.ZERO, "Pose not transformed into room coordinates")
	_check(
		finish._covers(camera, Vector3.FORWARD * 10, Vector3.RIGHT, Vector3.UP), "Visible surface"
	)
	_check(not finish._covers(camera, Vector3.BACK, Vector3.RIGHT, Vector3.UP), "Behind camera")
	_check(
		not finish._covers(camera, Vector3.FORWARD * 2, Vector3.RIGHT * 10, Vector3.UP),
		"Clipped surface"
	)
	for broken in [
		{"file_path": "view-../.jpg"},
		{"transform_matrix": [[], [], [], []]},
		{"fl_x": 0.0},
		{"h": 320.0}
	]:
		_check(
			finish._camera(frame.merged(broken, true), Basis.IDENTITY, Vector3.ZERO).is_empty(),
			"Malformed pose"
		)
	var room := Survey.new()
	room.extent = Vector2i(24, 24)
	for n in 40:
		finish.points.append(Vector3((n % 10) + 0.2, 0, (n / 10) + 0.2))
		finish.colors.append(Color("c03a3a"))
	finish.measure("user://missing-scan", room)
	_check(
		finish.floor_map != null and not finish.grain and not finish.wall_map, "Point-only fallback"
	)
	_check(finish.floor_map.get_pixel(18, 18).a == 0, "Painted an unseen area")
	var args := OS.get_cmdline_user_args()
	var reference := args.has("--reference")
	args.erase("--reference")
	for path in args:
		var saved := Survey.new()
		_check(saved.load_scan(path).is_empty(), "Scan import")
		_check(saved.finish.floor_map != null and saved.finish.wall_map != null, "Missing surfaces")
		_check(saved.finish.points.is_empty() and saved.finish.colors.is_empty(), "Retained cloud")
		if reference and path == args[0]:
			_check(saved.finish.grain != null, "Missing stone sample")
			_check(saved.details.screens.any(func(s): return s.has("photo")), "Missing TV image")
		print("Decor ", saved.decor.items.map(func(item): return item.kind))
	print("Finish failures = ", failures)
	quit(1 if failures else 0)
