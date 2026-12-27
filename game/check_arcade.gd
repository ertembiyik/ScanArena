extends SceneTree

const Game := preload("res://match.gd")
const DT := 1.0 / 60
var game: Game
var failures := 0


func _initialize() -> void:
	_run.call_deferred()


func _check(ok: bool, reason: String) -> void:
	if not ok:
		failures += 1
		push_error(reason)


func _touch(rect: Rect2, index := 1, down := true) -> void:
	var event := InputEventScreenTouch.new()
	event.position = rect.get_center()
	event.index = index
	event.pressed = down
	game._input(event)


func _run() -> void:
	seed(4)
	game = Game.new()
	root.add_child(game)
	game.mobile = true
	game.set_physics_process(false)
	await physics_frame
	await physics_frame
	var hud := game.hud
	var a := game.arcade
	_touch(hud.explore_rect())
	_check(game.exploring and not game.glove.visible and game.runners.size() == 1, "Explore roster")
	var player := game.runners[0]
	var start := player.position
	game.stick = Vector2.UP
	_touch(hud.grenade_rect())
	_touch(hud.fire_rect(), 2)
	for frame in 120:
		game._physics_process(DT)
	_check(
		game.remaining == game.LENGTH and game.points == [0, 0], "Explore changed score or clock"
	)
	_check(
		player.position.distance_to(start) > 3 and a.get_child_count() == 0,
		"Explore movement or effects"
	)
	_touch(hud.pause_rect())
	_touch(hud.action_rect())
	_check(game.exploring and game.phase == Game.Phase.PLAY, "Explore pause")
	_touch(hud.pause_rect())
	_touch(hud.home_rect())
	_touch(hud.action_rect())
	_check(game.runners.size() == 4 and game.glove.visible, "Roster did not return")
	var other := game.runners[2]
	other.position = Vector3(36, 0, 10)
	other.shield = 0
	_touch(hud.pause_rect())
	_touch(hud.mode_rect())
	_check(game.phase == Game.Phase.PAUSED and not a.automatic, "Pause fire mode")
	_touch(hud.action_rect())
	a.fire(game, DT)
	_check(a.locked and other.charge == 4 and not a.automatic, "Manual fired without trigger")
	_touch(hud.fire_rect())
	_touch(hud.fire_rect(), 1, false)
	a.fire(game, DT)
	_check(other.charge == 3 and a.rounds[0] == 11 and a.hit > 0, "Lost quick tap")
	_touch(hud.ammo_rect())
	_touch(hud.fire_rect())
	player.cooldown = 0
	a.fire(game, DT)
	_check(other.charge == 1 and a.rounds[1] == 4, "Comet damage")
	var drag := InputEventScreenDrag.new()
	drag.index = 1
	drag.relative = Vector2(90, 20)
	var yaw := player.rotation.y
	game._input(drag)
	_check(player.rotation.y != yaw and a.trigger == 1, "Drag while firing")
	for i in 4:
		player.cooldown = 0
		a.fire(game, DT)
	_check(a.rounds[1] == 0 and a.refill[1] > 0 and other.charge == 1, "Miss or empty clip")
	_touch(hud.grenade_rect(), 3)
	a.step(game, DT)
	_check(a.grenade != null and a.ready_in > 0, "Missing grenade")
	a.advance_effects(DT)
	var fx := a.effects()
	_check(fx.multimesh.visible_instance_count > 0, "Missing shot effects")
	_check(a.grenade.parts.position.length() > 0.1, "Grenade did not release from the side")
	var pos := a.grenade.position
	_touch(hud.pause_rect(), 4)
	game._physics_process(DT)
	_check(a.trigger == -1 and a.grenade.position == pos, "Pause leaked input or flight")
	_touch(hud.action_rect())
	_touch(hud.grenade_rect())
	a.step(game, DT)
	_check(a.ready_in < a.GRENADE_TIME, "Grenade cooldown bypass")
	for i in 75:
		a.step(game, DT)
		a.advance_effects(DT)
	_check(fx.multimesh.visible_instance_count > 0, "Missing blast plume")
	a.advance_effects(2)
	for i in 5:
		fx.explosion(Vector3.UP)
	a.advance_effects(DT)
	_check(fx.multimesh.visible_instance_count == fx.LIMIT, "Effects budget")
	a.advance_effects(2)
	_check(fx.multimesh.visible_instance_count == 0, "Effects never expired")
	_check(a.grenade == null and a.rounds[1] == 5, "Fuse or refill")
	game.start()
	_check(not is_instance_valid(fx), "Retained burst after restart")
	player.shield = 0
	other.position = Vector3(36, 0, 10)
	other.cooldown = 0
	game.runners[1].charge = 0
	var brain := other.brain
	brain._decide(other, game.runners)
	_check(brain.focus == 0 and brain.shoot(other, game.runners) == -1, "Missing reaction delay")
	var remembered := brain.last_seen
	player.position = Vector3(26, 0, 25)
	other.position = Vector3(26, 0, 13)
	brain.reaction = 0
	_check(brain.shoot(other, game.runners) == -1, "Bot hit through furniture")
	brain._decide(other, game.runners)
	_check(brain.focus == -1 and brain.destination == remembered, "Bot tracked through furniture")
	brain.memory = 0
	brain._decide(other, game.runners)
	_check(brain.state == brain.State.ROAM, "Search never ended")
	game.start()
	other.position = Vector3(36, 0, 10)
	other.shield = 0
	_touch(hud.grenade_rect())
	for i in 70:
		a.step(game, DT)
	_check(game.points == [1, 0] and player.charge == 4, "Grenade score or friendly fire")
	game.start()
	game.free()
	print("Arcade failures = ", failures)
	quit(1 if failures else 0)
