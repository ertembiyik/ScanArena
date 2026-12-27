extends Node3D

const Blaster := preload("res://blaster.gd")
const Rival := preload("res://rival.gd")
const HEROES := preload("res://art/heroes.glb")
const SOLE := 0.075
const THIGH := 0.41
const SHIN := 0.4
const UPPER := 0.285
const FOREARM := 0.285
# Ground covered by one left-right cycle. Stance travel matches it so planted feet do not slide.
const CYCLE := 2.32
const STANCE := 0.38
const HOLD_SCALE := 0.94
const FALL_TIME := 1.15
static var _baked := {}
static var _paint: ShaderMaterial
var weapon: Blaster
var muzzle: Node3D
var hips: Node3D
var chest: Node3D
var head: Node3D
var legs: Array[Node3D] = []
var knees: Array[Node3D] = []
var feet: Array[Node3D] = []
var arms: Array[Node3D] = []
var elbows: Array[Node3D] = []
var pulse := 0.0
var flinch := 0.0
var aim_pitch := 0.0
var gait := 0.0
var tuck := 0.0
var squat := 0.0
var _eyes: Array[ShaderMaterial] = []
var _pitch := 0.0
var _hips_yaw := 0.0
var _lean := Vector3.ZERO
var _drift := Vector3.ZERO
var _sway := Vector3.ZERO
var _sway_speed := Vector3.ZERO
var _grips: Array[Vector3] = [Vector3(-0.03, -0.095, -0.15), Vector3(0.0, -0.13, 0.04)]
var _fall_axis := Vector3.RIGHT
var _fall_dir := Vector3.ZERO
var _fall := 0.0
var _fall_angle := 0.0
var _fall_speed := 0.0
var _blink_time := 0.0
var _openness := 1.0
var _expression: MeshInstance3D
var _focus := 0.0
var _tail: MeshInstance3D
var _tail_velocity := Vector3.ZERO


func _joint(parent: Node3D, pos: Vector3) -> Node3D:
	var joint := Node3D.new()
	parent.add_child(joint)
	joint.position = pos
	return joint


# Repaints the team-tinted vertices once per hero and team; every later runner shares the meshes.
func _dress(team: Color, slot: int) -> Dictionary:
	var key := "%s/%d" % [team.to_html(), slot]
	if _baked.has(key):
		return _baked[key]
	if not _paint:
		_paint = ShaderMaterial.new()
		_paint.shader = preload("res://art/hero.gdshader")
		_paint.set_shader_parameter("weave", preload("res://art/surfaces/cloth_relief.jpg"))
	var parts := {}
	var cast := HEROES.instantiate()
	for node: MeshInstance3D in cast.find_children("s%d_*" % slot, "MeshInstance3D", true, false):
		if node.name.ends_with("_expression"):
			# Preserve the imported shape key on this untinted mesh.
			parts.expression = {"mesh": node.mesh}
			continue
		var arrays := node.mesh.surface_get_arrays(0)
		if not node.name.contains("_eye"):
			var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
			for i in colors.size():
				var tone := colors[i]
				var gloss := tone.a * 2
				if tone.a > 0.51:
					tone *= team
					gloss -= 1.04
				colors[i] = Color(tone, gloss)
			arrays[Mesh.ARRAY_COLOR] = colors
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		mesh.surface_set_material(0, _paint)
		parts[node.name.get_slice("_", 1)] = {"mesh": mesh, "at": node.position}
	cast.free()
	_baked[key] = parts
	return parts


func _wear(joint: Node3D, part: Dictionary) -> MeshInstance3D:
	var skin := MeshInstance3D.new()
	skin.mesh = part.mesh
	joint.add_child(skin)
	return skin


func setup(team: Color, slot: int) -> void:
	var parts := _dress(team, slot)
	_blink_time = (slot - 1) * 0.74
	hips = _joint(self, Vector3.UP * 0.84)
	chest = _joint(hips, Vector3.UP * 0.07)
	head = _joint(chest, Vector3(0, 0.65, -0.012))
	weapon = Blaster.new(team, slot == Rival.MARKSMAN)
	weapon.scale = Vector3.ONE * HOLD_SCALE
	chest.add_child(weapon)
	muzzle = weapon.flash
	_wear(hips, parts.hips)
	_wear(chest, parts.chest)
	_wear(head, parts.head)
	var visor := _wear(head, parts.lens)
	var glass := ShaderMaterial.new()
	glass.shader = preload("res://art/shield.gdshader")
	glass.set_shader_parameter(
		"coat", [Color("50deee"), Color("ffa136"), Color("79becf")][slot - 1]
	)
	visor.material_override = glass
	visor.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_expression = _wear(head, parts.expression)
	_expression.material_override = _paint
	if parts.has("tail"):
		_tail = _wear(head, parts.tail)
		_tail.position = parts.tail.at - parts.head.at
	for i in 2:
		var side := 2 * i - 1
		legs.append(_joint(hips, Vector3(side * 0.09, -0.02, 0)))
		knees.append(_joint(legs[i], Vector3.DOWN * THIGH))
		feet.append(_joint(knees[i], Vector3.DOWN * SHIN))
		arms.append(_joint(chest, Vector3(side * 0.212, 0.4, 0.008)))
		elbows.append(_joint(arms[i], Vector3.DOWN * UPPER))
		var eye: Dictionary = parts["eye%d" % i]
		_wear(legs[i], parts["leg%d" % i])
		_wear(knees[i], parts["knee%d" % i])
		_wear(feet[i], parts["foot%d" % i])
		_wear(arms[i], parts["arm%d" % i])
		_wear(elbows[i], parts["elbow%d" % i])
		var lens := _wear(_joint(head, eye.at - parts.head.at), eye)
		var paint := ShaderMaterial.new()
		paint.shader = preload("res://art/eye.gdshader")
		paint.set_shader_parameter("inset", -side * 0.004)
		paint.set_shader_parameter("radius", [0.020, 0.018, 0.016][slot - 1])
		lens.material_override = paint
		_eyes.append(paint)
	animate(0, 0, 0)


# Places a two-bone limb so its end meets the target, with the middle joint toward the pole.
func _bend(
	root: Node3D, middle: Node3D, target: Vector3, pole: Vector3, a: float, b: float
) -> void:
	var line := target - root.position
	var reach := clampf(line.length(), absf(a - b) + 0.01, a + b - 0.002)
	var along := line.normalized()
	var out := pole.slide(along).normalized()
	var cosine := clampf((a * a + reach * reach - b * b) / (2 * a * reach), -1, 1)
	var bone := along * cosine + out * sqrt(1 - cosine * cosine)
	var x := bone.cross(out).normalized()
	if x.is_zero_approx():
		x = Vector3.RIGHT
	root.basis = Basis(x, -bone, x.cross(-bone))
	var fold := clampf((a * a + b * b - reach * reach) / (2 * a * b), -1, 1)
	middle.rotation = Vector3(acos(fold) - PI, 0, 0)


func strike(push: Vector3, power: float) -> void:
	flinch = 0.18
	_sway_speed += Vector3(push.z, 0, -push.x) * 6.5 * power


func knock(push: Vector3) -> void:
	_fall = FALL_TIME
	_fall_dir = push.slide(Vector3.UP).normalized()
	if _fall_dir.is_zero_approx():
		_fall_dir = Vector3.BACK
	_fall_axis = Vector3.UP.cross(_fall_dir)
	_fall_angle = 0.1
	_fall_speed = 2.8
	pulse = 0
	weapon.recoil(0)


func revive() -> void:
	transform = Transform3D.IDENTITY
	if _tail:
		_tail.rotation = Vector3.ZERO
		_tail_velocity = Vector3.ZERO
	_eyelids(1.0)
	_focus = 0.0
	_expression.set_blend_shape_value(0, _focus)
	flinch = 0
	aim_pitch = 0
	pulse = 0
	tuck = 0
	squat = 0
	_fall = 0
	_sway = Vector3.ZERO
	_sway_speed = Vector3.ZERO
	_lean = Vector3.ZERO
	_drift = Vector3.ZERO


# A toppling body speeds up as it tips, then settles with one small rebound.
func collapse(dt: float) -> bool:
	if _fall <= 0:
		return false
	_fall -= dt
	_fall_speed += 17.0 * sin(_fall_angle) * dt
	_fall_angle += _fall_speed * dt
	if _fall_angle > PI / 2:
		_fall_angle = PI / 2
		_fall_speed *= -0.22
	var tip := _fall_angle / (PI / 2)
	basis = Basis(_fall_axis, _fall_angle)
	position = Vector3.UP * 0.15 * tip + _fall_dir * 0.28 * tip
	squat = 0.13 * sin(PI * minf(1, tip * 1.2))
	animate(0, 0, 0)
	for i in 2:
		var side := 2 * i - 1
		var loose := Vector3(
			side * (0.35 + 0.16 * tip), 0.36 - 0.1 * i + 0.2 * tip, -0.24 + 0.22 * tip
		)
		_bend(arms[i], elbows[i], loose, Vector3(side, -0.4, 0.3), UPPER, FOREARM)
	weapon.position += Vector3(0.14, -0.14, 0.06) * tip
	weapon.basis *= Basis(Vector3.RIGHT, -1.45 * tip)
	scale = Vector3.ONE * maxf(0.01, smoothstep(0.0, 0.16, _fall))
	return _fall > 0


func _eyelids(openness: float) -> void:
	if _openness == openness:
		return
	_openness = openness
	for eye in _eyes:
		eye.set_shader_parameter("openness", openness)


func animate(time: float, speed: float, dt: float) -> void:
	var motion := Vector3.FORWARD
	var local := Vector3.ZERO
	var body := get_parent() as CharacterBody3D
	if body and _fall <= 0:
		local = (body.basis.inverse() * body.velocity).slide(Vector3.UP)
		if local.length_squared() > 0.01:
			motion = local.normalized()
	var effort := smoothstep(0.03, 0.3, speed)
	gait = fposmod(gait + local.length() * dt / lerpf(1.0, CYCLE, minf(1, speed * 1.4)), 1.0)
	if dt > 0:
		_lean = _lean.lerp(((local - _drift) / dt).limit_length(34) / 34, 1 - exp(-10 * dt))
		_drift = local
		_sway_speed -= (_sway * 190 + _sway_speed * 17) * dt
		_sway += _sway_speed * dt
	_pitch = move_toward(_pitch, clampf(aim_pitch, -0.76, 0.76), dt * 4.5)
	var backward := motion.z > 0.35
	var turn := clampf(-motion.x * (-1 if backward else 1), -1, 1) * 0.62 * effort
	_hips_yaw = move_toward(_hips_yaw, turn, dt * 5.5) if dt > 0 else turn
	var breath := sin(3.0 * time)
	var kick := smoothstep(0.07, 0.26, pulse)
	flinch = maxf(0, flinch - dt)
	var bounce := sin(gait * TAU * 2 - 0.7) * 0.024 * effort
	hips.position = Vector3(0, 0.825 - 0.035 * effort + bounce + breath * 0.004 - squat, 0)
	hips.basis = Basis(Vector3.UP, _hips_yaw - 0.24 * (1 - effort))
	var twist := sin(gait * TAU) * 0.09 * effort
	var lean := motion * 0.13 * effort + _lean * 0.2
	var posture := (
		Basis(Vector3.RIGHT, -0.07 + lean.z + _sway.x - squat * 1.1 + kick * 0.05 + _pitch * 0.35)
		* Basis(Vector3.BACK, -lean.x + _sway.z)
		* Basis(Vector3.UP, -0.42 + twist)
	)
	chest.basis = hips.basis.inverse() * posture
	head.basis = (
		posture.inverse()
		* Basis(Vector3.BACK, (_sway.z - lean.x) * 0.4)
		* Basis(Vector3.RIGHT, _pitch * 0.75 + _sway.x * 1.2 + breath * 0.012)
	)
	var hold := Basis(Vector3.RIGHT, _pitch + kick * 0.13 + _sway.x * 0.5)
	weapon.basis = (posture.inverse() * hold).scaled(Vector3.ONE * HOLD_SCALE)
	weapon.position = (
		Vector3(0.05, 0.35 + breath * 0.004 + bounce * 0.4, 0)
		+ posture.inverse() * (hold * Vector3(0.055, 0, -0.31 + kick * 0.075))
	)
	weapon.recoil(smoothstep(0.13, 0.26, pulse))
	pulse = maxf(0, pulse - dt)
	_step(motion, effort)
	for i in 2:
		var side := 2 * i - 1
		var grip := weapon.transform * _grips[i]
		_bend(arms[i], elbows[i], grip, Vector3(side * 0.75, -1, 0.35), UPPER, FOREARM)
	_blink_time = fposmod(_blink_time + dt, 3.4)
	var open := smoothstep(0.012, 0.089, absf(_blink_time - 3.28))
	_eyelids(0.0 if _fall > 0 else minf(open, 1.0 - 0.7 * smoothstep(0.0, 0.1, flinch)))
	var tension := maxf(0.28 * effort, 0.55 * kick)
	if flinch > 0.06 or _fall > 0:
		tension = 1.0
	var rate := 14.0 if tension > _focus else 3.0
	var focus := 1.0 if _fall > 0 else move_toward(_focus, tension, dt * rate)
	if focus != _focus:
		_focus = focus
		_expression.set_blend_shape_value(0, _focus)
	if _tail:
		_swing_tail(time, effort, dt)


func _swing_tail(time: float, effort: float, dt: float) -> void:
	var lift := sin(2.7 * time) * 0.045 + effort * (0.17 + sin(gait * TAU * 2) * 0.14)
	var sway := 0.08 * sin(time * 1.75) + 0.14 * effort * sin(gait * TAU)
	var target := Vector3(-lift - 0.22 * tuck, sway, 0) - _sway * 0.48
	var step := minf(dt, 0.05)
	_tail_velocity += (target - _tail.rotation) * 240 * step
	_tail_velocity *= exp(-15 * step)
	_tail.rotation += _tail_velocity * step


func _step(motion: Vector3, effort: float) -> void:
	var into := hips.transform.affine_inverse()
	for i in 2:
		var side := 2 * i - 1
		var phase := fposmod(gait + 0.5 * i, 1.0)
		var travel := 0.0
		var lift := 0.0
		var toe := 0.0
		if phase < STANCE:
			var planted := phase / STANCE
			travel = lerpf(0.38, -0.5, planted)
			toe = -smoothstep(0.55, 1.0, planted) * 0.75
			lift = smoothstep(0.55, 1.0, planted) * 0.1
		else:
			var swing := (phase - STANCE) / (1 - STANCE)
			travel = lerpf(-0.5, 0.38, smoothstep(0.0, 1.0, swing))
			lift = 0.1 * (1 - swing) + 0.27 * sin(PI * minf(1, swing * 1.12))
			toe = lerpf(-0.75, 0.22, swing)
		var idle := Vector3(side * 0.13, SOLE, 0.17 if i else -0.15)
		var run := motion * travel + Vector3(side * 0.07, SOLE + maxf(0, lift), 0)
		var target := idle.lerp(run, effort)
		target = target.lerp(Vector3(side * 0.1, 0.36 if i else 0.27, -0.2 if i else 0.3), tuck)
		_bend(legs[i], knees[i], into * target, Vector3(side * 0.12, 0, -1), THIGH, SHIN)
		var pitch := lerpf(toe * effort * -motion.z, -0.5, tuck)
		var flat := (
			hips.basis.inverse()
			* Basis(Vector3.UP, _hips_yaw * 0.8 - side * 0.14)
			* Basis(Vector3.RIGHT, pitch)
		)
		feet[i].basis = (legs[i].basis * knees[i].basis).inverse() * flat
