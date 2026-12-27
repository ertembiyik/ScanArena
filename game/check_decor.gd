extends SceneTree

const Decor := preload("res://scan_decor.gd")
const ORIGIN := Vector2(-18, 14)
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	_table()
	_strip()
	_bed()
	print("Decor failures = ", failures)
	quit(1 if failures else 0)


func _table() -> void:
	var decor := Decor.new()
	var objects: Array[Dictionary] = [{"kind": "table", "rect": Rect2(0, 0, 14, 10), "height": 7.5}]
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for x in range(-5, 6):
		for y in 6:
			points.append(Vector3(ORIGIN.x + 5 + x * 0.3, 8.2 + 0.26 * y, ORIGIN.y + 5 + 0.1 * y))
			colors.append(Color("223344"))
	decor.measure(objects, ORIGIN, points, colors)
	_check(
		(
			decor.items.size() == 1
			and decor.items[0].kind == "laptop"
			and is_zero_approx(decor.items[0].yaw)
		),
		"Tilted panel missing or facing wrong way"
	)
	colors.fill(Color.WHITE)
	decor.measure(objects, ORIGIN, points, colors)
	_check(decor.items.is_empty(), "Bright panel mislabeled")
	points.clear()
	colors.clear()
	for i in 16:
		points.append(
			Vector3(ORIGIN.x + 3 + 0.4 * cos(i), 8.2 + 0.07 * i, ORIGIN.y + 5 + 0.4 * sin(i))
		)
		colors.append(Color("a6593c"))
	decor.measure(objects, ORIGIN, points, colors)
	_check(decor.items.size() == 1 and decor.items[0].kind == "vessel", "Container missing")
	objects[0].merge({"kind": "counter", "oven": -1, "back": Vector2.UP}, true)
	decor.measure(objects, ORIGIN, points, colors)
	_check(decor.items.is_empty(), "Placed decor inside oven")
	decor.measure(objects, ORIGIN, PackedVector3Array(), PackedColorArray())
	_check(decor.items.is_empty(), "Retained decor on scan with no colors")


func _strip() -> void:
	var decor := Decor.new()
	var objects: Array[Dictionary] = [
		{"kind": "sofa", "height": 5, "rect": Rect2(0, 0, 8, 12), "back": Vector2.LEFT}
	]
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for i in 20:
		for j in 8:
			points.append(Vector3(ORIGIN.x + 0.6 + 0.2 * j, 8.2, ORIGIN.y + 0.6 * i + 0.22))
			colors.append(Color.BLACK if i > 8 and i < 14 else Color.WHITE)
	decor.measure(objects, ORIGIN, points, colors)
	_check(
		(
			decor.items.size() == 1
			and decor.items[0].kind == "throw"
			and decor.items[0].back == Vector3.LEFT
		),
		"Contiguous contrast missing"
	)
	colors.fill(Color.BLACK)
	decor.measure(objects, ORIGIN, points, colors)
	_check(decor.items.is_empty(), "Plain dark fabric produced a throw")
	_check(absf(objects[0].pad_height - 3.2) < 0.01, "Wrong backrest height")
	_check(objects[0].arms.is_empty(), "Invented sofa arm")
	for i in 8:
		for j in 6:
			points.append(Vector3(ORIGIN.x + 3.15 + 0.6 * i, 7.1, ORIGIN.y + 0.1 + 0.2 * j))
			colors.append(Color.WHITE)
	decor.measure(objects, ORIGIN, points, colors)
	var arms: Array = objects[0].arms
	_check(arms.size() == 1 and arms[0].side == Vector2.UP, "Wrong side for sofa arm")
	_check(arms.size() == 1 and absf(arms[0].height - 2.1) < 0.01, "Wrong arm height")


func _bed() -> void:
	var points := PackedVector3Array()
	var colors := PackedColorArray()
	for x in 20:
		for z in 16:
			points.append(Vector3(ORIGIN.x + x, 4.5, ORIGIN.y + z))
			colors.append(Color("e8dabe"))
			if x >= 14 and x < 18:
				points.append(Vector3(ORIGIN.x + x, 5.9, ORIGIN.y + z))
				colors.append(Color.WHITE)
	for i in 48:
		points.append(Vector3(ORIGIN.x + 19.7, 7.3, ORIGIN.y + 0.31 * i))
		colors.append(Color("673219"))
	for x in [1, 15]:
		for i in 5:
			points.append(Vector3(ORIGIN.x + 20.3, 11 + i * 0.1, ORIGIN.y + x))
			colors.append(Color.BLACK)
	var base := {
		"kind": "bed",
		"height": 4.5,
		"rect": Rect2(0, 0, 20, 16),
		"back": Vector2.RIGHT,
		"local_scores": {"bed": 1.2}
	}
	var bed := base.duplicate()
	Decor.new().measure([bed], ORIGIN, points, colors)
	_check(bed.has("surface") and bed.surface.has_mipmaps(), "No fabric pattern")
	_check(bed.get("trim", Color.WHITE).v < 0.6, "Headboard took the duvet colour")
	_check(absf(bed.get("pillow_rise", 0) - 1.4) < 0.01, "Pillow lost measured height")
	_check(bed.get("reading_lights", []).size() == 2, "Lost the matching pair")
	_check(bed.height == base.height and bed.rect == base.rect, "Changed the landing")
	var uncertain := base.merged({"local_scores": {}}, true)
	Decor.new().measure([uncertain], ORIGIN, points, colors)
	_check(not uncertain.has("reading_lights"), "Added fixtures without recognition")
	points.resize(points.size() - 5)
	colors.resize(colors.size() - 5)
	Decor.new().measure([base], ORIGIN, points, colors)
	_check(not base.has("reading_lights"), "Invented a second light")
