extends SceneTree

const Survey := preload("res://survey.gd")
var failures := 0


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _initialize() -> void:
	for back: Vector2i in [Vector2i.RIGHT, Vector2i.LEFT, Vector2i.UP, Vector2i.DOWN]:
		_seats(back)
	print("Seat fit failures = ", failures)
	quit(1 if failures else 0)


func _seats(back: Vector2i) -> void:
	var room := Survey.new()
	room.extent = Vector2i(60, 60)
	room._origin = Vector2(-9, -12)
	var direction := Vector2(back)
	var center := Vector2(30, 30)
	var edge := center + direction * 6
	var table := {
		"kind": "table", "table": true, "open": true, "height": 7.5, "rect": Rect2(24, 24, 12, 12)
	}
	room.objects.append(table)
	var peer := {
		"kind": "chair",
		"seat": true,
		"height": 4.5,
		"color": Color.RED,
		"rect": Rect2(center - direction * 8.25 - Vector2.ONE * 2.25, Vector2.ONE * 4.5)
	}
	var tip := edge + direction * 7.5 + room._origin
	var start := Vector2i(tip / Survey.CELL) - Vector2i.ONE
	for dx in 2:
		for dy in 2:
			room._labels[start + Vector2i(dx, dy)] = {5: 1.25}
	room._fit_neighbours()
	_check(room.objects.size() == 1, "Seat inferred without a peer")
	room.objects.append(peer)
	room._fit_neighbours()
	_check(room.objects.size() == 2, "Bridged a gap without a measured edge")
	var surface := Vector2i(((edge + direction * 3.1 + room._origin) / Survey.CELL).floor())
	room._samples[surface] = {8: Vector2(1, 7.5)}
	room.walls.append(Rect2(edge + direction * 1.5 - Vector2.ONE, Vector2.ONE * 2))
	room._fit_neighbours()
	_check(room.objects.size() == 2, "Chair placed through wall")
	room.walls.clear()
	room._fit_neighbours()
	room._fit_neighbours()
	_check(room.objects.size() == 3, "Missing or duplicated chair")
	if room.objects.size() == 3:
		var seat: Dictionary = room.objects.back()
		_check(
			seat.back == direction and seat.height == peer.height, "Peer height or orientation lost"
		)
		_check(not seat.rect.intersects(table.rect), "Seat overlaps table")
		_check(table.rect.get_center() == center + direction * 1.5, "Table grew on wrong side")
