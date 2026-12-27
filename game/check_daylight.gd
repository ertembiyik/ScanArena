extends SceneTree

const Home := preload("res://home.gd")
const Survey := preload("res://survey.gd")
const Villa := preload("res://villa.gd")
var camera := Camera3D.new()
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _capture(pos: Vector3, direction: Vector3) -> Image:
	camera.position = pos
	camera.look_at(pos + direction)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	return root.get_texture().get_image()


func _cross(pos: Vector3, direction: Vector3) -> void:
	# One world unit is ten centimetres. Compare either side of a 10 µm step.
	var shift := direction.normalized() * 0.00005
	var before := await _capture(pos - shift, direction)
	var after := await _capture(pos + shift, direction)
	var changed := 0
	var samples := 0
	var peak := 0.0
	for y in range(0, before.get_height(), 3):
		for x in range(0, before.get_width(), 3):
			var a := before.get_pixel(x, y)
			var b := after.get_pixel(x, y)
			peak = maxf(peak, a.get_luminance())
			if absf(a.get_luminance() - b.get_luminance()) > 0.05:
				changed += 1
			samples += 1
	var fraction := float(changed) / samples
	print("Crossing ", pos, " towards ", direction, " changed ", fraction)
	if fraction > 0.01 or peak < 0.12:
		push_error("Discontinuity or dark frame at %s" % pos)
		failures += 1


func _run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run with a rendering device")
		quit(1)
		return
	root.add_child(camera)
	camera.make_current()
	var villa := Villa.new()
	root.add_child(villa)
	for direction in [Vector3.RIGHT, Vector3.LEFT]:
		await _cross(Vector3(46, 1.65, 12), direction)
	villa.free()
	for path in OS.get_cmdline_user_args():
		var layout := Survey.new()
		var problem := layout.load_scan(path)
		if problem:
			push_error(problem)
			failures += 1
			continue
		var room := Home.new(layout)
		root.add_child(room)
		if room.starts.is_empty():
			push_error("No walkable start")
			failures += 1
		else:
			var start: Vector3 = room.starts[0]
			var toward := start.direction_to(room.rally).slide(Vector3.UP)
			await _cross(start + Vector3.UP * 1.65, toward)
		room.free()
	quit(1 if failures else 0)
