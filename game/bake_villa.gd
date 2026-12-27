extends SceneTree

# Manually identified planar patches in the rotated villa frame, in decimetres.
const REGIONS := {
	"ceiling": [1, Vector3(6, 27.8, 5), Vector3(38, 29.2, 29)],
	"back_wall": [2, Vector3(7, 9, 37.5), Vector3(123, 26, 38.6)],
	"tv_wall": [2, Vector3(13, 6, -0.6), Vector3(34, 25, 1.1)],
	"console_front": [2, Vector3(15, 1, 4.1), Vector3(34, 3.4, 5.6)],
	"sofa_front": [2, Vector3(10, 1, 27), Vector3(31, 3.2, 28.7)],
	"sofa_height": [1, Vector3(10, 3.5, 28.6), Vector3(32, 4.6, 32.3)],
	"chaise_front": [2, Vector3(37, 1, 17.2), Vector3(43, 3.6, 19.3)],
	"coffee_height": [1, Vector3(24, 2.5, 16), Vector3(29.5, 3.5, 22)],
	"stair_foot": [0, Vector3(45.5, 2, 24), Vector3(47.1, 12, 34)],
	"table_top": [1, Vector3(69, 6.8, 17), Vector3(84, 8.1, 23)],
	"bench_top": [1, Vector3(69, 3.9, 11.5), Vector3(84, 5.1, 14)],
	"island_front": [0, Vector3(102, 1, 19), Vector3(103.5, 9.8, 31)],
	"island_top": [1, Vector3(97, 10.3, 19), Vector3(102, 11.7, 31)],
	"counter_top": [1, Vector3(108, 7.8, 33), Vector3(128, 9.1, 36)],
	"kitchen_wall": [0, Vector3(133.7, 12, 12), Vector3(135.3, 27, 35)]
}


func _initialize() -> void:
	var path := OS.get_cmdline_user_args()
	if path.size() != 1:
		printerr("Pass the path to the villa mesh.bin after --")
		quit(1)
		return
	var data := preload("res://scan_mesh.gd").new()
	if not data.read(path[0]):
		quit(1)
		return
	var points := data.vertices
	var triangles := data.indices
	var samples := PackedVector3Array()
	for i in range(0, triangles.size(), 3):
		var center := (
			(points[triangles[i]] + points[triangles[i + 1]] + points[triangles[i + 2]]) / 3
		)
		var aligned := Vector3(
			center.x * 0.8 + center.z * 0.6, center.y, center.z * 0.8 - center.x * 0.6
		)
		samples.append((aligned + Vector3(3, 1.5, 1.6)) * 10)
	var measurements := {}
	for key in REGIONS:
		var region: Array = REGIONS[key]
		var bounds := AABB(region[1], region[2] - region[1])
		var values := PackedFloat32Array()
		for sample in samples:
			if bounds.has_point(sample):
				values.append(sample[region[0]])
		if values.size() < 30:
			printerr("Insufficient samples for ", key)
			quit(1)
			return
		values.sort()
		measurements[key] = snappedf(values[values.size() / 2], 0.1)
	print(JSON.stringify(measurements, "  "))
	quit()
