extends SceneTree

const Game := preload("res://match.gd")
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
	var start := Vector3(45, 14, 10)
	var player := game.runners[0]
	var far := game.runners[2]
	var near := game.runners[3]
	var arcade := game.arcade
	var wall := game.arena.solid(start + Vector3.FORWARD * 6, Vector3(2, 5, 0.3))
	await physics_frame
	await physics_frame
	player.position = start
	var eye := start + Game.Runner.EYE
	game.runners[1].position = start + Vector3.LEFT * 2
	far.position = start + Vector3.LEFT * 10
	near.position = start + Vector3.LEFT * 6
	near.shield = 0
	far.shield = 0
	var contact := arcade._aim(game.runners, eye, Vector3.LEFT)
	_check(contact.get("collider") == near, "Shot skipped the nearer opponent or hit a teammate")
	near.position += Vector3.FORWARD * 2
	contact = arcade._aim(game.runners, eye, Vector3.LEFT)
	_check(contact.get("collider") == far, "Old capsule intercepted a same-tick shot")
	far.position += Vector3.BACK * 0.68
	contact = arcade._aim(game.runners, eye, Vector3.LEFT)
	_check(contact.get("collider") == far, "Aim assist missed a close edge")
	far.position = start + Vector3.FORWARD * 10
	contact = arcade._aim(game.runners, eye, Vector3.FORWARD)
	_check(contact.get("collider") == wall, "Shot crossed cover")
	var brain := far.brain
	far.position = start + Vector3.LEFT * 9
	far.rotation.y = -PI / 2
	game.runners[1].charge = 0
	player.shield = 0
	brain._decide(far, game.runners)
	brain.reaction = 0.0
	far.cooldown = 0.0
	player.position += Vector3.BACK * 3
	_check(brain.shoot(far, game.runners) == 0, "Missing shot at a recent sighting")
	var from := far.position + Game.Runner.EYE
	contact = arcade._trace(game.runners, far, from, from + brain.shot * arcade.REACH[0])
	_check(contact.get("collider") != player, "Bot snapped to an unobserved sidestep")
	_check(brain.volley <= 2, "Burst can remove a full health bar")
	_check(is_equal_approx(brain.shot.length(), 1.0), "Spread altered shot range")
	player.position = start
	brain._search(far, game.runners[3])
	_check(brain.shoot(far, game.runners) < 0, "Fired while searching")
	brain._decide(far, game.runners)
	_check(brain.reaction > 0 and brain.reaction < 0.2, "Forgot a fresh sighting")
	near.position = start + Vector3.RIGHT * 12
	far.position = start + Vector3.LEFT * 26
	contact = arcade._aim(game.runners, eye, Vector3.LEFT)
	_check(contact.get("collider") == null, "Pulse reached precision range")
	arcade.ammo = 1
	contact = arcade._aim(game.runners, eye, Vector3.LEFT)
	_check(contact.get("collider") == far, "Comet missed precision range")
	player.rotation.y = PI / 2
	for i in 5:
		arcade.fire(game, 1.0 / 60)
	_check(arcade.target_slot == far.slot and far.charge == 4, "Flick fired before settling")
	far.shield = 0.1
	arcade.fire(game, 1.0 / 60)
	far.shield = 0
	for i in 6:
		arcade.fire(game, 1.0 / 60)
	_check(far.charge == 4, "Shielded target retained aim lock")
	for i in 5:
		arcade.fire(game, 1.0 / 60)
	_check(far.charge == 2 and arcade.rounds[1] == 4, "Comet did not lock after tracking")
	_marksman(game, start)
	_reactions(game)
	_gait(game)
	game.free()
	print("Duel failures = ", failures)
	quit(1 if failures else 0)


func _marksman(game: Game, start: Vector3) -> void:
	var player := game.runners[0]
	var rival := game.runners[3]
	var brain := rival.brain
	rival.position = start + Vector3.RIGHT * 22
	rival.rotation.y = PI / 2
	rival.cooldown = 0
	brain._decide(rival, game.runners)
	var half := brain.WINDUP * 0.5
	_check(brain.shoot(rival, game.runners, half) < 0 and brain.windup > 0, "No warning")
	player.shield = 1
	_check(brain.shoot(rival, game.runners, half) < 0 and brain.windup == 0, "Kept shield lock")
	player.shield = 0
	brain.shoot(rival, game.runners, half)
	rival.position = start + Vector3.FORWARD * 10
	rival.rotation.y = PI
	_check(brain.shoot(rival, game.runners, half) < 0 and brain.windup == 0, "Kept wall lock")
	rival.position = start + Vector3.RIGHT * 22
	rival.rotation.y = PI / 2
	_check(brain.shoot(rival, game.runners, half) < 0, "Instant shot after cover")
	_check(brain.shoot(rival, game.runners, half) == 0 and brain.weapon == 1, "Missing Comet")
	_check(brain.shoot(rival, game.runners, brain.WINDUP) < 0, "Ignored cooldown")
	rival.cooldown = 0
	brain.shoot(rival, game.runners, brain.WINDUP - 0.06)
	player.position.z += 1.6
	brain._decide(rival, game.runners)
	_check(brain.shoot(rival, game.runners, 0.07) == 0, "No shot after sidestep")
	var origin := rival.position + Game.Runner.EYE
	var end: Vector3 = origin + brain.shot * game.arcade.REACH[brain.weapon]
	var contact := game.arcade._trace(game.runners, rival, origin, end)
	_check(contact.get("collider") != player, "Tracked a last moment dodge")


func _reactions(game: Game) -> void:
	game.start()
	var player := game.runners[0]
	var target := game.runners[2]
	var arcade := game.arcade
	arcade.ammo = 0
	var eye := player.position + Game.Runner.EYE
	target.position = player.position + Vector3.LEFT * 6
	target.shield = 0
	for height: float in [1.0, 1.5]:
		var before := target.charge
		var aim := eye.direction_to(target.position + Vector3.UP * height)
		var contact := arcade._trace(game.runners, player, eye, eye + aim * 12)
		_check(contact.get("collider") == target, "Reaction shot missed")
		arcade._resolve(game, player, eye, eye, contact, 0)
		_check(before - target.charge == (2 if height > 1.36 else 1), "Head hit damage")
	_check(target.model._sway_speed.length() > 1, "Hit had no stagger")
	var face := target.model._expression
	_check(face.find_blend_shape_by_name("Focus") == 0, "Missing facial pose")
	target.model.animate(0, 0, 1.0 / 60)
	_check(face.get_blend_shape_value(0) > 0, "Hit left the face at rest")
	player.charge = 2
	arcade.rounds[0] = 1
	arcade.ready_in = 5.0
	game._tag(player, target, 4, Vector3.LEFT)
	_check(arcade.ready_in == 5.0, "Regular knockout spent grenade cooldown")
	_check(player.charge == 3 and arcade.rounds[0] == 12, "Knockout did not refuel")
	_check(target.visible and target.collision_layer == 0, "Knockout skipped the fall")
	target.sink(1.0 / 60)
	_check(target.model._openness == 0 and face.get_blend_shape_value(0) == 1, "Fall kept a smile")
	for i in 79:
		target.sink(1.0 / 60)
	_check(not target.visible and target.return_in > 0, "Fallen runner stayed")
	target.spawn(game.arena.starts[2])
	_check(
		target.model._openness == 1 and face.get_blend_shape_value(0) == 0,
		"Respawn kept the facial reaction"
	)
	_check(
		target.visible and target.model.transform == Transform3D.IDENTITY, "Respawn kept fall pose"
	)
	target.shield = 0
	game._tag(player, target, 4, Vector3.LEFT)
	_check(game.chain == 2 and game.points[0] == 2, "Chain not counted")
	_check(arcade.ready_in == 3.0, "Missing chain reward")
	game.chain_left = 0
	game._reward(true)
	_check(arcade.ready_in == 1.0, "Missing headshot reward")
	game._reward(true)
	_check(arcade.ready_in == 0.0, "Negative cooldown")


func _gait(game: Game) -> void:
	var runner := game.runners[2]
	runner.spawn(game.arena.starts[2])
	var model := runner.model
	var slip := 0.0
	var ground := 0.0
	for direction: Vector3 in [Vector3.FORWARD, Vector3.RIGHT, Vector3.BACK]:
		runner.velocity = runner.basis * direction * 5.9
		var last := Vector3.ZERO
		for i in 90:
			runner.position += runner.velocity / 60
			model.animate(i / 60.0, 1.0, 1.0 / 60)
			var foot: Node3D = model.feet[0]
			if model.gait > 0.03 and model.gait < 0.2:
				if last != Vector3.ZERO:
					slip += foot.global_position.distance_to(last)
					ground += runner.velocity.length() / 60
				last = foot.global_position
			else:
				last = Vector3.ZERO
	print("Planted foot slip ", snappedf(slip / ground, 0.01))
	_check(ground > 0 and slip / ground < 0.25, "Planted feet slide")
