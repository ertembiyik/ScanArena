extends SceneTree

const Survey := preload("res://survey.gd")
const Evidence := preload("res://scan_context.gd")
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	var sofa := Rect2(0, 0, 10.5, 15)
	var table := Rect2(9, 0, 10.5, 9)
	_check(Survey._separate(table, sofa) == Rect2(10.5, 0, 9, 9), "Touching table disappeared")
	_check(not Survey._separate(sofa, sofa).has_area(), "Duplicate surface")
	_check(Survey._separate(sofa, table).end.x == 9, "Wrong side trimmed")
	_wall_runs()
	_surface_color()
	_views()
	_masks()
	_reflection(false, true)
	_reflection(true, true)
	_reflection(false, false)
	for path in OS.get_cmdline_user_args():
		_recording(path)
	print("Reconstruction failures = ", failures)
	quit(1 if failures else 0)


func _wall_runs() -> void:
	var survey := Survey.new()
	survey.extent = Vector2i(48, 48)
	for row in [1, 3, 5, 7, 9]:
		for x in 16:
			if row == 1 and x == 7:
				continue
			var key := Vector2i(x, row)
			var solid: bool = (row in [1, 9] and x < 5) or row == 3 or (row == 7 and x < 4)
			survey._partitions[key] = 12.0 if solid else 4.0
			survey._labels[key] = {1: survey._partitions[key]}
	survey.context.views.append({"eye": Vector3(11.25, 14, 5.25)})
	survey._extract()
	_check(survey.walls.has(Rect2(0, 1.5, 10.5, 1.5)), "Partial wall or opening lost")
	_check(survey.walls.has(Rect2(0, 4.5, 10.5, 1.5)), "Missing left side of passage")
	_check(survey.walls.has(Rect2(12, 4.5, 12, 1.5)), "Missing right side of passage")
	_check(survey.walls.has(Rect2(0, 13.5, 7.5, 1.5)), "Sparse tail erased a solid wall")
	_check(survey.walls.size() == 4, "Unanchored wall from sparse evidence")


func _surface_color() -> void:
	var survey := Survey.new()
	survey.extent = Vector2i(12, 12)
	var region := {}
	for x in 3:
		for z in 3:
			region[Vector2i(x, z)] = 7.2
			survey._colors[Vector3i(x, 7, z)] = Vector4(20, 30, 100, 1)
			survey._colors[Vector3i(x, 3, z)] = Vector4(2000, 0, 0, 10)
	survey._furniture(region)
	var tint: Color = survey.objects[0].color
	_check(tint.b > tint.r * 2, "Table legs recolored the top")


func _views() -> void:
	var evidence := Evidence.new()
	var point := Vector3(0, 10, -10)
	var view := {"eye": Vector3(0, 10, 0), "forward": Vector3.FORWARD, "scores": {"bed": 0.9}}
	evidence.views.append(view)
	_check(evidence.votes(point).is_empty(), "One frame overruled geometry")
	var second := view.duplicate()
	second.eye.x += 2
	evidence.views.append(second)
	_check(evidence.votes(point).get("bed", 0) > 1, "Two views did not agree")
	_check(evidence.votes(-point).is_empty(), "Object behind camera")
	evidence.set_walls([Rect2(-10, -5, 20, 1)], Vector2.ZERO)
	_check(evidence.votes(point).is_empty(), "Object seen through wall")


func _masks() -> void:
	var instances := Evidence.new().instances
	var view := {"eye": Vector3.ZERO, "forward": Vector3.FORWARD}
	var mask := PackedByteArray()
	mask.resize(64 * 48)
	mask[24 * 64 + 32] = 1
	mask[20 * 64 + 36] = 2
	var data := {
		"lens": [40.0, 40.0, 32.0, 24.0],
		"mask": Marshalls.raw_to_base64(mask),
		"labels": {"1": {}, "2": {}}
	}
	instances.add(data, view, Vector3.RIGHT)
	instances.points = PackedVector3Array(
		[Vector3(0, 0, -20), Vector3(0, 0, -10), Vector3(1, 1, -10), Vector3(0, 0, 10)]
	)
	var visible := instances._visible(instances.cameras[0])
	_check(visible.get(1) == [1], "Occluded or rear point entered a mask")
	_check(visible.get(2) == [2], "Mask axes flipped")
	data.mask = "bad"
	instances.add(data, view, Vector3.RIGHT)
	_check(instances.cameras.size() == 1, "Accepted corrupt mask")
	var obj := {"rect": Rect2(-5, -15, 10, 10), "height": 4.0, "color": Color.WHITE, "seat": false}
	instances.points.clear()
	var hits := []
	for x in range(-3, 4):
		for z in range(-13, -6):
			hits.append(instances.points.size())
			instances.points.append(Vector3(x, 4.4, z))
			instances.colors.append(Color.BLACK)
	var one := {"eye": Vector3.ZERO, "hits": hits, "labels": {"table": 0.8}}
	instances._refine(obj, [one, one], Vector2.ZERO)
	_check(not obj.has("mask_views"), "Repeated viewpoint changed geometry")
	var two := one.duplicate()
	two.eye.x = 2
	instances._refine(obj, [one, two], Vector2.ZERO)
	_check(
		is_equal_approx(obj.height, 4.4) and obj.local_scores.has("table"), "Missing mask consensus"
	)


func _reflection(crossed: bool, symmetric: bool) -> void:
	var evidence := Evidence.new()
	var wall := {}
	var surface := {}
	for i in 4:
		var x := -4 if crossed and i == 0 else 4
		evidence.views.append({"eye": Vector3(x, 12, i)})
	for i in 14:
		wall[Vector2i(-1, i)] = 6.0
		for h in [4, 5, 6]:
			evidence.sample(Vector2i(5, i), h, 5, 1.0)
			evidence.sample(Vector2i(-6, i), h, 5 if symmetric else 4, 1.0)
		surface[Vector2i(-6, i)] = true
		surface[Vector2i(5, i)] = true
	evidence.trim_reflections(wall, [surface], 1.5)
	_check(surface.has(Vector2i(5, 1)), "Real furniture removed")
	_check(surface.has(Vector2i(-6, 1)) == (crossed or not symmetric), "Incorrect mirror cut")


func _recording(path: String) -> void:
	var survey := Survey.new()
	var error := survey.load_scan(path)
	_check(error.is_empty(), error)
	if not error.is_empty():
		return
	var parts := {}
	for o in survey.objects:
		_check(
			not survey.walls.any(func(w): return w.intersects(o.rect)), o.kind + " inside a wall"
		)
		if not parts.has(o.kind):
			parts[o.kind] = []
		parts[o.kind].append(o)
	print("Recorded map ", survey.extent, " with ", survey.context.views.size(), " views")
	_check(
		survey.walls.any(func(w): return w.encloses(Rect2(10.5, 54, 18, 1.5))),
		"Missing hallway wall"
	)
	_check(survey.context.mirrors.size() == 1 and survey.extent.x < 55, "Reflected room")
	_check(survey.details.screens.size() == 1, "Missing or duplicated TV")
	for kind in ["bed", "vanity", "counter", "coffee", "laundry"]:
		_check(parts.get(kind, []).size() == 1, "Expected one " + kind)
	if DirAccess.get_files_at(path).has("camera-000.objects.json"):
		_check(parts.get("plant", []).size() == 1, "Duplicated plant")
		for kind in ["bed", "coffee"]:
			_check(
				parts.has(kind) and parts[kind][0].get("mask_views", 0) >= 2,
				"Missing masks for " + kind
			)
		if parts.has("coffee"):
			_check(absf(parts.coffee[0].height - 4.2) < 0.2, "Coffee table surface height")
	if parts.has("bed"):
		_check(parts.bed[0].back == Vector2.RIGHT, "Headboard on wrong wall")
	if parts.has("counter"):
		_check(parts.counter[0].oven == -1, "Oven on wrong side")
	if parts.has("vanity"):
		_check(parts.vanity[0].rect.size.y < 10, "Desk extends into mirror")
	_check(parts.get("step", []).size() >= 5, "Measured stairs missing")
	var seats: Array = parts.get("sofa", [])
	if seats.size() == 2:
		_check(seats[0].back.dot(seats[1].back) == 0, "Sofa backs are parallel")
		_check(seats[0].rect.grow(0.1).intersects(seats[1].rect), "Broken sofa joint")
	else:
		_check(false, "Missing sectional sofa")
