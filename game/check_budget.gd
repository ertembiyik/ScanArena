extends SceneTree

const Budget := preload("res://frame_budget.gd")
const Interior := preload("res://interior.gd")
const StaticRoom := preload("res://static_room.gd")
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	_pacing()
	_thermal()
	_geometry()
	quit(1 if failures else 0)


func _pacing() -> void:
	var budget := Budget.new()
	var size := Vector2i(2868, 1320)
	var initial := budget.scale_for(size)
	for frame in 120:
		budget.sample(1.0 / 60, 60)
	_check(budget.level == 0, "Penalized a 60 Hz display")
	for frame in 180:
		budget.sample(1.0 / 70, 120)
	_check(budget.level == 2 and budget.scale_for(size) < initial, "Missed sustained overload")
	budget.sample(1.0, 120)
	for frame in 120 * 8:
		budget.sample(1.0 / 120, 120)
	_check(budget.level == 2, "Short recovery caused a quality change")
	for frame in 120 * 5:
		budget.sample(1.0 / 120, 120)
	_check(budget.level == 1, "Quality did not recover")
	_check(budget.scale_for(Vector2i(1136, 640)) == 1.0, "Upscaled a smaller viewport")


func _thermal() -> void:
	var budget := Budget.new()
	var path := ProjectSettings.globalize_path("user://thermal-%d" % Time.get_ticks_usec())
	var marker := path.path_join("thermal")
	DirAccess.make_dir_absolute(path)
	OS.set_environment("SCANARENA_INBOX", path)
	for state in ["serious", "critical"]:
		var file := FileAccess.open(marker, FileAccess.WRITE)
		file.store_string(state)
		file.close()
		for frame in 130:
			budget.sample(1.0 / 120, 120)
		_check(budget.thermal == state, "Did not read thermal state")
		_check(budget.level == (2 if state == "serious" else 3), "Ignored thermal pressure")
	OS.unset_environment("SCANARENA_INBOX")
	DirAccess.remove_absolute(marker)
	DirAccess.remove_absolute(path)


func _geometry() -> void:
	var room := Interior.new()
	room.extent = Vector2i(12, 12)
	root.add_child(room)
	var size := Vector3(1.2, 0.6, 2.4)
	var cushion := room.rounded(Vector3.ZERO, size, room.LINEN, 0.27)
	_check(cushion.get_aabb().size.is_equal_approx(size), "Bevel shrank the cushion")
	var fixed := room.box(Vector3.ONE, size, room.SAND)
	for i in 4:
		room.box(Vector3(i, 1, 2), size, room.SAND).rotation.y = 0.4
	StaticRoom.batch(room, {fixed: true})
	var batches := room.find_children("*", "MultiMeshInstance3D", true, false)
	_check(batches.size() == 1, "Repeated geometry did not batch")
	if batches.size() == 1:
		_check(batches[0].multimesh.instance_count == 4, "Wrong instance count")
	_check(is_instance_valid(fixed), "Batched an independently animated part")
	room.free()
