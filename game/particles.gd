extends MultiMeshInstance3D

enum Kind { STREAK, GLOW, SMOKE, FLAME, RING }
const LIMIT := 320
const WARM := Color("ff9635")
const DUST := Color("463e3b")
var _rng := RandomNumberGenerator.new()
var _live: Array[Particle] = []


class Particle:
	var kind: Kind
	var point: Vector3
	var motion: Vector3
	var axis: Vector3
	var tint: Color
	var width: float
	var lifetime: float
	var age := 0.0
	var spin: float
	var gravity: float
	var growth: float


func _init() -> void:
	var finish := ShaderMaterial.new()
	finish.shader = preload("res://art/flare.gdshader")
	finish.set_shader_parameter("vapor", preload("res://art/vapor.png"))
	var quad := QuadMesh.new()
	quad.material = finish
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_colors = true
	multimesh.use_custom_data = true
	multimesh.mesh = quad
	multimesh.instance_count = LIMIT
	multimesh.visible_instance_count = 0
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	extra_cull_margin = 6.0


func _emit(
	kind: Kind,
	point: Vector3,
	tint: Color,
	width: float,
	duration: float,
	motion := Vector3.ZERO,
	growth := 0.0,
	gravity := 0.0,
	axis := Vector3.ZERO
) -> void:
	if _live.size() == LIMIT:
		return
	var p := Particle.new()
	p.kind = kind
	p.point = point
	p.motion = motion
	p.axis = axis
	p.tint = tint.srgb_to_linear()
	p.lifetime = duration
	p.spin = _rng.randf_range(-PI, PI)
	p.gravity = gravity
	p.growth = growth
	p.width = width
	_live.append(p)


func _scatter() -> Vector3:
	var y := _rng.randf_range(-1, 1)
	var radial := Vector2.from_angle(_rng.randf() * TAU) * sqrt(1 - y * y)
	return Vector3(radial.x, y, radial.y)


func step(dt: float) -> void:
	var index := 0
	while index < _live.size():
		var p := _live[index]
		p.age += dt
		if p.age >= p.lifetime:
			_live[index] = _live.back()
			_live.pop_back()
			continue
		var t := p.age / p.lifetime
		var width := p.width + p.growth * t
		var pose := Transform3D.IDENTITY
		var at := p.point + p.motion * p.age - Vector3.UP * (0.5 * p.gravity * p.age * p.age)
		if p.kind == Kind.STREAK:
			if p.axis.is_zero_approx():
				pose.basis.x = (p.motion - Vector3.UP * p.gravity * p.age) * (0.039 - 0.03 * t)
			else:
				pose.basis.x = p.axis * (1.0 - t)
				at += p.axis * t * 0.5
		elif p.kind == Kind.RING:
			pose.basis = pose.basis.scaled(Vector3.ONE * width)
		pose.origin = at
		multimesh.set_instance_transform(index, pose)
		multimesh.set_instance_color(index, p.tint)
		multimesh.set_instance_custom_data(index, Color(p.kind, width, p.spin + t * 0.55, t))
		index += 1
	multimesh.visible_instance_count = index


func shot(start: Vector3, end: Vector3, tint: Color, heavy: bool) -> void:
	var axis := end - start
	if axis.length_squared() < 0.01:
		return
	var size := 1.65 if heavy else 1.0
	_emit(
		Kind.STREAK,
		(start + end) * 0.5,
		Color(tint, 0.6),
		0.13 * size,
		0.084,
		Vector3.ZERO,
		0,
		0,
		axis
	)
	_emit(
		Kind.SMOKE,
		start + axis.normalized() * 0.14,
		Color("abb7be", 0.24),
		0.06,
		0.29,
		axis.normalized() * 0.95 + Vector3.UP * 0.45,
		0.32 * size
	)
	for i in 4:
		var v := axis.normalized() * 3.6 + _scatter() * 1.35
		_emit(Kind.STREAK, start + v * 0.033, tint, 0.025 * size, 0.095, v, 0, 3)


func impact(at: Vector3, normal: Vector3, tint: Color, heavy: bool) -> void:
	var size := 1.55 if heavy else 1.0
	_emit(Kind.GLOW, at + normal * 0.06, tint, 0.95 * size, 0.145)
	for i in 13 if heavy else 7:
		var dir := _scatter()
		if dir.dot(normal) < 0:
			dir = dir.bounce(normal)
		var v := (dir + normal * 0.3) * _rng.randf_range(2, 6) * size
		_emit(
			Kind.STREAK,
			at + v * 0.02,
			WARM if i % 3 == 0 else tint,
			0.052 * size,
			_rng.randf_range(0.1, 0.28),
			v,
			0,
			15
		)
	_emit(
		Kind.SMOKE,
		at + normal * 0.15,
		Color("aaa59e", 0.58),
		0.19,
		0.43,
		normal * 0.47 + Vector3.UP * 0.4,
		0.85 * size
	)


func explosion(at: Vector3) -> void:
	_emit(Kind.GLOW, at, Color("ffbe67"), 6.5, 0.14)
	_emit(Kind.RING, at, WARM, 0.48, 0.18, Vector3.ZERO, 7.5)
	for i in 14:
		var v := _scatter() * _rng.randf_range(1.5, 4.5) + Vector3.UP * 1.8
		_emit(Kind.FLAME, at + v * 0.09, WARM, 1.13, _rng.randf_range(0.24, 0.52), v, 1.5)
		_emit(
			Kind.SMOKE,
			at + v * 0.15,
			Color(DUST, 0.82),
			1.2,
			_rng.randf_range(0.96, 1.64),
			v * 0.42,
			3.1
		)
	for i in 55:
		var v := _scatter() * _rng.randf_range(4, 16)
		v.y = absf(v.y) * 0.93
		_emit(
			Kind.STREAK,
			at + v * 0.026,
			WARM,
			_rng.randf_range(0.028, 0.13),
			_rng.randf_range(0.24, 0.75),
			v,
			0,
			26
		)
	for i in 18:
		var v := _scatter() * _rng.randf_range(0.5, 3.0)
		v.y = absf(v.y) + 1.0
		_emit(Kind.GLOW, at + v * 0.25, WARM, 0.135, _rng.randf_range(0.48, 1.08), v, 0, 7.8)
	light(at + Vector3.UP * 0.32, Color("ff752d"), 8.5, 10, 0.32)


func trail(at: Vector3, velocity: Vector3) -> void:
	_emit(Kind.GLOW, at, Color("ff4574", 0.44), 0.27, 0.115, -velocity * 0.09)
	_emit(Kind.SMOKE, at, Color("b2a2a1", 0.37), 0.13, 0.3, Vector3.UP * 0.38, 0.38)


func claim(at: Vector3, who: Node3D, tint: Color) -> void:
	var chest := who.position + Vector3.UP
	_emit(Kind.RING, who.position + Vector3.UP * 0.04, tint, 0.6, 0.39, Vector3.UP * 0.52, 2.6)
	_emit(Kind.GLOW, at, Color(tint, 0.72), 1.1, 0.28)
	for i in 21:
		var start := at + _scatter() * _rng.randf_range(0.1, 0.45)
		var duration := _rng.randf_range(0.19, 0.39)
		var target := chest + _scatter() * 0.24
		var v := (target - start) / duration + Vector3.UP * duration * 9
		_emit(Kind.STREAK, start, tint, 0.042, duration, v, 0, 18)
		_emit(Kind.GLOW, start, Color(tint, 0.6), 0.132, duration, v, 0, 18)
	light(chest, tint, 2.45, 3.8, 0.37)


func light(at: Vector3, tint: Color, energy: float, reach: float, duration: float) -> void:
	var glow := OmniLight3D.new()
	add_child(glow)
	glow.position = at
	glow.light_color = tint
	glow.light_energy = energy
	glow.omni_range = reach
	var fade := glow.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	fade.tween_property(glow, "light_energy", 0.0, duration)
	fade.tween_callback(glow.queue_free)
