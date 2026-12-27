extends RefCounted

var vertices := PackedVector3Array()
var indices := PackedInt32Array()


func read(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if not file or file.get_length() < 8 or file.get_length() > 256 * 1024 * 1024:
		return false
	var count := file.get_32()
	var total := file.get_32()
	if total < 3 or total % 3 or file.get_length() != 8 + count * 12 + total * 4:
		return false
	var coords := file.get_buffer(count * 12).to_float32_array()
	vertices.resize(count)
	for i in count:
		var v := Vector3(coords[3 * i], coords[3 * i + 1], coords[3 * i + 2])
		if not v.is_finite() or v.length_squared() > 10000:
			return false
		vertices[i] = v
	indices = file.get_buffer(total * 4).to_int32_array()
	for index in indices:
		if index < 0 or index >= count:
			return false
	return true
