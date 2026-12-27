extends SceneTree

const Runner := preload("res://runner.gd")
const Villa := preload("res://villa.gd")
const Game := preload("res://match.gd")
var failures := 0


func _initialize() -> void:
	run.call_deferred()


func run() -> void:
	var arena = Villa.new()
	root.add_child(arena)
	await exercise(arena)
	await _test_spring(arena)
	await _test_cushion_props(arena)
	arena.free()
	var game := Game.new()
	root.add_child(game)
	var folder := "user://test-room-%s" % Time.get_ticks_usec()
	if DirAccess.make_dir_absolute(folder) != OK:
		quit(1)
		return
	var path := folder.path_join("mesh.bin")
	var bad := FileAccess.open(path, FileAccess.WRITE)
	bad.store_32(2)
	bad.store_32(3)
	bad.close()
	await load_room(game, folder)
	if game.scan_status.is_empty() or not game.arena is Villa:
		failures += 1
	_bedroom(path)
	await load_room(game, folder)
	DirAccess.remove_absolute(folder.path_join("classes.bin"))
	DirAccess.remove_absolute(path)
	DirAccess.remove_absolute(folder)
	if (
		game.arena is Game.Home
		and game.arena.extent.x < 70
		and game.arena.surfaces.size() == 3
		and game.arena.layout.objects.any(func(o): return o.table)
		and game.arena.layout.objects.any(func(o): return o.seat)
		and not game.arena.layout.gaps.is_empty()
	):
		await exercise(game.arena)
	else:
		push_error("Could not build rotated bedroom " + game.scan_status)
		failures += 1
	if OS.get_cmdline_user_args().size() > 0:
		await load_room(game, OS.get_cmdline_user_args()[0])
		if game.scan_status.is_empty() and game.arena is Game.Home:
			await exercise(game.arena)
			await play_round(game)
		else:
			push_error("Scan import failed " + game.scan_status)
			failures += 1
	var click := InputEventMouseButton.new()
	click.position = game.hud.scan_rect().get_center()
	click.pressed = true
	game._input(click)
	if not game.arena is Villa or game.phase != Game.Phase.TITLE:
		failures += 1
	game.queue_free()
	await process_frame
	print("Traversal failures = ", failures)
	quit(1 if failures else 0)


func load_room(game: Game, folder: String) -> void:
	game._dropped(PackedStringArray([folder]))
	while game.phase == Game.Phase.IMPORTING:
		OS.delay_msec(1)
		await process_frame
	print(
		"Room ", game.arena.extent, " surfaces ", game.arena.surfaces.size(), " ", game.scan_status
	)


func play_round(game: Game) -> void:
	seed(1402)
	game.start()
	await physics_frame
	await physics_frame
	var jump := InputEventKey.new()
	jump.keycode = KEY_SPACE
	jump.pressed = true
	game._input(jump)
	var peak := 0.0
	var player := game.runners[0]
	for i in 58:
		await physics_frame
		peak = maxf(peak, player.position.y)
		if i == 15:
			game._input(jump)
	if not player.is_on_floor() or peak < 1.9 or peak > 2.3:
		failures += 1
		push_error("Jump or landing failed")
	for i in 5500:
		if game.phase == Game.Phase.RESULT:
			break
		await physics_frame
	print("Imported match ", game.points, " jump peak ", peak)
	if game.phase != Game.Phase.RESULT or game.points.max() == 0:
		failures += 1
	game._primary()
	if game.phase != Game.Phase.PLAY or game.points != [0, 0] or not game.arena is Game.Home:
		failures += 1
	game._change(Game.Phase.TITLE)


func _bedroom(path: String) -> void:
	var verts := PackedVector3Array()
	var indices := PackedInt32Array()
	var yaw := Basis(Vector3.UP, 0.48)
	for face in [
		[Vector3.ZERO, Vector3.RIGHT * 6, Vector3.BACK * 3.0],
		[Vector3(0, 0, 3.0), Vector3.RIGHT * 2.7, Vector3.BACK * 1.5],
		[Vector3(4.8, 0, 3.0), Vector3.RIGHT * 1.2, Vector3.BACK * 1.5],
		[Vector3.ZERO, Vector3.RIGHT * 6, Vector3.UP * 2.7],
		[Vector3(0, 0, 4.5), Vector3.RIGHT * 6, Vector3.UP * 2.7],
		[Vector3.ZERO, Vector3.BACK * 4.5, Vector3.UP * 2.7],
		[Vector3(6, 0, 0), Vector3.BACK * 4.5, Vector3.UP * 2.7],
		[Vector3(0.3, 0.45, 2.55), Vector3.RIGHT * 2.1, Vector3.BACK * 1.8],
		[Vector3(4.2, 0.75, 0.15), Vector3.RIGHT * 1.65, Vector3.BACK * 0.75],
		[Vector3(4.95, 0.45, 3.6), Vector3.RIGHT * 0.6, Vector3.BACK * 0.6],
		[Vector3(12, 0, 0), Vector3.RIGHT * 3, Vector3.BACK * 3]
	]:
		var base := verts.size()
		for corner in [face[0], face[0] + face[1], face[0] + face[1] + face[2], face[0] + face[2]]:
			verts.append(yaw * (corner + Vector3(1.5, -1.15, -3)))
		for i in [0, 1, 2, 0, 2, 3]:
			indices.append(base + i)
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_32(verts.size())
	file.store_32(indices.size())
	file.store_buffer(verts.to_byte_array())
	file.store_buffer(indices.to_byte_array())
	file.close()
	var labels := PackedByteArray()
	for kind in [2, 2, 2, 1, 1, 1, 1, 0, 4, 5, 2]:
		labels.append(kind)
		labels.append(kind)
	var classes := FileAccess.open(path.get_base_dir().path_join("classes.bin"), FileAccess.WRITE)
	classes.store_buffer(labels)
	classes.close()


func exercise(arena) -> void:
	var actor := Runner.new()
	root.add_child(actor)
	actor.arena = arena
	actor.setup(1, Color.BLUE)
	await physics_frame
	var kinds: Dictionary = {}
	for path in arena.routes.paths:
		kinds[path.steps] = true
		for slot in [0, 1]:
			actor.slot = slot
			actor.spawn(path.start - path.dir * 1.2 if slot == 0 else arena.starts[slot])
			var highest := 0.0
			var success := false
			for tick in 1600:
				await physics_frame
				if slot == 0:
					actor.walk(path.dir if not actor.assisted else Vector3.ZERO, 1.0 / 60.0)
				else:
					actor.chase(path.end, 1.0 / 60.0)
				highest = maxf(highest, actor.position.y)
				if actor.position.distance_to(path.end) < 0.72 and actor.is_on_floor():
					success = true
					break
			print(
				"slot ",
				slot,
				" steps ",
				path.steps,
				" from ",
				path.start,
				" target ",
				path.end,
				" reached ",
				actor.position,
				" peak ",
				highest,
				" pass ",
				success
			)
			if not success:
				failures += 1
	if kinds.size() != 2:
		failures += 1
	actor.queue_free()

	await process_frame


func _test_spring(arena: Villa) -> void:
	var path := arena.routes.paths[1]
	var actor := Runner.new()
	root.add_child(actor)
	actor.arena = arena
	actor.setup(0, Color.BLUE)
	actor.spawn(path.start)
	var side: Vector3 = path.dir.cross(Vector3.UP)
	var landed := false
	var mat: ShaderMaterial = path.membrane.material_override
	var dip := 0.0
	var recoil := 0.0
	var preload_offset := 0.0
	for frame in 100:
		await physics_frame
		actor.walk(side if actor.assisted and frame < 20 else Vector3.ZERO, 1.0 / 60)
		var displacement: float = mat.get_shader_parameter("travel")
		dip = minf(dip, displacement)
		recoil = maxf(recoil, displacement)
		if actor.is_on_floor():
			preload_offset = minf(preload_offset, actor.pad_offset)
		if frame > 5 and actor.is_on_floor():
			landed = true
			break
	if dip > -0.1 or recoil < 0.04 or preload_offset > -0.1 or actor.pad_offset != 0:
		failures += 1
		push_error("Spring preload or recoil missing")
	print("Pad low ", dip, " high ", recoil, " compression ", preload_offset)
	var shift := (actor.position - Vector3(path.end)).dot(side)
	if not landed or shift < 0.4 or not arena.soft_at(actor.position):
		failures += 1
		push_error("Steered landing failed, offset %s" % shift)
	actor.jump()
	await physics_frame
	actor.walk(Vector3.ZERO, 1.0 / 60)
	if actor.velocity.y < 14.0 or actor.velocity.y > 14.9:
		failures += 1
		push_error("Soft jump did not get lift")
	print("Steered landing offset ", shift, " cushion launch speed ", actor.velocity.y)
	for frame in 100:
		await physics_frame
		actor.walk(Vector3.ZERO, 1.0 / 60.0)
	actor.jump()
	await physics_frame
	actor.walk(Vector3.ZERO, 1.0 / 60.0)
	if not is_equal_approx(actor.velocity.y, 13.7):
		failures += 1
		push_error("Cushion stored energy too long")
	actor.queue_free()


func _test_cushion_props(arena: Villa) -> void:
	var props: Array[Node3D] = []
	for bounds in arena.cushions:
		var pad := arena.cushions[bounds]
		if pad.material_override.get_shader_parameter("loaded_seat"):
			props.append(pad.get_child(0))
			arena.compress(bounds.get_center(), 1.0)
	if props.size() != 2:
		failures += 1
		push_error("Expected a laptop and a racket on the sofa")
	for frame in 26:
		await process_frame
		for prop in props:
			var pad := prop.get_parent() as MeshInstance3D
			var top := pad.to_global(Vector3.UP * pad.get_aabb().end.y)
			if (
				not is_equal_approx(prop.global_position.y, top.y)
				or not prop.global_basis.get_scale().is_equal_approx(Vector3.ONE)
			):
				failures += 1
				push_error("Prop detached or stretched during compression")
				return
