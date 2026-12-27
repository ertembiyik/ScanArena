extends SceneTree

const Game := preload("res://match.gd")
var draws := 0
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(valid: bool, message: String) -> void:
	if not valid:
		failures += 1
		push_error(message)


func _run() -> void:
	var game := Game.new()
	root.add_child(game)
	game.mobile = true
	game.hud.draw.connect(func(): draws += 1)
	_check(root.disable_3d, "Title still renders the level")
	for phase in [Game.Phase.MAPS, Game.Phase.CAPTURING, Game.Phase.IMPORTING]:
		game._change(phase)
		_check(root.disable_3d, "Hidden scene rendering in phase %d" % phase)
	game.start(true)
	_check(not root.disable_3d, "Gameplay lost its camera")
	for frame in 6:
		await process_frame
	draws = 0
	for frame in 12:
		await process_frame
	_check(draws == 0, "Idle controls redrew %d times" % draws)
	game.stick_id = 1
	game.stick = Vector2.RIGHT
	for frame in 3:
		await process_frame
	_check(draws > 0, "Joystick change did not redraw")
	game._change(Game.Phase.PAUSED)
	_check(not root.disable_3d, "Pause lost the scene")
	game.start()
	_check(game.camera.position == game.Runner.EYE, "New match inherited camera movement")
	for frame in 3:
		await process_frame
	draws = 0
	game.arcade.rounds[0] -= 1
	game.hud.refresh_play()
	await process_frame
	await process_frame
	_check(draws > 0, "Ammo change did not redraw")
	game._change(Game.Phase.TITLE)
	_check(root.disable_3d, "Menu still renders a paused match")
	game.queue_free()
	await process_frame
	_check(not root.disable_3d, "Menu left the viewport disabled")
	quit(1 if failures else 0)
