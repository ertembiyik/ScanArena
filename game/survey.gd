extends RefCounted

const MeshData = preload("res://scan_mesh.gd")
const CELL := 1.5
const NEIGHBORS := [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]
var extent := Vector2i.ZERO
var objects: Array[Dictionary] = []
var walls: Array[Rect2] = []
var gaps: Array[Rect2] = []
var details := preload("res://details.gd").new()
var context := preload("res://scan_context.gd").new()
var headers: Array[Rect2] = []
var issues: Array[Vector2] = []
var finish := preload("res://scan_finish.gd").new()
var decor := preload("res://scan_decor.gd").new()
var floor_tint := Color.WHITE
var _high := {}
var _labels := {}
var _windows := {}
var _rotation := Basis.IDENTITY
var _floor_y := 0.0
var _origin := Vector2.ZERO
var _samples := {}
var _partitions := {}
var _colors := {}
var _upper := {}
var _appliance_pixels := {}
var _floor_cells: Dictionary = {}
var _floor_color := Vector4.ZERO


func load_scan(path: String) -> String:
	var data := MeshData.new()
	if not data.read(path.path_join("mesh.bin")):
		return "Choose a scan folder with a valid mesh.bin"
	if not _align(data):
		return "Scan more of the floor and walls"
	for i in data.vertices.size():
		data.vertices[i] = _align_point(data.vertices[i])
	context.read(path, _rotation, _floor_y)
	var classes := path.path_join("classes.bin")
	var labels := (
		FileAccess.get_file_as_bytes(classes)
		if FileAccess.file_exists(classes)
		else PackedByteArray()
	)
	var classified := labels.size() * 3 == data.indices.size()
	for i in range(0, data.indices.size(), 3):
		_sample(
			data.vertices[data.indices[i]],
			data.vertices[data.indices[i + 1]],
			data.vertices[data.indices[i + 2]],
			labels[i / 3] if classified else 0
		)
	context.trim_reflections(_upper, [_samples, _partitions, _upper, _high, _labels], CELL)
	if not _bounds():
		return "No usable room found. Scan one connected floor."
	_read_colors(path.path_join("points3D.ply"))
	_extract()
	if objects.size() > 200 or walls.size() + headers.size() > 240:
		return "Scan a smaller area"
	details.mark_steps(objects)
	context.set_walls(walls, _origin)
	context.instances.resolve(objects, _origin, context)
	details.fit_screens(_origin, extent, context)
	_extend_stairs()
	_resolve()
	decor.measure(objects, _origin, finish.points, finish.colors)
	finish.measure(path, self)
	finish.points.clear()
	finish.colors.clear()
	_seal_gaps()
	_check_coverage()
	for key in _labels:
		if _labels[key].get(6, 0.0) > 2.5:
			_windows[key] = true
	_labels.clear()
	_high.clear()
	_samples.clear()
	_colors.clear()
	_appliance_pixels.clear()
	_floor_cells.clear()
	_partitions.clear()
	if walls.size() + gaps.size() > 180:
		return "Scan a smaller area"
	return ""


func _align(data: MeshData) -> bool:
	var levels := {}
	var axis := Vector2.ZERO
	for i in range(0, data.indices.size(), 3):
		var a := data.vertices[data.indices[i]]
		var b := data.vertices[data.indices[i + 1]]
		var c := data.vertices[data.indices[i + 2]]
		var normal := (b - a).cross(c - a)
		var area := normal.length() * 0.5
		if area < 0.000001:
			continue
		if absf(normal.y) > 1.88 * area:
			var key := roundi((a.y + b.y + c.y) / 3.0 * 20)
			levels[key] = levels.get(key, 0.0) + area
		elif absf(normal.y) < 0.3 * area:
			# Fourfold symmetry makes opposing and perpendicular walls vote together.
			axis += Vector2.from_angle(4.0 * atan2(normal.z, normal.x)) * area
	var best := 0.0
	for key: int in levels:
		var score: float = levels[key] + 0.7 * (levels.get(key - 1, 0.0) + levels.get(key + 1, 0.0))
		if score > best:
			best = score
			_floor_y = key / 20.0
	if best < 1.5:
		return false
	# A fully scanned ceiling can have more surface area than a cluttered floor.
	for key: int in levels:
		if _floor_y - key / 20.0 > 1.8 and levels[key] > maxf(1.2, best * 0.15):
			_floor_y = key / 20.0
	_rotation = Basis(Vector3.UP, axis.angle() / 4)
	return true


func _align_point(p: Vector3) -> Vector3:
	return (_rotation * p - Vector3.UP * _floor_y) * 10.0


func _sample(a: Vector3, b: Vector3, c: Vector3, label: int) -> void:
	var normal := (b - a).cross(c - a)
	var area := normal.length() * 0.5
	if area < 0.00001:
		return
	var flat := absf(normal.y) > 1.68 * area
	if not flat and absf(normal.y) > 0.5 * area:
		return
	var span := maxf(a.distance_to(b), maxf(a.distance_to(c), b.distance_to(c)))
	if span > 400:
		return
	if span > CELL * 1.2:
		var ab := (a + b) / 2
		var bc := (b + c) / 2
		var ca := (c + a) / 2
		_sample(a, ab, ca, label)
		_sample(ab, b, bc, label)
		_sample(ca, bc, c, label)
		_sample(ab, bc, ca, label)
		return
	var p := (a + b + c) / 3
	var cell := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
	if label in [1, 4, 5, 6, 7] and p.y < 28:
		context.sample(cell, p.y, label, area)
		var votes: Dictionary = _labels.get(cell, {})
		votes[label] = votes.get(label, 0.0) + area
		_labels[cell] = votes
	if flat and p.y >= -0.7 and p.y <= 22.0:
		var layer := 0 if p.y < 0.85 else roundi(p.y)
		if not _samples.has(cell):
			_samples[cell] = {}
		var bins: Dictionary = _samples[cell]
		var hit: Vector2 = bins.get(layer, Vector2.ZERO)
		bins[layer] = hit + Vector2(area, p.y * area)
	elif not flat and p.y >= 20 and p.y < 30:
		_high[cell] = _high.get(cell, 0.0) + area
	elif not flat and p.y > 1 and p.y < 19:
		_partitions[cell] = _partitions.get(cell, 0.0) + area
		if p.y > 12:
			_upper[cell] = _upper.get(cell, 0.0) + area


func _bounds() -> bool:
	var floor_cells: Dictionary = {}
	for cell: Vector2i in _samples:
		if _samples[cell].get(0, Vector2.ZERO).x > 0.5:
			floor_cells[cell] = 0.0
	var largest: Dictionary = {}
	for part in _components(floor_cells):
		if part.size() > largest.size():
			largest = part
	_floor_cells = largest
	if largest.size() < 80:
		return false
	var bounds := _rect(largest)
	for axis in 2:
		var counts: Dictionary = {}
		for p: Vector2i in largest:
			counts[p[axis]] = counts.get(p[axis], 0) + 1
		var lo := bounds.position[axis]
		var hi := bounds.end[axis] - 1
		var minimum := maxi(3, roundi(bounds.size[1 - axis] * 0.08))
		while lo < hi and counts.get(lo, 0) < minimum:
			lo += 1
		while hi > lo and counts.get(hi, 0) < minimum:
			hi -= 1
		# Include the strip along the room edge hidden under furniture.
		for direction in [-1, 1]:
			var edge := lo if direction < 0 else hi
			for i in 6:
				var support := 0
				for k in range(bounds.position[1 - axis], bounds.end[1 - axis]):
					var q := Vector2i.ZERO
					q[axis] = edge + direction
					q[1 - axis] = k
					if (
						_samples.has(q)
						and not largest.has(q)
						and _samples[q].keys().any(func(h): return h > 1 and h <= 12)
					):
						support += 1
				if support < maxf(4, bounds.size[1 - axis] * 0.28):
					break
				edge += direction
			if direction < 0:
				lo = edge
			else:
				hi = edge
		bounds.position[axis] = lo - 1
		bounds.size[axis] = hi - lo + 3
	var lower := bounds.position
	var upper := bounds.end
	_origin = Vector2(lower) * CELL
	extent = Vector2i((Vector2(upper - lower) * CELL).ceil())
	return mini(extent.x, extent.y) >= 14 and maxi(extent.x, extent.y) <= 400


func _seal_gaps() -> void:
	# Keep small scan holes walkable, but close unobserved wings of nonrectangular rooms.
	var block := 4
	var dims := Vector2i((Vector2(extent) / (CELL * block)).ceil())
	var origin := Vector2i(_origin / CELL)
	var covered: Dictionary = {}
	for p: Vector2i in _floor_cells:
		covered[Vector2i((Vector2(p - origin) / block).floor())] = true
	for view in context.views:
		var camera := Vector2(view.eye.x, view.eye.z) - _origin
		covered[Vector2i((camera / (CELL * block)).floor())] = true
	for z in dims.y:
		var run := Rect2()
		for x in dims.x:
			var cell := Vector2i(x, z)
			var area := _local(Rect2i(origin + cell * block, Vector2i.ONE * block))
			var supported := (
				covered.has(cell) or objects.any(func(obj): return obj.rect.intersects(area))
			)
			if not supported and x > 0 and z > 0 and x < dims.x - 1 and z < dims.y - 1:
				supported = NEIGHBORS.filter(func(d): return covered.has(cell + d)).size() >= 3
			if not supported and minf(area.size.x, area.size.y) >= CELL * 2:
				run = run.merge(area) if run.has_area() else area
			else:
				if run.has_area():
					gaps.append(run)
					run = Rect2()
		if run.has_area():
			gaps.append(run)


func open_edge(p: Vector3) -> bool:
	var q := Vector2i(((Vector2(p.x, p.z) + _origin) / CELL).floor())
	var open := context.views.is_empty()
	for x in range(q.x - 3, q.x + 4):
		for z in range(q.y - 3, q.y + 4):
			if _windows.has(Vector2i(x, z)):
				return true
			if _upper.get(Vector2i(x, z), 0.0) > 2.0:
				open = false
	return open


func _read_colors(path: String) -> void:
	if not FileAccess.file_exists(path):
		return
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() > 64000000:
		return
	var buf := file.get_buffer(file.get_length())
	var header := buf.slice(0, mini(300, buf.size())).get_string_from_ascii()
	var start := header.find("end_header\n")
	if start < 0 or not header.begins_with("ply\nformat binary_little_endian 1.0"):
		return
	var detail_stride := maxi(1, ceili(buf.size() / (15.0 * 300000)))
	var stride := maxi(1, ceili(buf.size() / (15.0 * 40000)))
	for offset in range(start + 11, buf.size() - 14, 15):
		var p := _align_point(
			Vector3(
				buf.decode_float(offset), buf.decode_float(offset + 4), buf.decode_float(offset + 8)
			)
		)
		if not p.is_finite() or p.y < -0.6 or p.y > 22.5:
			continue
		var rgba := Vector4(buf[offset + 12], buf[offset + 13], buf[offset + 14], 1)
		var index := (offset - start - 11) / 15
		if index % detail_stride == 0:
			finish.points.append(p)
			finish.colors.append(Color8(rgba.x, rgba.y, rgba.z))
		if not context.instances.cameras.is_empty() and index % stride == 0:
			context.instances.points.append(p)
			context.instances.colors.append(Color8(rgba.x, rgba.y, rgba.z))
		if p.y < 0.6:
			if _floor_cells.has(Vector2i(floori(p.x / CELL), floori(p.z / CELL))):
				_floor_color += rgba
			continue
		details.sample(p, rgba)
		if p.y >= 9 and p.y <= 15 and rgba.x + rgba.y + rgba.z < 165:
			var loc := Vector2i(((Vector2(p.x, p.z) - _origin) / CELL).floor())
			_appliance_pixels[loc] = _appliance_pixels.get(loc, 0) + 1
		if p.y >= 12.5:
			continue
		var key := Vector2i(floori(p.x / CELL), floori(p.z / CELL))
		var layer := roundi(p.y)
		if not _samples.has(key) or not _samples[key].has(layer):
			continue
		var bin := Vector3i(key.x, layer, key.y)
		_colors[bin] = _colors.get(bin, Vector4.ZERO) + rgba
	if _floor_color.w > 100:
		var rgb := _floor_color / (_floor_color.w * 255)
		floor_tint = Color(rgb.x, rgb.y, rgb.z).lightened(0.21)


func _extract() -> void:
	var cells := {}
	for key: Vector2i in _samples:
		var best := 0.25
		for h: int in _samples[key]:
			var hit: Vector2 = _samples[key][h]
			if h >= 2 and h <= 12 and hit.x > best:
				cells[key] = hit.y / hit.x
				best = hit.x
	for region in _components(cells):
		_furniture(region)
	_merge_faces()
	for region in _components(_wall_cells()):
		_walls(region, walls)
	var overhead := {}
	for key: Vector2i in _high:
		if _high[key] > 3.0:
			overhead[key] = 1.0
	for region in _components(overhead):
		_walls(region, headers)


func _wall_cells() -> Dictionary:
	var partitions := {}
	for key: Vector2i in _partitions:
		var votes: Dictionary = _labels.get(key, {})
		var wall: float = votes.get(1, 0.0) + votes.get(6, 0.0) + votes.get(7, 0.0)
		if (_partitions[key] > 8.0 and _upper.get(key, 0.0) > 2.1) or wall > 8.0:
			partitions[key] = 1.0
		elif votes.get(1, 0.0) > 3.0 and _partitions[key] > 2.5:
			partitions[key] = 0.5
	for view in context.views:
		var cell := Vector2i((Vector2(view.eye.x, view.eye.z) / CELL).floor())
		partitions.erase(cell)
	return partitions


func _merge_faces() -> void:
	var i := 0
	while i < objects.size():
		var a := objects[i]
		var joined := false
		for j in range(i + 1, objects.size()):
			var b := objects[j]
			var r: Rect2 = a.rect
			var q: Rect2 = b.rect
			if absf(a.height - b.height) > 0.54 or not r.grow(0.2).intersects(q):
				continue
			var merged := r.merge(q)
			if merged.get_area() > 1.13 * (r.get_area() + q.get_area()):
				continue
			a.rect = merged
			a.open = a.open or b.open
			a.table = a.table or b.table
			a.seat = a.seat or b.seat
			a.color = a.color.lerp(b.color, q.get_area() / merged.get_area())
			objects.remove_at(j)
			joined = true
			break
		if not joined:
			i += 1


func _components(cells: Dictionary) -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for start in cells.keys():
		if not cells.has(start):
			continue
		var queue := [start]
		var region := {}
		var height: float = cells[start]
		while not queue.is_empty():
			var cur: Vector2i = queue.pop_back()
			if not cells.has(cur) or absf(cells[cur] - height) > 0.83:
				continue
			region[cur] = cells[cur]
			cells.erase(cur)
			for d in NEIGHBORS:
				queue.append(cur + d)
		if region.size() >= 4:
			result.append(region)
	return result


func _rect(region: Dictionary) -> Rect2i:
	var r := Rect2i(region.keys()[0], Vector2i.ONE)
	for key: Vector2i in region:
		r = r.merge(Rect2i(key, Vector2i.ONE))
	return r


func _local(r: Rect2i) -> Rect2:
	var box := Rect2(Vector2(r.position) * CELL - _origin, Vector2(r.size) * CELL)
	return box.intersection(Rect2(Vector2.ZERO, extent))


func _furniture(region: Dictionary) -> void:
	var r := _rect(region)
	if r.get_area() > region.size() * 1.75 and region.size() > 12:
		# Split L-shaped surfaces at the largest change in cross-section.
		var axis := 0 if r.size.x >= r.size.y else 1
		var counts: Dictionary = {}
		for p: Vector2i in region:
			counts[p[axis]] = counts.get(p[axis], 0) + 1
		var split := r.get_center()[axis]
		var best := 0
		for i in range(r.position[axis] + 2, r.end[axis] - 1):
			var delta := absi(counts.get(i, 0) - counts.get(i - 1, 0))
			if delta > best:
				best = delta
				split = i
		var left: Dictionary = {}
		var right: Dictionary = {}
		for p: Vector2i in region:
			if p[axis] < split:
				left[p] = region[p]
			else:
				right[p] = region[p]
		if left.size() >= 4 and right.size() >= 4:
			_furniture(left)
			_furniture(right)
			return
	var rect := _local(r)
	if minf(rect.size.x, rect.size.y) < 2.5 or region.size() < 5 or rect.get_area() < 12:
		return
	var total := 0.0
	var color := Vector4.ZERO
	for key: Vector2i in region:
		total += region[key]
		var bin := Vector3i(key.x, roundi(region[key]), key.y)
		color += _colors.get(bin, Vector4.ZERO)
	var tint := Color("d6ae7d")
	if color.w > 0:
		color /= color.w * 255.0
		tint = Color(color.x, color.y, color.z)
		tint.v = clampf(tint.v * 1.25, 0.42, 0.95)
		tint.s = clampf(tint.s * 1.15, 0.12, 0.72)
	var supported := 0
	var seats := 0.0
	var tables := 0.0
	for key in region:
		var votes: Dictionary = _labels.get(key, {})
		tables += votes.get(4, 0.0)
		seats += votes.get(5, 0.0)
		if _floor_cells.has(key):
			supported += 1
	objects.append(
		{
			"rect": rect,
			"height": snappedf(total / region.size(), 0.1),
			"color": tint,
			"open": float(supported) / region.size() > 0.24,
			"table": tables > maxf(seats, region.size() * 0.35),
			"seat": seats > maxf(tables, region.size() * 0.35)
		}
	)


func _walls(region: Dictionary, output: Array[Rect2]) -> void:
	while region.size() >= 5:
		var line := Rect2i()
		for p: Vector2i in region:
			for dir in [Vector2i.RIGHT, Vector2i.DOWN]:
				if region.has(p - dir):
					continue
				var n := 0
				var strong := 0
				var solid_run := 0
				while region.has(p + dir * n):
					if region[p + dir * n] == 1.0:
						strong += 1
						solid_run += 1
					else:
						solid_run = 0
					n += 1
					if solid_run > maxi(line.size.x, line.size.y):
						line = Rect2i(
							p + dir * (n - solid_run), dir * (solid_run - 1) + Vector2i.ONE
						)
				# Sparse, classified wall fragments can extend a solid run, never start one alone.
				if strong * 3 >= n and n > maxi(line.size.x, line.size.y):
					line = Rect2i(p, dir * (n - 1) + Vector2i.ONE)
		if maxi(line.size.x, line.size.y) < 5:
			break
		var wall := _local(line)
		if wall.has_area():
			output.append(wall)
		for i in line.size.x:
			for j in line.size.y:
				region.erase(line.position + Vector2i(i, j))


func world_target(point: Vector2) -> Vector2:
	var aligned := (point + _origin) / 10.0
	var world := _rotation.inverse() * Vector3(aligned.x, 0, aligned.y)
	return Vector2(world.x, world.z)


func _check_coverage() -> void:
	# Suggest only holes surrounded by observed floor, never the unknown space outside a room.
	var holes := {}
	var lower := Vector2i(_origin / CELL)
	for x in range(1, int(extent.x / CELL) - 1):
		for z in range(1, int(extent.y / CELL) - 1):
			var cell := lower + Vector2i(x, z)
			if _floor_cells.has(cell) or _samples.has(cell) or _partitions.has(cell):
				continue
			var sides := 0
			for d in NEIGHBORS:
				for i in range(1, 6):
					if _partitions.get(cell + d * i, 0) > 5.0:
						break
					if _floor_cells.has(cell + d * i):
						sides += 1
						break
			if sides >= 3:
				holes[cell] = 0.0
	var regions := _components(holes)
	regions.sort_custom(func(a, b): return a.size() > b.size())
	for part in regions:
		if part.size() < 6 or issues.size() == 3:
			break
		var point := _local(_rect(part)).get_center()
		if not objects.any(func(o): return o.rect.has_point(point)):
			issues.append(point)


func _resolve() -> void:
	objects.sort_custom(
		func(a, b):
			if a.get("step", false) != b.get("step", false):
				return a.get("step", false)
			return a.rect.get_area() > b.rect.get_area()
	)
	var kept: Array[Dictionary] = []
	for obj in objects:
		var r: Rect2 = obj.rect
		var h: float = obj.height
		var mid := r.get_center() + _origin
		var votes := context.votes(Vector3(mid.x, h, mid.y))
		for label in obj.get("local_scores", {}):
			votes[label] = maxf(votes.get(label, 0.0), obj.local_scores[label])
		var length := maxf(r.size.x, r.size.y)
		var depth := minf(r.size.x, r.size.y)
		var back := _back_edge(obj)
		var kind := "block"
		if obj.get("step", false):
			kind = "step"
		elif (
			length >= 8
			and depth >= 5
			and votes.get("laundry", 0.0) > 1.1
			and not obj.seat
			and not kept.any(func(o): return o.kind == "laundry" and o.rect.grow(10).intersects(r))
		):
			kind = "laundry"
		elif (
			length >= 10
			and h >= 7.5
			and h <= 11
			and votes.get("kitchen", 0.0) > 0.85
			and not obj.open
		):
			kind = "counter"
		elif h >= 3.0 and h <= 6.2 and length >= 8 and depth >= 5.5 and not obj.table:
			if depth >= 12 and not obj.seat and (votes.get("bed", 0.0) > 0.8 or not obj.open):
				kind = "bed"
			elif (
				obj.seat
				or votes.get("sofa", 0.0) > 0.45
				or (not obj.open and depth >= 7 and context.views.is_empty())
			):
				kind = "sofa"
		elif obj.table and h < 5.6 and obj.open and depth >= 5 and length <= depth * 1.35:
			kind = "coffee"
		elif (
			(obj.seat or (obj.open and length < 7 and h <= 7 and votes.get("chair", 0.0) > 0.6))
			and not obj.table
		):
			kind = "chair"
		elif (
			obj.table
			and not obj.open
			and h >= 8.3
			and length >= 10
			and votes.get("table", 0.0) < 0.8
		):
			kind = "counter"
		elif (
			obj.table
			or (obj.open and h <= 10.2)
			or (h >= 6.4 and h <= 8.3 and length >= 12 and depth >= 6)
		):
			kind = "table" if obj.table or length >= 6.2 or h >= 5.6 else "chair"
		elif h > 3.6 and length >= 6.2:
			kind = "cabinet"
		if (
			kind == "block"
			and depth <= CELL * 2
			and walls.any(func(w): return w.grow(CELL).encloses(r))
		):
			continue
		if (
			kind in ["table", "block"]
			and length < 7
			and h < 8
			and votes.get("plant", 0.0) > 1.35
			and context.instances.supports("plant", Vector3(mid.x, h, mid.y))
			and not obj.table
		):
			kind = "plant"
		obj.kind = kind
		obj.back = back
		if kind == "table" and not obj.open and depth >= 10 and votes.get("cabinet", 0.0) > 0.45:
			# A reflective backsplash can duplicate the far half of a desk.
			var axis := 0 if r.size.x < r.size.y else 1
			var dir := _view_side(r, axis)
			var edge := _rear_plane(r, axis, dir)
			if edge > 4.5 and edge < depth * 0.8:
				obj.kind = "vanity"
				obj.back = Vector2.RIGHT * dir if axis == 0 else Vector2.DOWN * dir
				if dir < 0:
					r.position[axis] += depth - edge
				r.size[axis] = edge
		if kind == "laundry":
			var axis := 0 if r.size.x > r.size.y else 1
			var dir := _view_side(r, axis)
			obj.back = Vector2.RIGHT * dir if axis == 0 else Vector2.DOWN * dir
			var size := r.size.min(Vector2(6.5, 6.5))
			r.position += (r.size - size) * (Vector2.ONE + obj.back) * 0.5
			r.size = size
			obj.height = 8.5
		if kind != "step":
			for other in kept:
				r = _separate(r, other.rect)
				if not r.has_area():
					break
		if not r.has_area():
			continue
		obj.rect = r
		kept.append(obj)
	objects = kept
	_fit_neighbours()
	for obj in objects:
		for wall in walls:
			if obj.rect.intersects(wall):
				var fitted := _separate(obj.rect, wall, CELL)
				if fitted.has_area():
					obj.rect = fitted


static func _separate(r: Rect2, other: Rect2, edge_slack := 0.0) -> Rect2:
	var overlap := r.intersection(other)
	if not overlap.has_area():
		return r
	var cut := r
	for axis in 2:
		var depth := overlap.size[axis]
		if depth > maxf(edge_slack, r.size[axis] * 0.32) or r.size[axis] - depth < 2.5:
			continue
		if is_equal_approx(overlap.position[axis], r.position[axis]):
			cut.position[axis] += depth
		elif not is_equal_approx(overlap.end[axis], r.end[axis]):
			continue
		cut.size[axis] -= depth
		return cut
	return Rect2()


func _back_edge(obj: Dictionary) -> Vector2:
	var r: Rect2 = obj.rect
	var axis := 0 if r.size.x < r.size.y else 1
	var side := _view_side(r, axis)
	var best := 0.0
	var result := Vector2.RIGHT * side if axis == 0 else Vector2.DOWN * side
	for dir: Vector2 in [Vector2.LEFT, Vector2.RIGHT, Vector2.UP, Vector2.DOWN]:
		var along := dir.orthogonal()
		var span := absf(along.dot(r.size))
		if span < absf(dir.dot(r.size)) * 0.76:
			continue
		var edge := r.get_center() + _origin + dir * r.size / 2
		var score := 0.0
		var count := maxi(1, roundi(span / CELL))
		for i in count:
			var p := edge + along * ((i + 0.5) * CELL - span / 2)
			var weight := 0.0
			for distance in [-0.5, 0.5, 1.5]:
				var cell := Vector2i((p / CELL + dir * distance).floor())
				if _upper.get(cell, 0.0) > 2:
					weight = maxf(weight, 0.6)
				var levels: Dictionary = _samples.get(cell, {})
				for level in levels:
					if (
						level - obj.height > 1.3
						and level - obj.height < 5.5
						and levels[level].x > 0.25
					):
						weight = 1.0
			score += weight
		if score / count > best:
			best = score / count
			result = dir
	return result


func _view_side(r: Rect2, axis: int) -> int:
	var mid := r.get_center() + _origin
	var balance := 0
	for view in context.views:
		var delta := mid - Vector2(view.eye.x, view.eye.z)
		if (
			delta.length() < 32
			and delta.dot(Vector2(view.forward.x, view.forward.z)) > delta.length() * 0.72
		):
			balance += signi(roundi(delta[axis]))
	if balance != 0:
		return signi(balance)
	return 1 if r.get_center()[axis] > extent[axis] / 2.0 else -1


func _rear_plane(r: Rect2, axis: int, dir: int) -> float:
	var best := 0
	var distance := 0.0
	var start := Vector2i(((r.position + _origin) / CELL).round())
	var size := Vector2i((r.size / CELL).round())
	for i in range(3, size[axis] - 1):
		var hits := 0
		for j in size[1 - axis]:
			var key := start
			key[axis] += i if dir > 0 else size[axis] - 1 - i
			key[1 - axis] += j
			if _partitions.get(key, 0.0) > 2:
				hits += 1
		if hits > best and hits >= size[1 - axis] * 0.35:
			best = hits
			distance = (i + 0.5) * CELL
	return distance


func _seat_fragments(table: Dictionary) -> void:
	var r: Rect2 = table.rect
	var peer := {}
	for obj in objects:
		if (
			obj.kind != "chair"
			or not obj.seat
			or obj.get("partial", false)
			or not r.grow(2 * CELL).intersects(obj.rect)
		):
			continue
		var rise: float = table.height - obj.height
		if rise > 1.5 and rise < 4:
			peer = obj
			break
	if peer.is_empty():
		return
	var side := clampf(minf(peer.rect.size.x, peer.rect.size.y), 3.5, 5.0)
	var cells := {}
	var start := Vector2i(((r.position + _origin) / CELL).floor())
	var end := Vector2i(((r.end + _origin) / CELL).ceil())
	for x in range(start.x - 6, end.x + 6):
		for y in range(start.y - 6, end.y + 6):
			var key := Vector2i(x, y)
			if _labels.get(key, {}).get(5, 0.0) < 0.15:
				continue
			var p := (Vector2(key) + Vector2.ONE * 0.5) * CELL - _origin
			if objects.any(func(o): return o.rect.has_point(p)):
				continue
			cells[key] = 1.0
	for fragment in _components(cells):
		var box := _local(_rect(fragment))
		if maxf(box.size.x, box.size.y) > side + CELL:
			continue
		var area := 0.0
		var center := Vector2.ZERO
		for key in fragment:
			var hit: float = _labels[key][5]
			area += hit
			center += ((Vector2(key) + Vector2.ONE * 0.5) * CELL - _origin) * hit
		if area < side * side * 0.2:
			continue
		center /= area
		var distance := center - center.clamp(r.position, r.end)
		var axis := distance.abs().max_axis_index()
		if absf(distance[1 - axis]) > 0 or absf(distance[axis]) < CELL:
			continue
		var back := distance.normalized()
		var edge := center - distance
		var seat_distance := maxf(side * 0.5, distance.length() - side * 0.35)
		var seat := Rect2(
			edge + back * seat_distance - Vector2.ONE * side * 0.5, Vector2.ONE * side
		)
		var corridor := seat.expand(edge).expand(center)
		if not Rect2(Vector2.ZERO, extent).encloses(corridor) or objects.size() >= 200:
			continue
		if (
			walls.any(func(w): return corridor.intersects(w))
			or objects.any(func(o): return o != table and corridor.intersects(o.rect))
		):
			continue
		# A fragmented table edge needs a measured top between it and the seat.
		if seat_distance > side:
			var grow := minf(2 * CELL, seat_distance - side * 0.5)
			var point := edge + back * (grow + 0.1) + _origin
			var cell := Vector2i((point / CELL).floor())
			var support := false
			for delta: int in [-1, 0, 1]:
				var key := cell + Vector2i(back.orthogonal()) * delta
				var hit: Vector2 = _samples.get(key, {}).get(roundi(table.height), Vector2.ZERO)
				if hit.x > 0.05 and absf(hit.y / hit.x - table.height) < 0.4:
					support = true
			var wider := r.expand(edge + back * grow)
			if (
				not support
				or walls.any(func(w): return w.intersects(wider))
				or objects.any(func(o): return o != table and o.rect.intersects(wider))
			):
				continue
			table.rect = wider
			r = wider
		objects.append(
			{
				"kind": "chair",
				"seat": true,
				"table": false,
				"open": true,
				"height": peer.height,
				"color": peer.color,
				"rect": seat,
				"back": back,
				"partial": true
			}
		)


func _fit_neighbours() -> void:
	for table in objects.filter(func(o): return o.kind == "table" and o.table and o.open):
		_seat_fragments(table)
	for obj in objects:
		var r: Rect2 = obj.rect
		if obj.kind in ["counter", "vanity"]:
			var axis := 0 if r.size.x < r.size.y else 1
			var dir := _view_side(r, axis)
			obj.back = Vector2.RIGHT * dir if axis == 0 else Vector2.DOWN * dir
			walls = walls.filter(func(w): return not r.encloses(w))
			if obj.kind == "counter":
				obj.oven = _appliance_side(r, axis, dir)
		if obj.kind == "chair":
			for other in objects:
				if other.kind == "table" and other.rect.grow(4).intersects(r):
					var center := r.get_center()
					var offset := center - center.clamp(other.rect.position, other.rect.end)
					if offset == Vector2.ZERO:
						continue
					obj.back = (
						Vector2.RIGHT * signf(offset.x)
						if absf(offset.x) > absf(offset.y)
						else Vector2.DOWN * signf(offset.y)
					)
					break
		if obj.kind != "sofa":
			continue
		for other in objects:
			if other.kind != "sofa" or obj == other or absf(obj.height - other.height) > 1.0:
				continue
			var q: Rect2 = other.rect
			if not r.grow(0.1).intersects(q) or (r.size.x > r.size.y) == (q.size.x > q.size.y):
				continue
			var axis := 0 if r.size.x < r.size.y else 1
			var delta := r.get_center() - q.get_center()
			obj.back = (
				Vector2.RIGHT * signf(delta.x) if axis == 0 else Vector2.DOWN * signf(delta.y)
			)
			var joint := r.merge(q)
			var along := 1 - axis
			var gap := joint.size[along] - r.size[along]
			if gap > 0 and gap <= CELL * 2:
				var widened := r
				widened.position[along] = joint.position[along]
				widened.size[along] = joint.size[along]
				if not objects.any(func(o): return o != obj and o.rect.intersects(widened)):
					obj.rect = widened
			obj.color = obj.color.lerp(other.color, 0.5)
			other.color = obj.color
			obj.height = maxf(obj.height, other.height)
			other.height = obj.height


func _appliance_side(r: Rect2, axis: int, dir: int) -> int:
	var best := 30
	var side := 0
	for end in [-1, 1]:
		var point := r.get_center()
		point[axis] -= dir * (r.size[axis] * 0.5 - 1)
		point[1 - axis] += end * r.size[1 - axis] * 0.5
		var p := point + _origin
		if context.votes(Vector3(p.x, 12, p.y)).get("oven", 0.0) < 0.5:
			continue
		var center := Vector2i((point / CELL).floor())
		var darkness := 0
		for x in range(-2, 3):
			for z in range(-2, 3):
				darkness += _appliance_pixels.get(center + Vector2i(x, z), 0)
		if darkness > best:
			side = end
			best = darkness
	return side


func has_curtains(wall: Rect2) -> bool:
	var along := Vector2.RIGHT if wall.size.x > wall.size.y else Vector2.DOWN
	var length := wall.size.dot(along)
	if length < 9:
		return false
	var center := wall.get_center()
	var normal := along.orthogonal()
	for screen in details.screens:
		var offset := Vector2(screen.center.x, screen.center.z) - center
		if absf(offset.dot(normal)) < 6 and absf(offset.dot(along)) < length / 2 + 3:
			return false
	var distance := absf(normal.dot(center - Vector2(extent) / 2))
	if distance < absf(normal.dot(Vector2(extent))) * 0.5 - 6:
		return false
	for i in range(0, roundi(length), 4):
		var point := _origin + center + along * (i - length * 0.5)
		var cell := Vector2i((point / CELL).floor())
		if (
			not _windows.has(cell)
			and not _windows.has(cell + Vector2i(normal))
			and not _windows.has(cell - Vector2i(normal))
		):
			continue
		if context.votes(Vector3(point.x, 10, point.y)).get("curtain", 0.0) > 0.42:
			return true
	return false


func _extend_stairs() -> void:
	var steps := objects.filter(func(o): return o.get("step", false))
	for step in steps:
		var r: Rect2 = step.rect
		var p := r.get_center() + _origin
		if context.votes(Vector3(p.x, step.height, p.y)).get("stairs", 0.0) < 0.45:
			continue
		for lower in steps:
			var delta: Vector2 = r.get_center() - lower.rect.get_center()
			var rise: float = step.height - lower.height
			if rise < 1.1 or rise > 2.6 or delta.length() > 4.7:
				continue
			var next := Rect2(r.position + delta, r.size)
			for i in range(1, 5):
				if (
					not Rect2(Vector2.ZERO, extent).encloses(next)
					or objects.any(func(o): return o.get("step", false) and o.rect.intersects(next))
				):
					break
				var height: float = step.height + i * rise
				var area := 0.0
				var measured := 0.0
				var start := Vector2i(((next.position + _origin) / CELL).round())
				for x in roundi(next.size.x / CELL):
					for z in roundi(next.size.y / CELL):
						var levels: Dictionary = _samples.get(start + Vector2i(x, z), {})
						for level in levels:
							var hit: Vector2 = levels[level]
							if absf(hit.y / hit.x - height) < 0.85:
								area += hit.x
								measured += hit.y
				if area < next.get_area() * 0.1:
					break
				var tread: Dictionary = step.duplicate()
				tread.rect = next
				tread.height = measured / area
				objects.append(tread)
				next.position += delta
