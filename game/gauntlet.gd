extends "res://toys.gd"

const Blaster := preload("res://blaster.gd")
var flash: MeshInstance3D
var sway := Vector2.ZERO
var _claim := OmniLight3D.new()
var _fade: Tween
var _pulse := Blaster.new(BLUE, false, true)
var _comet := Blaster.new(BLUE, true, true)


func _ready() -> void:
	_claim.omni_range = 0.52
	_claim.light_energy = 0
	_claim.position = Vector3(-0.06, 0.15, -0.27)
	add_child(_claim)
	add_child(_pulse)
	add_child(_comet)
	scale = Vector3.ONE * 0.34
	var grip := Vector3(0.013, -0.136, 0.038)
	ball(grip, Vector3(0.193, 0.204, 0.194), NAVY)
	ball(grip + Vector3(-0.057, 0.036, 0.026), Vector3(0.118, 0.096, 0.185), MILK).rotation.x = 0.28
	for i in 3:
		var knuckle := grip + Vector3(-0.06, 0.042 - 0.043 * i, -0.047)
		ball(knuckle, Vector3(0.09, 0.06, 0.084), BLUE)
	for i in 4:
		var pos := grip + Vector3(0.03 + 0.015 * i, -0.041 * i, 0.075 + 0.067 * i)
		var band := tube(pos, 0.109 + 0.01 * i, 0.076, [NAVY, GOLD, MILK, BLUE][i])
		band.rotation.x = -1.04
	var palm := Vector3(-0.07, -0.104, -0.144)
	ball(palm, Vector3(0.203, 0.211, 0.19), NAVY)
	ball(palm + Vector3(-0.044, 0.055, -0.01), Vector3(0.091, 0.098, 0.179), BLUE)
	for i in 3:
		var joint := palm + Vector3(-0.081, -0.015, -0.046 + i * 0.046)
		ball(joint, Vector3(0.047, 0.087, 0.042), MILK)
	for i in 3:
		var at := palm + Vector3(-0.037 * i, -0.055 - i * 0.046, 0.071 + 0.054 * i)
		var band := tube(at, 0.097 + 0.011 * i, 0.096, [NAVY, GOLD, BLUE][i])
		band.quaternion = Quaternion(Vector3.UP, Vector3(-0.037, -0.046, 0.054).normalized())
	paint(MILK).albedo_color = Color("bfc0b7")
	paint(NAVY).albedo_color = Color("20252b")
	paint(GOLD).metallic = 0.75
	paint(BLUE).roughness = 0.37
	for mesh in find_children("*", "MeshInstance3D", true, false):
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.layers = 1 << 16
	pose(0, 0, 0, Blaster.CYAN)


func claim(tint: Color) -> void:
	if _fade:
		_fade.kill()
	_claim.light_color = tint
	_claim.light_energy = 1.8
	_fade = _claim.create_tween().set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_fade.tween_property(_claim, "light_energy", 0.0, 0.48)


func pose(
	phase: float,
	effort: float,
	pulse: float,
	tint: Color,
	charge := 1.0,
	refill := 0.0,
	throw_age := 1.0
) -> void:
	var heavy := tint.r > tint.b
	_pulse.visible = not heavy
	_comet.visible = heavy
	var weapon := _comet if heavy else _pulse
	flash = weapon.flash
	weapon.body.set_instance_shader_parameter("charge", charge)
	var reload_tilt := smoothstep(0.0, 0.32, refill) * (1.0 - smoothstep(0.61, 0.94, refill))
	var release := smoothstep(0.0, 0.085, throw_age) * (1.0 - smoothstep(0.10, 0.29, throw_age))
	var kick := smoothstep(0.06, 0.92, pulse)
	weapon.recoil(smoothstep(0.48, 1.0, pulse))
	var rise := kick * (0.2 if heavy else 0.1)
	var weight := 0.008 if heavy else 0.0
	position = Vector3(
		0.134 + 0.009 * sin(phase) * effort,
		-0.125 - weight + 0.005 * cos(phase * 2) * effort + 0.011 * kick,
		-0.266 + 0.17 * rise
	)
	sway = sway.lerp(Vector2.ZERO, 0.16)
	position += Vector3(sway.x, -sway.y, 0) * 0.16
	rotation = Vector3(
		0.045 + rise, 0.22 + 0.024 * sin(phase) * effort, 0.055 - 0.6 * rise - sway.x * 0.7
	)
	position += Vector3(
		0.027 * release, -0.061 * release - 0.026 * reload_tilt, 0.035 * reload_tilt
	)
	rotation += Vector3(
		0.18 * reload_tilt - 0.16 * release, 0.18 * reload_tilt, 0.67 * reload_tilt - 0.23 * release
	)
