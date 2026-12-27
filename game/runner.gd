extends CharacterBody3D

signal bounced
signal landed(speed: float, soft: bool)
signal leapt(soft: bool)

const Athlete := preload("res://athlete.gd")
const Rival := preload("res://rival.gd")
const Interior := preload("res://interior.gd")
const Routes := preload("res://routes.gd")
const CHARGE := 4
const HEIGHT := 1.68
const RADIUS := 0.46
const HEAL_DELAY := 3.0
const HEAL_INTERVAL := 0.7
const EYE := Vector3.UP * 1.24
const SPEED := 7.8
var brain: Rival
var arena: Interior
var jump_buffer := 0.0
var pad_time := 0.0
var pad_offset: float:
	get:
		return -Routes.SAG * smoothstep(0.0, Routes.LOAD_TIME, pad_time)
var rebound := 0.0
var tuck := 0.0
var assisted := false
var grace := 0.0
var launch_dir := Vector3.ZERO
var lateral := 0.0
var goal_path := {}
var shadow: MeshInstance3D
var team: int
var slot: int
var model: Athlete
var in_view := false
var charge := CHARGE
var recovery := 0.0
var separation := Vector3.ZERO
var cooldown := 0.0
var return_in := 0.0
var shield := 0.0
var route := PackedVector2Array()
var rethink := 0.0
var stride := 0.0


func setup(index: int, color: Color) -> void:
	slot = index
	team = index / 2
	floor_snap_length = 0.4
	floor_constant_speed = true
	floor_max_angle = deg_to_rad(44)
	collision_layer = 2
	collision_mask = 1
	var shape := CapsuleShape3D.new()
	shape.radius = RADIUS
	shape.height = HEIGHT
	var body := CollisionShape3D.new()
	body.shape = shape
	body.position.y = HEIGHT * 0.5
	add_child(body)
	if slot != 0:
		model = Athlete.new()
		add_child(model)
		model.setup(color, slot)
		if OS.has_feature("mobile"):
			for part in model.find_children("*", "MeshInstance3D", true, false):
				part.layers = 2
		shadow = MeshInstance3D.new()
		var plane := PlaneMesh.new()
		plane.size = Vector2(1.5, 1.2)
		shadow.mesh = plane
		var paint := ShaderMaterial.new()
		paint.shader = preload("res://shade.gdshader")
		shadow.material_override = paint
		shadow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		shadow.position.y = 0.016
		add_child(shadow)


func spawn(pos: Vector3) -> void:
	position = pos
	charge = CHARGE
	recovery = 0.0
	separation = Vector3.ZERO
	collision_layer = 2
	if slot != 0:
		brain = Rival.new(slot)
		model.revive()
	in_view = false
	velocity = Vector3.ZERO
	rotation.y = -PI / 2 if team else PI / 2
	cooldown = 0.65
	shield = 1.1
	return_in = 0.0
	route.clear()
	jump_buffer = 0
	pad_time = 0
	rebound = 0
	tuck = 0
	grace = 0
	assisted = false
	goal_path = {}
	rethink = 0.0
	visible = true


func strike(direction: Vector3, power: float) -> void:
	if model:
		model.strike(basis.inverse() * direction, power)
		if is_on_floor() and not assisted:
			velocity += direction.slide(Vector3.UP) * 2.4 * power


func fall(direction: Vector3) -> void:
	collision_layer = 0
	velocity = direction.slide(Vector3.UP) * 2.0
	if not model:
		return
	var away := direction.slide(Vector3.UP).normalized()
	var middle := position + Vector3.UP * 0.5
	for turn: float in [0.0, PI / 2, -PI / 2, PI]:
		var side := away.rotated(Vector3.UP, turn)
		if clear_path(middle, middle + side * 2.0):
			away = side
			break
	model.knock(basis.inverse() * away)


# Keeps a beaten runner in the world long enough to see the knockout.
func sink(dt: float) -> void:
	if not model or not visible:
		return
	velocity = velocity.move_toward(Vector3(0, velocity.y, 0), 7.0 * dt)
	velocity.y -= Routes.GRAVITY * dt
	move_and_slide()
	shadow.visible = is_on_floor()
	visible = model.collapse(dt)


func recover(dt: float) -> void:
	if charge <= 0 or charge == CHARGE:
		return
	recovery = maxf(0, recovery - dt)
	if recovery == 0:
		charge += 1
		if charge < CHARGE:
			recovery = HEAL_INTERVAL


func sees(other: CharacterBody3D) -> bool:
	return clear_path(position + EYE, other.position + EYE)


func clear_path(from: Vector3, to: Vector3) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(from, to, 1)
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func jump() -> void:
	if charge > 0:
		jump_buffer = 0.14


func walk(direction: Vector3, dt: float) -> void:
	var speed := SPEED if slot == 0 else 5.9
	var grounded := is_on_floor()
	grace = 0.095 if grounded else maxf(0.0, grace - dt)
	rebound = maxf(0.0, rebound - dt)
	var pad := arena.routes.pad_at(position)
	if grounded and not pad.is_empty() and (slot == 0 or pad == goal_path):
		_on_pad(pad, dt)
	else:
		pad_time = 0
		if assisted:
			if slot == 0:
				var side := launch_dir.cross(Vector3.UP)
				var desired := direction.limit_length().dot(side) * 2.65
				var steer := move_toward(lateral, desired, 14.0 * dt)
				velocity += side * (steer - lateral)
				lateral = steer
		else:
			var flat := Vector3(velocity.x, 0, velocity.z)
			direction.y = 0
			var idle := direction.is_zero_approx()
			var acceleration := (46.0 if idle else 36.0) if grounded else (6.0 if idle else 21.0)
			if slot == 0 and grounded:
				acceleration = 88.0 if idle or flat.dot(direction) < 0 else 64.0
			var desired := direction.limit_length() * speed
			if grounded and not separation.is_zero_approx():
				desired = (desired + separation).limit_length(speed)
			flat = flat.move_toward(desired, dt * acceleration)
			velocity.x = flat.x
			velocity.z = flat.z
		velocity.y -= Routes.GRAVITY * dt
		if grace > 0 and jump_buffer > 0 and not assisted:
			var soft := arena.soft_at(position)
			velocity.y = 13.7 + 5.0 * rebound if soft else 10.9
			jump_buffer = 0
			grace = 0
			leapt.emit(soft)
	jump_buffer = maxf(0, jump_buffer - dt)
	var impact := -velocity.y
	move_and_slide()
	if not grounded and is_on_floor() and impact > 4.0:
		var soft := arena.soft_at(position)
		var weight := clampf(impact / 14.0, 0.32, 1.0)
		rebound = weight * (0.24 if soft else 0.1)
		if soft:
			arena.compress(position, weight)
		landed.emit(impact, soft)
	if is_on_floor() or is_on_ceiling() or is_on_wall():
		assisted = false
	if position.y < -3:
		spawn(arena.starts[slot])
	var travel := get_position_delta().slide(Vector3.UP).length()
	stride += 0.4 * dt + travel * 0.7 / speed
	if model:
		shadow.visible = is_on_floor()
		_pose(dt, speed)


func _on_pad(pad: Dictionary, dt: float) -> void:
	if pad_time == 0:
		arena.routes.spring(pad)
	pad_time += dt
	grace = 0
	jump_buffer = 0
	if pad_time < Routes.LOAD_TIME:
		velocity = Vector3.DOWN * Routes.GRAVITY * dt
		return
	pad_time = 0
	velocity = Routes.launch(position, pad.end)
	assisted = true
	launch_dir = pad.dir
	lateral = 0
	bounced.emit()


func _pose(dt: float, speed: float) -> void:
	var air := not is_on_floor()
	var tuck_goal := clampf(0.65 + velocity.y * 0.045, 0.0, 1.0) if air else 0.0
	tuck = move_toward(tuck, tuck_goal, 10.0 * dt)
	var run := minf(get_real_velocity().slide(Vector3.UP).length() / speed, 1.0)
	model.tuck = tuck
	model.squat = clampf(maxf(-pad_offset, rebound if not air else 0.0) * 0.8, 0.0, 0.34)
	model.animate(stride, run * (1.0 - tuck), dt)
	model.position.y = move_toward(model.position.y, 0.21 if pad_time > 0 else 0.0, 4.2 * dt)


func chase(goal: Vector3, dt: float) -> void:
	rethink -= dt
	var elevated := arena.routes.to_surface(goal)
	if goal_path != elevated:
		goal_path = elevated
		rethink = 0
	var on_route := false
	if not goal_path.is_empty() and position.y < goal_path.end.y - 0.3:
		var base: Vector3 = goal_path.start
		var along: float = (position - base).dot(goal_path.dir)
		var lateral: float = absf((position - base).dot(goal_path.dir.cross(Vector3.UP)))
		on_route = (
			goal_path.steps
			and lateral < 0.86
			and along >= -0.5
			and along < goal_path.start.distance_to(goal_path.end)
		)
		goal = goal_path.end if on_route else base
	elif position.y > 0.35:
		on_route = true
	if on_route:
		route.clear()
		rethink = 0
	var here := Vector2(position.x, position.z)
	if not on_route and rethink <= 0:
		route = arena.grid.get_point_path(arena.cell_at(position), arena.cell_at(goal))
		if route.size() > 1:
			route.remove_at(0)
		rethink = 0.24
	while not route.is_empty() and here.distance_to(route[0]) < 0.55:
		route.remove_at(0)
	var step := Vector2(goal.x, goal.z)
	if not route.is_empty():
		step = route[0]
	var dir := here.direction_to(step)
	if position.y > 0.5 and is_on_wall() and is_on_floor():
		jump()
	if dir.length_squared() > 0.01:
		rotation.y = rotate_toward(rotation.y, atan2(-dir.x, -dir.y), dt * 6.2)
	walk(Vector3(dir.x, 0, dir.y), dt)
