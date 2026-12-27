extends SceneTree

const Game := preload("res://match.gd")
const DT := 1.0 / 60
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)


func _run() -> void:
	var game := Game.new()
	root.add_child(game)
	game.set_physics_process(false)
	game.start()
	var player := game.runners[0]
	var attacker := game.runners[2]
	var health := player.CHARGE
	await physics_frame
	await physics_frame
	game._tag(attacker, player, 2)
	_check(player.charge == health, "Shield failed")
	player.shield = 0
	game._tag(attacker, player, 2)
	game._change(Game.Phase.PAUSED)
	game._physics_process(4)
	_check(player.recovery == player.HEAL_DELAY, "Pause advanced healing")
	game._primary()
	player.recover(player.HEAL_DELAY - 0.1)
	_check(player.charge == health - 2, "Healed too early")
	game._tag(attacker, player, 1)
	player.recover(0.2)
	_check(player.charge == 1, "Damage did not restart recovery")
	for i in 300:
		player.recover(DT)
	_check(player.charge == health and player.recovery == 0, "Did not heal to full")
	game.arcade.automatic = false
	for i in 5:
		player.shield = 0
		game.arcade.rounds[0] = 0
		game.arcade.trigger = 3
		game._tag(attacker, player, health)
		game._tag(attacker, player, health)
		player.recover(20)
		_check(player.charge == 0 and game.arcade.trigger == -1, "Knockout state lost")
		_check(game.points[1] == i + 1, "Duplicate knockout")
		player.return_in = DT
		game._physics_process(DT)
		_check(
			player.charge == health and player.shield > 0 and game.glove.visible, "Respawn failed"
		)
		_check(game.arcade.rounds == game.arcade.CAPACITY, "Empty after respawn")
		_check(not player.test_move(player.transform, Vector3.UP * 0.02), "Respawn in obstacle")
	game.runners[2].position = player.position
	game._separate_runners()
	_check(attacker.separation.dot(player.separation) < 0, "Stacked runners cannot separate")
	game.start(true)
	_check(not game.arena.pickups.visible, "Pickups in Explore")
	game.start()
	_check(game.arena.pickups.visible and game.points == [0, 0], "Replay left stale state")
	game.free()
	print("Recovery failures = ", failures)
	quit(1 if failures else 0)
