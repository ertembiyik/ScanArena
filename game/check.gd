extends SceneTree

const Game := preload("res://match.gd")
var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(valid: bool, message: String) -> void:
	if not valid:
		failures += 1
		push_error(message)


func _capture(label: String) -> void:
	if DisplayServer.get_name() == "headless":
		return
	await RenderingServer.frame_post_draw
	var path := ProjectSettings.globalize_path("res://../build/" + label + ".png")
	_check(root.get_texture().get_image().save_png(path) == OK, "Screenshot failed")


func _run() -> void:
	seed(1402)
	game = Game.new()
	root.add_child(game)
	await process_frame
	await _capture("title")
	await physics_frame
	var player := game.runners[0]
	var stops := [Vector3(76, 0, 20), Vector3(76, 0, 13), Vector3(116, 0, 24)]
	for p in game.arena.starts + game.arena.returns[0] + game.arena.returns[1] + stops:
		var cell := Vector2i(p.x, p.z)
		_check(
			not player.test_move(Transform3D(Basis.IDENTITY, p), Vector3.UP * 0.01),
			"Blocked route at %s" % p
		)
		_check(not game.arena.grid.is_point_solid(cell), "Start inside obstacle")
		for q in game.arena.starts:
			var route := game.arena.grid.get_id_path(cell, game.arena.cell_at(q))
			_check(not route.is_empty(), "Disconnected spawn")
	var click := InputEventMouseButton.new()
	click.position = game.hud.action_rect().get_center()
	click.pressed = true
	game._input(click)
	_check(game.phase == Game.Phase.PLAY, "Play button did not start")
	await physics_frame
	var enemy := game.runners[2]
	var start := player.position
	_check(
		player.test_move(Transform3D(Basis.IDENTITY, Vector3(4, 0, 10)), Vector3.LEFT * 6),
		"Pool boundary open"
	)
	_check(
		player.test_move(Transform3D(Basis.IDENTITY, Vector3(65, 0, 4)), Vector3.FORWARD * 6),
		"Courtyard boundary open"
	)
	_check(
		not player.test_move(Transform3D(Basis.IDENTITY, Vector3(76, 0, 9)), Vector3.BACK * 15),
		"Blocked under bench or table"
	)
	_check(player.sees(enemy), "Opening lane blocked")
	player.position = Vector3(26, 0, 25)
	enemy.position = Vector3(26, 0, 13)
	_check(not player.sees(enemy), "Tag through coffee table")
	game.start()
	enemy.position = Vector3(36, 0, 10)
	enemy.shield = 0
	for i in 65:
		player.cooldown -= 1.0 / 60.0
		game._player(player, 1.0 / 60.0)
	_check(game.points == [1, 0] and enemy.return_in > 0, "In-range tag failed")
	game.start()
	for i in 180:
		await physics_frame
	await _capture("play")
	game._change(Game.Phase.PAUSED)
	var frozen := game.remaining
	await physics_frame
	_check(game.remaining == frozen, "Pause did not freeze")
	game._primary()
	var press := InputEventScreenTouch.new()
	press.position = Vector2(100, 500)
	press.index = 1
	press.pressed = true
	game._input(press)
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.position = Vector2(100, 400)
	game._input(drag)
	for i in 55:
		await physics_frame
	press.pressed = false
	game._input(press)
	_check(
		player.position.x < start.x - 3 and game.stick.is_zero_approx(),
		"Movement or release failed"
	)
	# Follow the moving opponent through the same look input as the player.
	for i in 90:
		var aim := game.camera.to_local(enemy.position + Vector3.UP)
		game._look(Vector2(atan2(aim.x, -aim.z), -atan2(aim.y, Vector2(aim.x, aim.z).length())))
		if game.points[0] > 0:
			break
		await physics_frame
	_check(game.points[0] > 0, "No blue point after advancing")
	await _capture("run")
	if DisplayServer.get_name() == "headless":
		for i in 5500:
			if game.phase == Game.Phase.RESULT:
				break
			await physics_frame
		print("Round ", game.points, " remaining ", game.remaining)
		_check(game.phase == Game.Phase.RESULT and game.points[1] > 0, "Bot round failed")
	else:
		for i in 81:
			await physics_frame
		await _capture("arena")
		game.remaining = 0.01
		await physics_frame
		await physics_frame
		await _capture("result")
	game._primary()
	_check(game.points == [0, 0] and game.phase == Game.Phase.PLAY, "Replay did not reset")
	game._change(Game.Phase.TITLE)
	for i in 32:
		await physics_frame
	game.queue_free()
	await process_frame
	await process_frame
	print("Match checks complete, failures = ", failures)
	quit(1 if failures else 0)
