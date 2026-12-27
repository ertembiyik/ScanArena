extends RefCounted

const VILLA := preload("res://art/villa.jpg")
const MONTHS := ["JAN", "FEB", "MAR", "APR", "MAY", "JUN", "JUL", "AUG", "SEP", "OCT", "NOV", "DEC"]
const ERRORS := {
	"cancelled": "",
	"denied": "Allow Camera in Settings for ScanArena",
	"unsupported": "Scanning needs an iPhone or iPad with LiDAR",
	"unavailable": "Scanner unavailable. Try again.",
}
var folder := ProjectSettings.globalize_path("user://maps")
var selected := ""
var entries := PackedStringArray()
var covers: Array[Texture2D] = []
var page := 0
var staging := ""


func refresh() -> void:
	entries.clear()
	if DirAccess.dir_exists_absolute(folder):
		for id in DirAccess.get_directories_at(folder):
			if (
				id.is_valid_int()
				and id.length() == 14
				and FileAccess.file_exists(folder.path_join(id).path_join("mesh.bin"))
			):
				entries.append(id)
	entries.sort()
	entries.reverse()
	entries.append("")
	show_page(0)


func show_page(index: int) -> void:
	page = index
	covers.clear()
	for i in range(index * 3, mini(entries.size(), index * 3 + 3)):
		var id := entries[i]
		if id == "":
			covers.append(VILLA)
		else:
			var cover := Image.new()
			var path := folder.path_join(id).path_join("cover.jpg")
			var loaded := FileAccess.file_exists(path) and cover.load(path) == OK
			covers.append(ImageTexture.create_from_image(cover) if loaded else null)


func label(id: String) -> String:
	if id == "":
		return "VILLA RUSH"
	var month := clampi(id.substr(4, 2).to_int(), 1, 12)
	return (
		"%s %s %s   %s:%s"
		% [id.substr(6, 2), MONTHS[month - 1], id.left(4), id.substr(8, 2), id.substr(10, 2)]
	)


func previous() -> String:
	var file := FileAccess.open(folder.path_join("selected"), FileAccess.READ)
	var id := file.get_line() if file else ""
	return (
		id
		if (
			id.length() == 14
			and id.is_valid_int()
			and FileAccess.file_exists(folder.path_join(id).path_join("mesh.bin"))
		)
		else ""
	)


func choose(id: String) -> bool:
	selected = id
	if id == "" and not DirAccess.dir_exists_absolute(folder):
		return true
	var file := FileAccess.open(folder.path_join("selected"), FileAccess.WRITE)
	return file != null and file.store_string(id)


func capture(tree: SceneTree) -> String:
	var inbox := OS.get_environment("SCANARENA_INBOX")
	var prefix := inbox.path_join(str(Time.get_ticks_usec()))
	var request := prefix + ".request"
	var active := prefix + ".active"
	if inbox.is_empty() or DirAccess.make_dir_absolute(request) != OK:
		return ERRORS.unavailable
	return await _response(tree, active, request)


func resume_capture(tree: SceneTree, aim: String) -> String:
	var active := staging.get_base_dir()
	var request := active.get_basename() + ".resume"
	var file := FileAccess.open(active.path_join("aim"), FileAccess.WRITE)
	if not file or not file.store_string(aim):
		return ERRORS.unavailable
	file.close()
	if DirAccess.make_dir_absolute(request) != OK:
		return ERRORS.unavailable
	return await _response(tree, active, request)


func _response(tree: SceneTree, active: String, request: String) -> String:
	for i in 25:
		await tree.create_timer(0.2).timeout
		if not DirAccess.dir_exists_absolute(request):
			break
	if DirAccess.dir_exists_absolute(request) and DirAccess.remove_absolute(request) == OK:
		return ERRORS.unavailable
	var result := active.path_join("result")
	while DirAccess.dir_exists_absolute(active) and not FileAccess.file_exists(result):
		await tree.create_timer(0.2).timeout
	if not FileAccess.file_exists(result):
		return ERRORS.unavailable
	var reply := FileAccess.get_file_as_string(result)
	DirAccess.remove_absolute(result)
	if ERRORS.has(reply):
		discard_capture()
		DirAccess.remove_absolute(active)
		return ERRORS[reply]
	if reply.length() != 36 or not reply.replace("-", "").is_valid_hex_number():
		return ERRORS.unavailable
	staging = active.path_join(reply)
	return ""


func save_capture() -> String:
	var id := Time.get_datetime_string_from_system().replace("-", "").replace("T", "").replace(
		":", ""
	)
	if (
		DirAccess.make_dir_recursive_absolute(folder) != OK
		or DirAccess.dir_exists_absolute(folder.path_join(id))
		or DirAccess.rename_absolute(staging, folder.path_join(id)) != OK
	):
		return ""
	DirAccess.remove_absolute(staging.get_base_dir())
	staging = ""
	return id


func discard_capture() -> void:
	if staging.is_empty():
		return
	if DirAccess.dir_exists_absolute(staging):
		for file in DirAccess.get_files_at(staging):
			DirAccess.remove_absolute(staging.path_join(file))
		DirAccess.remove_absolute(staging)
	DirAccess.remove_absolute(staging.get_base_dir().path_join("aim"))
	DirAccess.remove_absolute(staging.get_base_dir())
	staging = ""


func analyze(tree: SceneTree, path: String) -> void:
	for name in DirAccess.get_files_at(path):
		if not name.begins_with("camera-") or not name.ends_with(".mov"):
			continue
		var base := path.path_join(name.get_basename())
		if (
			FileAccess.file_exists(base + ".objects.json")
			or not FileAccess.file_exists(base + ".jsonl")
		):
			continue
		# Restoring a map can race the native scanner's main-queue startup.
		var inbox := OS.get_environment("SCANARENA_INBOX")
		for frame in 30:
			if not inbox.is_empty():
				break
			await tree.process_frame
			inbox = OS.get_environment("SCANARENA_INBOX")
		if inbox.is_empty():
			return
		var job := inbox.path_join(str(Time.get_ticks_usec()))
		var file := FileAccess.open(job, FileAccess.WRITE)
		if not file:
			return
		if not file.store_string(ProjectSettings.globalize_path(path)):
			file.close()
			DirAccess.remove_absolute(job)
			return
		file.close()
		var marker := job + ".vision"
		if DirAccess.rename_absolute(job, marker) != OK:
			DirAccess.remove_absolute(job)
			return
		var deadline := Time.get_ticks_msec() + 30000
		while FileAccess.file_exists(marker):
			if Time.get_ticks_msec() >= deadline:
				DirAccess.remove_absolute(marker)
				push_warning("Video analysis timed out. Using available scan data.")
				break
			await tree.create_timer(0.1).timeout
		return
