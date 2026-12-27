extends RefCounted

var lights: Array[OmniLight3D] = []
var span: Vector3
var _grid: Vector3i
var _cell: float
var _solid := PackedByteArray()


func _init(extent: Vector2i) -> void:
	_cell = maxf(2.0, sqrt(extent.x * extent.y / 3200.0))
	_grid = Vector3i(ceili(extent.x / _cell), ceili(30.0 / _cell), ceili(extent.y / _cell))
	span = Vector3(_grid) * _cell
	_solid.resize(_grid.x * _grid.y * _grid.z)


func _index(p: Vector3i) -> int:
	return p.x + _grid.x * (p.y + p.z * _grid.y)


func block(bounds: AABB, wood: bool) -> void:
	var low := Vector3i((bounds.position / _cell).round()).max(Vector3i.ZERO)
	var stop := Vector3i((bounds.end / _cell).round()).max(low + Vector3i.ONE).min(_grid)
	if bounds.end.y <= 0 or bounds.end.x <= 0 or bounds.end.z <= 0:
		return
	for z in range(low.z, stop.z):
		for y in range(low.y, stop.y):
			for x in range(low.x, stop.x):
				_solid[_index(Vector3i(x, y, z))] = 2 if wood else 1


func bake(sun: Vector3) -> ImageTexture3D:
	var count := _solid.size()
	var energy := PackedVector3Array()
	energy.resize(count)
	var open := PackedInt32Array()
	var ray := sun / sun.abs()[sun.abs().max_axis_index()]
	var offsets: Array[Vector3i] = []
	for i in range(1, ceili(_grid.y / ray.y) + 1):
		offsets.append(Vector3i((ray * i).round()))
	var limits := _grid - Vector3i.ONE
	# Seed upward-facing surfaces in sunlight and cells near visible lights.
	for z in _grid.z:
		for y in _grid.y:
			for x in _grid.x:
				var p := Vector3i(x, y, z)
				var index := _index(p)
				if _solid[index]:
					continue
				if x > 0 and y > 0 and z > 0 and x < limits.x and y < limits.y and z < limits.z:
					open.append(index)
				var at := (Vector3(p) + Vector3.ONE * 0.5) * _cell
				var light := Vector3.ZERO
				for source in lights:
					var distance := at.distance_squared_to(source.position)
					var radius := minf(source.omni_range * 0.46, 15.0)
					if distance < radius * radius:
						var line := (source.position - at) / _cell
						var steps := ceili(line.length())
						var visible := true
						for n in range(1, steps):
							var q := p + Vector3i((line * (float(n) / steps)).round())
							if _solid[_index(q.clamp(Vector3i.ZERO, limits))]:
								visible = false
								break
						if visible:
							var c := source.light_color.srgb_to_linear()
							light += (
								Vector3(c.r, c.g, c.b)
								* source.light_energy
								* 0.28
								* pow(1.0 - distance / (radius * radius), 2.0)
							)
				if y == 0 or _solid[index - _grid.x]:
					for offset in offsets:
						var hit := p + offset
						if hit.clamp(Vector3i.ZERO, limits) != hit:
							light += Vector3(1.2, 0.76, 0.38)
							break
						if _solid[_index(hit)]:
							break
					if y > 0 and _solid[index - _grid.x] == 2:
						light *= Vector3(0.82, 0.45, 0.22)
				energy[index] = light
	# Diffuse incident flux through empty cells. Solid partitions stop propagation.
	var stride := _grid.x * _grid.y
	var seed := energy.duplicate()
	var out := energy.duplicate()
	for step in 9:
		for i in open:
			var near := (
				energy[i - 1]
				+ energy[i + 1]
				+ energy[i - _grid.x]
				+ energy[i + _grid.x]
				+ energy[i - stride]
				+ energy[i + stride]
			)
			out[i] = seed[i] + near * 0.147
		var swap := energy
		energy = out
		out = swap
	var slices: Array[Image] = []
	for z in _grid.z:
		var image := Image.create_empty(_grid.x, _grid.y, false, Image.FORMAT_RGBA8)
		for y in _grid.y:
			for x in _grid.x:
				var v := energy[_index(Vector3i(x, y, z))]
				image.set_pixel(x, y, Color(v.x, v.y, v.z) * 0.5)
		slices.append(image)
	var volume := ImageTexture3D.new()
	var result := volume.create(Image.FORMAT_RGBA8, _grid.x, _grid.y, _grid.z, false, slices)
	if result != OK:
		push_error(error_string(result))
	return volume
