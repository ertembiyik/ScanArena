extends SceneTree

const Game := preload("res://match.gd")
const ROOM := "12345678-1234-1234-1234-123456789ABC"
var game: Game
var sandbox := OS.get_user_data_dir().path_join("check-%s" % Time.get_ticks_usec())
var failures := 0
var analyses := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(valid: bool, msg: String) -> void:
	if not valid:
		failures += 1
		push_error(msg)


func _launch() -> void:
	game = Game.new()
	game.mobile = true
	game.maps.folder = sandbox.path_join("maps")
	root.add_child(game)
	await _wait()


func _wait() -> void:
	var inbox := OS.get_environment("SCANARENA_INBOX")
	while game.phase in [Game.Phase.CAPTURING, Game.Phase.IMPORTING]:
		for name in DirAccess.get_files_at(inbox):
			if name.ends_with(".vision"):
				_analyze(inbox.path_join(name))
		OS.delay_msec(2)
		await process_frame
	await process_frame


func _analyze(marker: String) -> void:
	analyses += 1
	var room := FileAccess.get_file_as_string(marker)
	_check(room.begins_with(sandbox + "/"), "Analysis escaped test folder")
	if room.begins_with(sandbox + "/"):
		for name in DirAccess.get_files_at(room):
			if not name.ends_with(".mov"):
				continue
			var cache := name.get_basename() + ".objects.json"
			var path := room.path_join(cache)
			if FileAccess.file_exists(path):
				continue
			var source := OS.get_cmdline_user_args()[0].path_join(cache)
			if FileAccess.file_exists(source):
				DirAccess.copy_absolute(source, path)
			else:
				FileAccess.open(path, FileAccess.WRITE).store_string("[]")
	DirAccess.remove_absolute(marker)


func _tap(rect: Rect2) -> void:
	var touch := InputEventScreenTouch.new()
	touch.position = rect.get_center()
	touch.pressed = true
	game._input(touch)


func _shot(label: String) -> void:
	if DisplayServer.get_name() != "headless":
		await RenderingServer.frame_post_draw
		var path := ProjectSettings.globalize_path("res://../build/maps-" + label + ".png")
		_check(root.get_texture().get_image().save_png(path) == OK, "Screenshot failed")


func _reply(status: String, source := "") -> void:
	_tap(game.hud.new_scan_rect())
	_check(game.phase == Game.Phase.CAPTURING, "New scan failed")
	var inbox := OS.get_environment("SCANARENA_INBOX")
	var requests := DirAccess.get_directories_at(inbox)
	_check(requests.size() == 1 and requests[0].ends_with(".request"), "No scan request")
	var path := inbox.path_join(requests[0])
	var active := path.get_basename() + ".active"
	_check(DirAccess.rename_absolute(path, active) == OK, "Request failed")
	if status == ROOM:
		var room := active.path_join(ROOM)
		DirAccess.make_dir_absolute(room)
		_mock_clip(room, "000")
		if source != "":
			for name in DirAccess.get_files_at(source):
				if (
					name not in ["mesh.bin", "points3D.ply", "classes.bin", "transforms.json"]
					and not name.match("view-???.jpg")
				):
					continue
				DirAccess.copy_absolute(source.path_join(name), room.path_join(name))
			DirAccess.copy_absolute(
				source.path_join(
					(
						"cover.jpg"
						if FileAccess.file_exists(source.path_join("cover.jpg"))
						else "images/00000.jpg"
					)
				),
				room.path_join("cover.jpg")
			)
		else:
			FileAccess.open(room.path_join("mesh.bin"), FileAccess.WRITE).store_string("bad")
	var result := FileAccess.open(active.path_join("result"), FileAccess.WRITE)
	result.store_string(status)
	result.close()
	await _wait()
	if status != ROOM:
		_check(DirAccess.get_directories_at(inbox).is_empty(), "Scan left temporary files")


func _mock_clip(room: String, pass_id: String) -> void:
	for ext in [".mov", ".jsonl"]:
		var path := room.path_join("camera-" + pass_id + ext)
		FileAccess.open(path, FileAccess.WRITE).store_string(pass_id)


func _run() -> void:
	var inbox := sandbox.path_join("inbox")
	DirAccess.make_dir_recursive_absolute(inbox)
	OS.set_environment("SCANARENA_INBOX", inbox)
	await _launch()
	await _shot("title")
	_tap(game.hud.maps_rect())
	_check(game.phase == Game.Phase.MAPS and game.maps.entries.size() == 1, "Demo missing")
	await _shot("empty")
	_tap(game.hud.back_rect())
	_check(game.phase == Game.Phase.TITLE, "Back failed")
	_tap(game.hud.maps_rect())
	await _reply("cancelled")
	_check(game.phase == Game.Phase.TITLE and game.scan_status.is_empty(), "Cancel failed")
	await _reply("denied")
	_check(game.scan_status.contains("Camera"), "Missing camera guidance")
	await _reply("unsupported")
	_check(game.scan_status.contains("LiDAR"), "Missing hardware guidance")
	for i in 3:
		var entry := game.maps.folder.path_join("2026121212010%d" % i)
		DirAccess.make_dir_recursive_absolute(entry)
		FileAccess.open(entry.path_join("mesh.bin"), FileAccess.WRITE).store_string("test")
	_tap(game.hud.maps_rect())
	_tap(game.hud.page_rect(1))
	_check(game.maps.page == 1 and game.maps.covers.size() == 1, "Last page failed")
	_tap(game.hud.page_rect(-1))
	_check(game.maps.page == 0 and game.maps.covers.size() == 3, "First page failed")
	_tap(game.hud.back_rect())
	for id in DirAccess.get_directories_at(game.maps.folder):
		var entry := game.maps.folder.path_join(id)
		DirAccess.remove_absolute(entry.path_join("mesh.bin"))
		DirAccess.remove_absolute(entry)
	DirAccess.remove_absolute(game.maps.folder)
	var args := OS.get_cmdline_user_args()
	if not args.is_empty():
		await _reply(ROOM, args[0])
		_check(game.phase == Game.Phase.REVIEW and game.maps.previous() == "", "Draft saved early")
		await _shot("review")
		_check(
			not game.hud.more_rect().intersects(game.hud.explore_rect()), "Rescan overlaps Explore"
		)
		_check(
			not game.hud.explore_rect().intersects(game.hud.confirm_rect()), "Explore overlaps Play"
		)
		var active := game.maps.staging.get_base_dir()
		var point := Vector2(game.review.room.extent) * 0.45
		_tap(Rect2(game.review.marker(point), Vector2.ZERO))
		_check(game.review.target.distance_to(point) < 0.1, "Wrong target")
		var aim := game.review.aim()
		_tap(game.hud.more_rect())
		var marker := active.get_basename() + ".resume"
		_check(
			(
				DirAccess.dir_exists_absolute(marker)
				and not aim.is_empty()
				and FileAccess.get_file_as_string(active.path_join("aim")) == aim
			),
			"Resume failed"
		)
		DirAccess.remove_absolute(marker)
		DirAccess.remove_absolute(active.path_join("aim"))
		_mock_clip(active.path_join(ROOM), "001")
		FileAccess.open(active.path_join("result"), FileAccess.WRITE).store_string(ROOM)
		await _wait()
		_check(game.phase == Game.Phase.REVIEW, "Resume did not return to review")
		_check(analyses == 2, "Expected analysis on capture and rescan")
		var bounds: Vector2i = game.review.room.extent
		_tap(game.hud.confirm_rect())
		_check(game.phase == Game.Phase.ENTRY and game.arena is Game.Home, "Missing room fly-in")
		game._physics_process(1.0)
		_check(game.remaining == game.LENGTH and game.points == [0, 0], "Battle during fly-in")
		game._physics_process(1.0)
		_check(
			(
				game.phase == Game.Phase.PLAY
				and game.camera.current
				and game.arena.roof.visible
				and game.hud.visible
			),
			"Save and play failed"
		)
		await process_frame
		await _shot("play")
		_controls()
		var selected := game.maps.selected
		game.free()
		await _launch()
		_check(game.arena is Game.Home and game.maps.selected == selected, "Restore failed")
		_check(analyses == 2 and game.arena.extent == bounds, "Restore ignored cached analysis")
		for pass_id in ["000", "001"]:
			var cache: String = "camera-" + pass_id + ".objects.json"
			_check(
				FileAccess.file_exists(game.maps.folder.path_join(selected).path_join(cache)),
				"Lost analysis"
			)
			for ext in [".mov", ".jsonl"]:
				var name: String = "camera-" + pass_id + ext
				var path := game.maps.folder.path_join(selected).path_join(name)
				_check(FileAccess.get_file_as_string(path) == pass_id, "Missing " + name)
		await _reply(ROOM)
		_check(
			(
				game.maps.selected == selected
				and game.phase == Game.Phase.REVIEW
				and not game.review.problem.is_empty()
			),
			"Bad scan replaced map"
		)
		await _shot("incomplete")
		_tap(game.hud.back_rect())
		_check(game.review.confirming_discard, "Lost scan without confirmation")
		_tap(game.hud.discard_rect())
		_check(
			game.maps.previous() == selected and DirAccess.get_directories_at(inbox).is_empty(),
			"Discard changed selection"
		)
		_tap(game.hud.maps_rect())
		_check(game.maps.entries.size() == 2 and game.maps.covers[0] != null, "Missing cover")
		await _shot("library")
		_tap(game.hud.card_rect(1))
		_check(game.phase == Game.Phase.PLAY and game.arena is Game.Villa, "Demo failed")
		game._change(Game.Phase.TITLE)
		_tap(game.hud.maps_rect())
		_tap(game.hud.card_rect(0))
		await _wait()
		_check(game.phase == Game.Phase.REVIEW, "Missing map preview")
		await _shot("saved")
		_tap(game.hud.explore_rect())
		_check(
			game.phase == Game.Phase.PLAY and game.exploring and game.arena is Game.Home,
			"Explore failed"
		)
		_tap(game.hud.pause_rect())
		_tap(game.hud.home_rect())
		_tap(game.hud.maps_rect())
		_tap(game.hud.card_rect(0))
		await _wait()
		_tap(game.hud.confirm_rect())
		_check(not game.exploring and game.runners.size() == 4, "Play missing team")
		_tap(game.hud.fire_rect())
		_check(
			game.arcade.trigger == -1 and game.entry == null, "Skip fired or left overhead camera"
		)
		_check(game.phase == Game.Phase.PLAY and game.arena is Game.Home, "Map selection failed")
		game._change(Game.Phase.TITLE)
		await _reply(ROOM, args[0])
		_tap(game.hud.explore_rect())
		_check(game.phase == Game.Phase.PLAY and game.exploring, "Save and Explore failed")
		var fresh := game.maps.folder.path_join(game.maps.selected)
		_check(FileAccess.file_exists(fresh.path_join("mesh.bin")), "Explore lost scan")
		if fresh != game.maps.folder.path_join(selected):
			for file in DirAccess.get_files_at(fresh):
				DirAccess.remove_absolute(fresh.path_join(file))
			DirAccess.remove_absolute(fresh)
		var dir := game.maps.folder.path_join(selected)
		for file in DirAccess.get_files_at(dir):
			DirAccess.remove_absolute(dir.path_join(file))
		DirAccess.remove_absolute(dir)
		DirAccess.remove_absolute(game.maps.folder.path_join("selected"))
		DirAccess.remove_absolute(game.maps.folder)
	game.free()
	DirAccess.remove_absolute(inbox)
	DirAccess.remove_absolute(sandbox)
	print("Map failures = ", failures)
	quit(1 if failures else 0)


func _controls() -> void:
	var press := InputEventScreenTouch.new()
	press.pressed = true
	press.position = Vector2(120, 470)
	game._input(press)
	press.index = 1
	game._input(press)
	_check(game.look_id == -1, "Extra left touch stole aim")
	press.position = game.hud.size * Vector2(0.7, 0.5)
	game._input(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.relative = Vector2(100, 60)
	drag.position = press.position + drag.relative
	var yaw := game.runners[0].rotation.y
	game._input(drag)
	_check(game.runners[0].rotation.y != yaw and game.camera.rotation.x < 0, "Aim drag failed")
	press.index = 2
	press.position = game.hud.jump_rect().get_center()
	game._input(press)
	_check(
		game.runners[0].jump_buffer > 0 and game.stick_id == 0 and game.look_id == 1,
		"Jump stole a thumb"
	)
	press.index = 1
	press.pressed = false
	press.position = drag.position
	game._input(press)
	_check(game.camera.rotation.x < 0, "Drag ended as tap")
	press.pressed = true
	game._input(press)
	press.pressed = false
	game._input(press)
	_check(game.camera.rotation.x == 0 and game.look_id == -1, "Level view failed")
