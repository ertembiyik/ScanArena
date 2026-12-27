extends SubViewport

const Athlete := preload("res://athlete.gd")
var hero := Athlete.new()
var elapsed := 0.0


func _init() -> void:
	transparent_bg = true
	own_world_3d = true
	render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	msaa_3d = Viewport.MSAA_4X
	size = Vector2i(832, 832)
	var lens := Camera3D.new()
	lens.position = Vector3(0, 0.99, 3.26)
	lens.fov = 39
	add_child(lens)
	add_child(hero)
	hero.setup(Color("0087ec"), 1)
	var studio := WorldEnvironment.new()
	var env := Environment.new()
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color("c8d7ff")
	env.ambient_light_energy = 0.58
	studio.environment = env
	add_child(studio)
	_light(Vector3(-34, -28, 0), Color("ffe4c9"), 1.05)
	_light(Vector3(-22, 135, 0), Color("fff2cb"), 2.4)
	_light(Vector3(6, 64, 0), Color("60dfff"), 0.62)
	_process(0)


func _light(angles: Vector3, tint: Color, power: float) -> void:
	var key := DirectionalLight3D.new()
	key.rotation_degrees = angles
	key.light_color = tint
	key.light_energy = power
	add_child(key)


func _process(dt: float) -> void:
	elapsed += dt
	hero.position = Vector3(0.125, 0.010 + 0.024 * sin(elapsed * 2.5), 0)
	hero.rotation_degrees = Vector3(0, 142 + 4.5 * sin(elapsed * 1.6), 10)
	hero.animate(elapsed, 0, dt)
	hero.chest.rotation.x = -0.23
	hero.chest.rotation.y = -0.17 + 0.06 * sin(2 * elapsed)
	hero.head.rotation.y = 0.36
	hero.head.rotation.x = 0.14
	hero.legs[1].rotation.x = 1.36 + 0.09 * sin(elapsed * 3.0)
	hero.knees[1].rotation.x = -1.22
	hero.legs[0].rotation.x = -0.57
	hero.knees[0].rotation.x = -0.54 + 0.08 * cos(elapsed * 3.0)
