extends "res://toys.gd"

const Mix := preload("res://mix.gd")
const Particles := preload("res://particles.gd")
const Canister := preload("res://canister.gd")
const Runner := preload("res://runner.gd")
const TYPES := ["PULSE", "COMET"]
const CAPACITY := [12, 5]
const DELAY := [0.19, 0.85]
const ACQUIRE := [0.07, 0.15]
const TINT := [Color("61fffa"), Color("ffc13e")]
const FLIGHT_TIME := 1.02
const GRENADE_TIME := 7.0
const RECHARGE := 1.15
const HEAD := 1.36
const REACH := Runner.Rival.REACH
var ammo := 0
var rounds := CAPACITY.duplicate()
var refill := [0.0, 0.0]
var automatic := true
var trigger := -1
var tap := 0.0
var lob := false
var grenade: Canister
var flight := Vector3.ZERO
var fuse := 0.0
var ready_in := 0.0
var hit := 0.0
var locked := false
var target_slot := -1
var _tracking := -1
var _dwell := 0.0
var _effects: Particles


func effects() -> Particles:
	if not is_instance_valid(_effects):
		_effects = Particles.new()
		add_child(_effects)
	return _effects


func reset_input() -> void:
	target_slot = -1
	_tracking = -1
	_dwell = 0.0
	locked = false
	trigger = -1
	tap = 0
	lob = false


func reset() -> void:
	for child in get_children():
		child.free()
	grenade = null
	refill = [0.0, 0.0]
	rounds = CAPACITY.duplicate()
	ready_in = 0
	hit = 0
	reset_input()


func advance_effects(dt: float) -> void:
	if is_instance_valid(_effects):
		_effects.step(dt)


func step(game, dt: float) -> void:
	hit = maxf(0, hit - dt)
	locked = false
	target_slot = -1
	ready_in = maxf(0, ready_in - dt)
	for i in TYPES.size():
		if refill[i] > 0:
			refill[i] = maxf(0, refill[i] - dt)
			if refill[i] == 0:
				rounds[i] = CAPACITY[i]
	var player: Runner = game.runners[0]
	if lob and not grenade and ready_in <= 0 and player.charge > 0:
		player.shield = 0
		grenade = Canister.new()
		add_child(grenade)
		grenade.position = game.camera.global_position
		flight = -game.camera.global_basis.z * 14 + Vector3.UP * 6
		ready_in = GRENADE_TIME
		fuse = FLIGHT_TIME
		Mix.local(self, Mix.THROW, -9)
	lob = false
	if grenade:
		_fly(game, dt)
	if player.charge <= 0:
		reset_input()


func _fly(game, dt: float) -> void:
	var origin := grenade.position
	flight.y -= 23 * dt
	var end := origin + flight * dt
	var ray := PhysicsRayQueryParameters3D.create(origin, end, 1)
	var wall := get_world_3d().direct_space_state.intersect_ray(ray)
	if not wall.is_empty():
		end = wall.position + wall.normal * 0.20
		if absf(flight.dot(wall.normal)) > 2.6:
			Mix.at(self, Mix.CLINK, end, -10, 1.03 + fuse * 0.14)
		flight = flight.bounce(wall.normal) * 0.47
	grenade.position = end
	var release := smoothstep(0.0, 0.23, FLIGHT_TIME - fuse)
	# Only the visible shell leaves the hand. Collision and aim share the camera ray.
	var offset: Vector3 = game.camera.global_basis * Vector3(-0.52, -0.44, -0.29) * (1.0 - release)
	grenade.parts.global_position = end + offset if wall.is_empty() else end
	grenade.parts.scale = Vector3.ONE * lerpf(0.42, 1.0, release)
	grenade.visible = grenade.parts.global_position.distance_to(game.camera.global_position) > 0.38
	grenade.parts.rotate_z(dt * 9)
	grenade.parts.rotate_x(dt * 5)
	if grenade.visible and release > 0.66:
		effects().trail(grenade.parts.global_position, flight)
	grenade.band.emission_energy_multiplier = 1.4 + 4.0 * pow(cos(fuse * 14.0), 6)
	fuse -= dt
	for other in game.runners:
		if (
			other.team != 0
			and other.charge > 0
			and end.distance_to(other.position + Vector3.UP) < 1
			and other.clear_path(end, other.position + Vector3.UP)
		):
			fuse = 0
	if fuse > 0:
		return
	grenade.free()
	grenade = null
	Mix.at(self, Mix.BLAST, end, -4, 1.0, 68)
	effects().explosion(end)
	if OS.has_feature("ios"):
		Input.vibrate_handheld(
			50, clampf(1.0 - end.distance_to(game.camera.global_position) / 25, 0.12, 0.78)
		)
	for other in game.runners:
		if other.team == 0 or other.charge == 0 or other.shield > 0:
			continue
		var target: Vector3 = other.position + Vector3.UP
		var radius := end.distance_to(target)
		if radius < 4.5 and other.clear_path(end, target):
			var damage := 4 if radius < 2.2 else 2
			game._tag(game.runners[0], other, damage, target - end)
			if game.points[0] >= game.GOAL:
				break


func _trace(players, who: Runner, origin: Vector3, end: Vector3) -> Dictionary:
	var ray := PhysicsRayQueryParameters3D.create(origin, end, 1)
	ray.hit_from_inside = true
	var contact := get_world_3d().direct_space_state.intersect_ray(ray)
	if contact.is_empty():
		contact.position = end
	# The physics broadphase can still see the previous tick's runner transforms.
	for other in players:
		if other.team == who.team or other.charge == 0:
			continue
		var tip := _capsule(origin, contact.position, other)
		if not tip.is_empty():
			contact = {"position": tip[0], "normal": tip[1], "collider": other}
	return contact


func _capsule(origin: Vector3, end: Vector3, target: Runner) -> PackedVector3Array:
	var center := target.position + Vector3.UP * Runner.HEIGHT * 0.5
	var half := Runner.HEIGHT * 0.5 - Runner.RADIUS
	var local := origin - center
	var finish := end - center
	# The engine's cylinder test is Z-aligned.
	var hit := Geometry3D.segment_intersects_cylinder(
		Vector3(local.x, local.z, local.y),
		Vector3(finish.x, finish.z, finish.y),
		2 * half,
		Runner.RADIUS
	)
	if not hit.is_empty():
		hit[0] = center + Vector3(hit[0].x, hit[0].z, hit[0].y)
		hit[1] = Vector3(hit[1].x, hit[1].z, hit[1].y)
	for side: float in [-half, half]:
		var cap := Geometry3D.segment_intersects_sphere(
			origin, end, center + Vector3.UP * side, Runner.RADIUS
		)
		if (
			not cap.is_empty()
			and (
				hit.is_empty()
				or origin.distance_squared_to(cap[0]) < origin.distance_squared_to(hit[0])
			)
		):
			hit = cap
	return hit


func _aim(players, origin: Vector3, aim: Vector3) -> Dictionary:
	var reach: float = REACH[ammo]
	var direct := _trace(players, players[0], origin, origin + aim * reach)
	if direct.get("collider") is Runner:
		return direct
	# Keep the cone short of cover so a near miss on a wall cannot bend around its edge.
	var limit := origin.distance_to(direct.position)
	var best := 0.03 if ammo == 0 else 0.014
	var result := direct
	for other in players:
		if other.team == 0 or other.charge == 0 or other.shield > 0:
			continue
		var center: Vector3 = other.position + Vector3.UP
		var forward := (center - origin).dot(aim)
		if forward <= 0 or forward > limit:
			continue
		var point := origin + aim * forward
		center.y += clampf(point.y - center.y, Runner.RADIUS - 1, Runner.HEIGHT - Runner.RADIUS - 1)
		var score := (center.distance_to(point) - Runner.RADIUS) / maxf(1, forward)
		if score >= best:
			continue
		var adjusted := _trace(
			players, players[0], origin, origin + origin.direction_to(center) * reach
		)
		if adjusted.get("collider") == other:
			best = score
			result = adjusted
	return result


func fire(game, dt: float) -> void:
	var player: Runner = game.runners[0]
	var origin: Vector3 = game.camera.global_position
	var contact := _aim(game.runners, origin, -game.camera.global_basis.z)
	var target := contact.get("collider") as Runner
	locked = target != null and target.shield <= 0
	target_slot = target.slot if target else -1
	if not locked or _tracking != target_slot:
		_dwell = 0.0
	_tracking = target_slot
	if locked:
		_dwell += dt
	var request: bool = trigger != -1 or tap > 0 or (automatic and _dwell >= ACQUIRE[ammo])
	tap = maxf(0, tap - dt)
	if not request or player.cooldown > 0 or rounds[ammo] <= 0 or player.charge <= 0:
		return
	tap = 0
	player.cooldown = DELAY[ammo]
	rounds[ammo] -= 1
	if rounds[ammo] == 0:
		refill[ammo] = RECHARGE
	game.feedback = 0.18
	_resolve(game, player, origin, game.glove.flash.global_position, contact, ammo)
	if rounds[ammo] == 0:
		Mix.local(self, Mix.RELOAD, -15, 0.86)


func bot(game, who: Runner, dt: float) -> void:
	var brain := who.brain
	brain.step(who, game.runners, dt)
	if brain.shoot(who, game.runners, dt) < 0:
		if brain.windup > 0:
			var progress := brain.windup / brain.WINDUP
			var glint := who.model.weapon.flash
			glint.visible = true
			glint.rotation.z = progress * PI
			glint.scale = Vector3.ONE * (0.07 + 0.21 * progress)
		return
	var start := who.position + Runner.EYE
	var contact := _trace(game.runners, who, start, start + brain.shot * REACH[brain.weapon])
	who.model.pulse = 0.26
	who.model.weapon.recoil(1.0)
	_resolve(game, who, start, who.model.muzzle.global_position, contact, brain.weapon)


func _resolve(
	game, who: Runner, eye: Vector3, muzzle: Vector3, contact: Dictionary, weapon: int
) -> void:
	who.shield = 0
	game._shot(who, weapon)
	var end: Vector3 = contact.position
	var target := contact.get("collider") as Runner
	var precise := false
	if target and target.shield <= 0:
		precise = who.slot == 0 and end.y - target.position.y > HEAD
		game._tag(who, target, 1 + weapon + int(precise), end - eye, precise)
	var tint: Color = TINT[weapon] if who.slot == 0 or weapon == 1 else game.COLORS[who.team]
	if not who.clear_path(eye, muzzle):
		muzzle = eye
	effects().shot(muzzle, end, tint, weapon == 1)
	if contact.has("normal") and end.distance_squared_to(game.camera.global_position) > 0.8:
		effects().impact(end, contact.normal, GOLD if precise else tint, weapon == 1 or precise)
