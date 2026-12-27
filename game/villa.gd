extends "res://interior.gd"

const STARTS := [Vector3(45, 0, 10), Vector3(52, 0, 17), Vector3(21, 0, 10), Vector3(9, 0, 23)]
const RETURNS := [
	[Vector3(85, 0, 7), Vector3(58, 0, 17), Vector3(107, 0, 10)],
	[Vector3(5, 0, 7), Vector3(9, 0, 24), Vector3(34, 0, 13)]
]

var floor_mat := ShaderMaterial.new()
var measures: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://villa.txt"))


func _ready() -> void:
	extent = Vector2i(ceili(measures.kitchen_wall), ceili(measures.back_wall))
	starts = STARTS
	returns = RETURNS
	super()
	Daylight.sky(
		self,
		[
			Vector3(0, 17, 18),
			Vector3(38, 14, 7),
			Vector3(72, 19, 4),
			Vector3(112, 14, 4),
			Vector3(-23, 21, 17)
		],
		true
	)
	_shell()
	_lounge()
	_media_wall()
	_staircase()
	_dining()
	_kitchen()
	_courtyard()
	var walls := preload("res://room_light.gd").bake(extent, obstacles, floor_mat)
	Daylight.finish(self, floor_mat, walls)
	if OS.has_feature("mobile"):
		preload("res://static_room.gd").batch(self, {})
	routes.generate(self)


func _shell() -> void:
	var length: float = measures.kitchen_wall
	var width: float = measures.back_wall
	var high: float = measures.ceiling
	floor_mat.shader = preload("res://tiles.gdshader")
	var tiles := box(Vector3(length / 2, -0.18, width / 2), Vector3(length, 0.36, width), SAND)
	tiles.material_override = floor_mat
	furnish(Vector3(length / 2, 31, width + 0.35), Vector3(length, 62, 0.7), PLASTER)
	furnish(Vector3(length + 0.35, high / 2, width / 2), Vector3(0.7, high, width), PLASTER)
	box(Vector3(length / 2, 0.4, width - 0.1), Vector3(length, 0.8, 0.2), SAND)
	box(Vector3(23, high + 0.3, 19), Vector3(46, 0.6, 38), SAND)
	box(Vector3(112, high + 0.3, 19), Vector3(46, 0.6, 38), SAND)
	box(Vector3(67.5, 62, 19), Vector3(47, 0.6, 38), SAND)
	box(Vector3(45.9, 45, 19), Vector3(0.25, 33, 38), PLASTER)
	box(Vector3(89, 45, 14.5), Vector3(0.25, 33, 29), PLASTER)
	box(Vector3(89, 56, 33.5), Vector3(0.25, 12, 9), PLASTER)
	box(Vector3(95, 29, 33.5), Vector3(13, 1.2, 9), PLASTER)
	box(Vector3(101, 40, 33.5), Vector3(0.5, 22, 9), PLASTER)
	for z in [29, 38]:
		box(Vector3(95, 40, z), Vector3(13, 22, 0.2), PLASTER)
	box(Vector3(68, 32, 0), Vector3(43, 2, 0.5), IRON)
	solid(Vector3(-0.2, high / 2, 19), Vector3(0.45, high, 38))
	solid(Vector3(length / 2, high / 2, -0.2), Vector3(length, high, 0.45))
	for z in [12.7, 25.3]:
		rail(Vector3(0.48, 8, z), Vector3(0.48, 12, z), 0.19, IRON)
		for y in [8, 12]:
			rail(Vector3(0, y, z), Vector3(0.48, y, z), 0.17, IRON)
	for z in [0, 12.7, 25.3, 37.9]:
		box(Vector3(0, high / 2, z), Vector3(0.45, high, 0.35), IRON)
	for y in [0.25, high - 0.25]:
		box(Vector3(0, y, 19), Vector3(0.5, 0.5, width), IRON)
		box(Vector3(length / 2, y, 0), Vector3(length, 0.5, 0.45), IRON)
	for x in [0, 10, 38, 47, 58, 70, 82, 94, 105, 116, 127, 134]:
		var h := 61.7 if x >= 47 and x <= 82 else high
		box(Vector3(x, h / 2, 0), Vector3(0.36, h, 0.45), IRON)
	for x in [46.0, 89.0]:
		furnish(Vector3(x, 31, 0), Vector3(1.85, 62, 1.9), PLASTER)
	furnish(Vector3(24, high / 2, measures.tv_wall - 0.3), Vector3(28, high, 0.6), PLASTER)
	for x in [32, 62, 86, 108, 125]:
		for z in [8.0, 29.0]:
			var y := 61.6 if x > 46 and x < 89 else high
			tube(Vector3(x, y - 0.08, z), 0.51, 0.15, IRON)
			tube(Vector3(x, y - 0.18, z), 0.4, 0.08, MILK)


func _lounge() -> void:
	var back: float = measures.back_wall
	var seat: float = measures.sofa_height
	var front: float = measures.sofa_front
	var chaise: float = measures.chaise_front
	for segment in [Vector3(22.5, 26.7, front), Vector3(40.6, 9.4, chaise)]:
		var depth: float = back - segment.z
		var z: float = back - depth / 2
		make_seat(
			Vector3(segment.x, seat, z),
			Vector3(segment.y, 0, depth),
			Vector3.RIGHT,
			LINEN,
			4 if segment.y > 10 else 1
		)
		solid(Vector3(segment.x, 5.6, back - 2.47), Vector3(segment.y, 3.45, 4.94))
		rounded(Vector3(segment.x, 5.1, back - 1), Vector3(segment.y, 4.4, 1.98), LINEN, 0.52)
	furnish(Vector3(44.4, 5.1, 30.8), Vector3(1.8, 4.1, 11.5), LINEN, 0.44)
	for i in 5:
		contact(Vector3(12.9 + i * 6.75, seat, 34.35), 5.9, 1.4, 1.8)
		var pad := rounded(
			Vector3(12.9 + i * 6.75, 5.43, 34.45), Vector3(6.75, 3.85, 2), Color("f7dca8"), 0.92
		)
		pad.rotation = Vector3(0.28, 0.1 * cos(i * 4.0), 0.06 * sin(i * 3.5))
	var pillows := preload("res://art/throw_pillows_01/throw_pillows_01.gltf").instantiate()
	for i in 2:
		var cushion := pillows.get_child(0) as Node3D
		cushion.owner = null
		pillows.remove_child(cushion)
		cushion.position = Vector3([16.5, 40.9][i], seat - 0.12, 31.8)
		cushion.scale = Vector3.ONE * 8.8
		cushion.rotate_x(0.34)
		add_child(cushion)
	pillows.free()
	rounded(Vector3(12, seat + 0.3, 31), Vector3(4.8, 0.64, 4.6), SAND, 0.25)
	for i in 3:
		rounded(
			Vector3(10.4 + i * 1.6, seat + 0.61, 31),
			Vector3(0.86, 0.07, 4.45),
			Color("6edada"),
			0.03
		)
	rounded(Vector3(41, seat + 0.34, 20.4), Vector3(5.6, 0.69, 4.1), SAND, 0.32)
	_on_cushion(laptop(Vector3(39, seat, 25)))
	solid(Vector3(39, seat + 1, 26.1), Vector3(3.1, 2, 0.55))
	solid(Vector3(41, seat + 0.34, 20.4), Vector3(5.6, 0.69, 4.1))
	_on_cushion(_racket(Vector3(33.8, seat, 31.25)))
	_wall_decor()
	_coffee()
	for i in 3:
		var base := Vector3(22 + i * 2.8, [21.0, 19.0, 22.0][i], 18 + i % 2 * 3.0)
		_pendant(base, [1.55, 2.1, 1.28][i])


func _on_cushion(prop: Node3D) -> void:
	for bounds in cushions:
		if bounds.has_point(prop.position):
			var pad := cushions[bounds]
			pad.material_override.set_shader_parameter("loaded_seat", true)
			prop.reparent(pad)
			# Follow the cushion's compression without stretching rigid parts.
			prop.set_disable_scale(true)
			return
	push_error("No cushion under prop at %s" % prop.position)


func _racket(at: Vector3) -> Node3D:
	var racket := Node3D.new()
	add_child(racket)
	var rim := hoop(Vector3.UP * 0.12, 1.19, 0.12, IRON)
	rim.scale.x = 1.28
	rim.reparent(racket, false)
	var strings := MultiMesh.new()
	strings.transform_format = MultiMesh.TRANSFORM_3D
	strings.mesh = BoxMesh.new()
	strings.instance_count = 30
	for i in 15:
		var offset := (i - 7) / 8.0
		var chord := 2.3 * sqrt(1.0 - offset * offset)
		var across := Basis.from_scale(Vector3(chord * 1.28, 0.018, 0.018))
		var along := Basis.from_scale(Vector3(0.018, 0.018, chord))
		var z := offset * 1.15
		strings.set_instance_transform(i, Transform3D(across, Vector3(0, 0.12, z)))
		strings.set_instance_transform(i + 15, Transform3D(along, Vector3(z * 1.28, 0.12, 0)))
	var net := MultiMeshInstance3D.new()
	net.multimesh = strings
	net.material_override = paint(SAND)
	racket.add_child(net)
	for side in [-1, 1]:
		var joint := Vector3(-1.23, 0.12, side * 0.69)
		rail(joint, Vector3(-2.6, 0.12, 0), 0.15, IRON).reparent(racket, false)
	var grip := rounded(Vector3(-3.48, 0.15, 0), Vector3(2.05, 0.3, 0.34), NAVY, 0.11)
	grip.reparent(racket, false)
	var tennis_ball := ball(Vector3(-0.48, 0.47, 0.16), Vector3.ONE * 0.68, Color("d7ed33"))
	tennis_ball.reparent(racket, false)
	contact(Vector3.ZERO, 1.96, 1.44, 1.0).reparent(racket, false)
	contact(Vector3(-3.4, 0, 0), 1.96, 0.24, 0.32).reparent(racket, false)
	racket.position = at
	racket.rotation.y = -0.48
	return racket


func _wall_decor() -> void:
	var z: float = measures.back_wall
	for i in 2:
		box(Vector3(20 - i * 4, 15 + i * 4, z - 1.05), Vector3(24 - i * 8, 0.27, 2.1), TEAK)
	for x in [13, 16]:
		rail(Vector3(x, 19, z - 1), Vector3(x, 21.2, z - 1), 0.09, IRON)
		hoop(Vector3(x, 21.2, z - 1), 0.82, 0.43, Color("cf9f66")).rotation.x = PI / 2
	var vase := preload("res://art/ceramic_vase_02/ceramic_vase_02.gltf").instantiate() as Node3D
	vase.scale = Vector3.ONE * 8.5
	vase.position = Vector3(17, 15.15, z - 1)
	add_child(vase)
	vessel(Vector3(24, 15.15, z - 1), 1.9, Color("a09176"))
	rounded(Vector3(26, 25.45, z - 1.15), Vector3(9, 3.1, 2.25), SAND, 0.46)
	box(Vector3(26, 24.5, z - 2.23), Vector3(7.8, 0.4, 0.12), IRON)
	box(Vector3(39, 15.9, z - 0.21), Vector3(9.7, 7.3, 0.42), WALNUT)
	box(Vector3(39, 15.9, z - 0.45), Vector3(9.4, 7, 0.1), SAND)
	for i in 3:
		var stroke := hoop(
			Vector3(37.3 + 1.65 * i, 15.9 + sin(i * 4.0) * 0.49, z - 0.76),
			2.26,
			0.19,
			BRASS if i == 1 else IRON
		)
		stroke.rotation.x = PI / 2
		stroke.rotate_z([0.59, -0.86, 0.44][i])
		stroke.scale.x = 0.75


func _pendant(base: Vector3, radius: float) -> void:
	rail(base, Vector3(base.x, measures.ceiling, base.z), 0.065, IRON)
	var wicker := Color("d79d53")
	for i in 9:
		var r := radius * (0.4 + 0.6 * sin(i * 0.31 + 0.6))
		hoop(base + Vector3.UP * i * 0.34, r, 0.08, wicker)
	for i in 16:
		var dir := Vector3(cos(i * PI / 8), 0, sin(i * PI / 8)) * radius
		rail(base + dir * 0.73, base + dir + Vector3.UP * 1.1, 0.08, wicker)
		rail(base + dir + Vector3.UP * 1.1, base + dir * 0.42 + Vector3.UP * 2.75, 0.08, wicker)
	var bulb := paint(Color("fff2b5"))
	bulb.emission_enabled = true
	bulb.emission = Color("ffcd7c")
	bulb.emission_energy_multiplier = 5.0
	ball(base + Vector3.UP * 1.1, Vector3(1.15, 1.8, 1.15), Color("fff2b5"))
	Daylight.lamp(self, base, Color("ffc884"), 1.5, 20.0, false)


func _coffee() -> void:
	var rug := tube(Vector3(25, 0.035, 19.5), 7.55, 0.07, LINEN)
	var mat := ShaderMaterial.new()
	mat.shader = preload("res://woven.gdshader")
	mat.set_shader_parameter("yarn", preload("res://art/surfaces/cloth.jpg"))
	mat.set_shader_parameter("fiber", preload("res://art/surfaces/cloth_relief.jpg"))
	rug.material_override = mat
	var height: float = measures.coffee_height
	for p in [
		Vector3(23.5, 0, 17.4),
		Vector3(26.65, 0, 17.4),
		Vector3(26.65, 0, 20.55),
		Vector3(23, 0.68, 22.5)
	]:
		contact(Vector3(p.x, 0.075, p.z), 3.1, 3.1, 1.45, p.y)
		furnish(Vector3(p.x, height / 2, p.z), Vector3(3.14, height, 3.14), WALNUT, 0.09, p.y)
		for r in [0.56, 0.85, 1.12, 1.32]:
			hoop(Vector3(p.x, height, p.z), r, 0.018, Color("9f5930")).scale.z = 0.92
	var remote := rounded(
		Vector3(26.6, height + 0.11, 20.4), Vector3(0.48, 0.22, 1.97), IRON, 0.105
	)
	remote.rotation.y = 0.11
	for i in 4:
		box(
			Vector3(26.6 + i * 0.023, height + 0.23, 20.35 + 0.2 * i),
			Vector3(0.32, 0.03, 0.1),
			MILK
		)


func _media_wall() -> void:
	var depth: float = measures.console_front
	contact(Vector3(37.6, 0, 2.3), 2.9, 2.9)
	contact(Vector3(11.6, 0, 2.57), 2.9, 2.9)
	var z: float = measures.tv_wall
	furnish(Vector3(24.6, 1.82, depth / 2), Vector3(21.2, 3.64, depth), WALNUT, 0.14)
	for side in [-1, 1]:
		var x: float = 24.6 + side * 3.3
		rounded(Vector3(x, 1.81, depth), Vector3(6.52, 2.95, 0.18), TEAK, 0.06)
		ball(Vector3(24.6 + side * 0.58, 1.88, depth + 0.2), Vector3.ONE * 0.24, BRASS)
		for y in [1.05, 2.59]:
			rounded(Vector3(24.6 + side * 8.59, y, depth), Vector3(3.37, 1.45, 0.18), TEAK, 0.055)
			ball(Vector3(24.6 + side * 8.59, y, depth + 0.2), Vector3.ONE * 0.23, BRASS)
	landing(Vector3(24.6, 3.71, depth / 2), Vector3(21.48, 0.29, depth + 0.35))
	furnish(Vector3(24.6, 3.71, depth / 2), Vector3(21.48, 0.29, depth + 0.35), TEAK, 0.08)
	furnish(Vector3(24.6, 10.2, z + 0.54), Vector3(14.7, 8.45, 0.6), Color("101821"), 0.13)
	box(Vector3(24.6, 10.2, z + 0.86), Vector3(14.42, 8.17, 0.06), Color("243240"))
	rounded(Vector3(32, 3.98, 3), Vector3(0.56, 0.24, 1.98), SAND, 0.1).rotation.y = 0.41
	vessel(Vector3(11.6, 0, 2.57), 5.75, SAND)
	for i in 5:
		hoop(Vector3(11.6, 1.5 + i * 0.55, 2.57), 2.23 - 0.095 * (i - 1.5) ** 2, 0.075, PLASTER)
	solid(Vector3(11.6, 2.85, 2.57), Vector3(4.1, 5.7, 4.1))
	tube(Vector3(13.5, 3.6, 1.1), 0.68, 7.2, IRON)
	houseplant(Vector3(37.6, 0, 2.3), 4.6)
	solid(Vector3(37.6, 3.3, 2.3), Vector3(4.4, 6.6, 4.4))


func _staircase() -> void:
	var x: float = measures.stair_foot
	for i in 3:
		var h := 13.0 + i * 4
		furnish(Vector3(x - 0.5, h / 2, 21.4 + i * 6.6), Vector3(0.91, h, 6.6), PLASTER)
		box(Vector3(x - 0.5, h, 21.4 + i * 6.6), Vector3(1, 0.24, 6.62), WALNUT)
	for i in 4:
		var h := 1.85 * (i + 1)
		var z := 23.9 + i * 2.82
		furnish(Vector3(x + 4.5, h / 2, z), Vector3(9, h, 2.82), WALNUT)
		box(Vector3(x + 4.5, h, z), Vector3(9.08, 0.24, 3.01), TEAK)
		rail(Vector3(x + 9, h, z), Vector3(x + 9, h + 8.5, z), 0.15, IRON)
	furnish(Vector3(x + 4.5, 3.7, 35.9), Vector3(9, 7.4, 4), WALNUT)
	rail(Vector3(x + 9, 1.85, 23.9), Vector3(x + 9, 10.35, 23.9), 0.37, WALNUT)
	rail(Vector3(x + 9, 10.35, 23.9), Vector3(x + 9, 15.9, 32.36), 0.4, WALNUT)
	for i in 12:
		var y := 9.25 + 1.85 * i
		var u := x + 10.4 + i * 2.8
		furnish(Vector3(u, y - 1.35, 33.55), Vector3(2.81, 2.7, 8.8), PLASTER)
		box(Vector3(u, y, 33.55), Vector3(3.01, 0.26, 8.88), WALNUT)
		box(Vector3(u - 1.4, y - 0.91, 33.55), Vector3(0.18, 1.84, 8.8), WALNUT)
		for sign_x in [-1, 1]:
			var pos := Vector3(u + sign_x * 0.69, y, 29.35)
			rail(pos, pos + Vector3.UP * (8.55 + sign_x * 0.456), 0.12, IRON)
	rail(Vector3(x + 9, 15.9, 32.36), Vector3(x + 9, 16.88, 29.35), 0.4, WALNUT)
	rail(Vector3(x + 9, 16.88, 29.35), Vector3(x + 42.6, 39.08, 29.35), 0.44, WALNUT)
	for i in 4:
		var u := 57 + i * 6
		var h := 4.1 + i * 3.8
		furnish(Vector3(u, h / 2, 33), Vector3(0.25, h, 0.25), WALNUT)
		box(Vector3(u + 3, h, 34.5), Vector3(6.3, 0.25, 6), WALNUT)
		furnish(Vector3(u + 6, h / 2, 36.6), Vector3(0.25, h, 0.25), WALNUT)
		if i > 0:
			ball(Vector3(u + 2.9, h + 1.31, 34), Vector3(3.15, 2.5, 3.15), IRON)
	furnish(Vector3(79, 4.6, 34.8), Vector3(4.8, 9.2, 5), IRON, 0.25)
	box(Vector3(79, 6, 32.25), Vector3(3, 1.9, 0.1), Color("55616a"))
	tube(Vector3(79, 11.25, 34.8), 1.65, 4.1, Color("62a8b8"), 0.83)
	box(Vector3(68, 30.5, 4), Vector3(43, 1.4, 8), PLASTER)
	for i in 24:
		box(Vector3(46.8 + i * 1.8, 35, 8), Vector3(0.14, 8.6, 0.14), IRON)
	box(Vector3(68, 39.3, 8), Vector3(43, 0.29, 0.27), WALNUT)


func _dining() -> void:
	var top: float = measures.table_top
	for bench in [false, true]:
		var y: float = measures.bench_top if bench else top
		var z := 12.8 if bench else 20.5
		var width := 2.93 if bench else 7.8
		landing(Vector3(76.6, y - 0.22, z), Vector3(17.7, 0.44, width))
		furnish(Vector3(76.6, y - 0.22, z), Vector3(17.7, 0.44, width), TEAK, 0.12)
		contact(Vector3(76.6, 0, z), 11, width * 0.51, 6.0)
		for side in [-1, 1]:
			var foot: float = 76.6 + side * 6.5
			var spread := width * 0.41
			for s in [-1, 1]:
				var bottom := Vector3(foot, 0.12, z + spread * s)
				rail(
					bottom, Vector3(foot - side * 1.45, y - 0.36, z + spread * s * 0.56), 0.23, IRON
				)
				rail(bottom, Vector3(foot + side * 1.28, 1.32, z), 0.18, IRON)
			box(Vector3(foot, 0.12, z), Vector3(0.24, 0.24, spread * 2 + 0.17), IRON)
			solid(Vector3(foot + side * 0.48, 0.89, z), Vector3(1.93, 1.78, spread * 2))
	for x in [71.6, 81.6]:
		_chair(x, 26.55, 4.5)
	laptop(Vector3(79, top, 19))
	solid(Vector3(79, top + 1, 20.2), Vector3(3.1, 2, 0.55))
	solid(Vector3(74, top + 1.4, 18), Vector3(0.95, 2.8, 0.95))
	solid(Vector3(74, top + 0.62, 21.6), Vector3(2.65, 1.25, 2.65))
	tube(Vector3(74, top + 1.33, 18), 0.48, 2.66, JADE)
	tube(Vector3(74, top + 2.79, 18), 0.46, 0.31, IRON)
	tube(Vector3(74, top + 0.45, 21.6), 1.52, 0.84, WALNUT, 0.49)
	for i in 4:
		ball(
			Vector3(74 + cos(i * 1.6) * 0.73, top + 1, 21.6 + sin(i * 1.6) * 0.73),
			Vector3.ONE * 0.97,
			[GOLD, ORANGE, JADE, GOLD][i]
		)


func _chair(x: float, z: float, y: float) -> void:
	contact(Vector3(x, 0, z), 2.32, 2.25, 3.0)
	landing(Vector3(x, y, z), Vector3(4.3, 0.41, 3.86))
	furnish(Vector3(x, y, z), Vector3(4.3, 0.41, 3.86), WALNUT, 0.16)
	for i in [-1, 1]:
		for j in [-1, 1]:
			var at := Vector3(x + i * 1.91, 0, z + j * 1.74)
			contact(at, 0.34, 0.34, 0.85)
			rail(at, Vector3(x + i * 1.56, y, z + j * 1.54), 0.34, WALNUT)
			solid(at + Vector3.UP, Vector3(0.49, 2, 0.49))
		if y < 5:
			rail(
				Vector3(x + i * 1.55, y, z + 1.54),
				Vector3(x + i * 1.84, 8.12, z + 2.1),
				0.26,
				WALNUT
			)
	if y < 5:
		furnish(Vector3(x, 7.8, z + 2.12), Vector3(4.36, 1.24, 0.54), TEAK, 0.24)


func _kitchen() -> void:
	var island: float = measures.island_front
	var bar: float = measures.island_top
	var top: float = measures.counter_top
	var stone := Color("e4c69e")
	furnish(Vector3(island + 1.91, bar / 2, 27.65), Vector3(3.82, bar, 20.3), WALNUT)
	furnish(Vector3(island + 0.19, bar - 0.47, 27.65), Vector3(7.9, 0.94, 20.4), stone, 0.12)
	furnish(Vector3(island + 0.19, bar / 2, 17.8), Vector3(7.9, bar, 0.85), stone)
	for z in [22.7, 30.6]:
		_chair(97.5, z, 7.1)
	ball(Vector3(102, bar + 1.45, 21), Vector3(2, 3, 2), BRASS)
	for i in 7:
		var crown := Vector3(102 + 0.3 * cos(i), bar + 3.1, 21 + 0.3 * sin(i))
		ball(crown, Vector3(0.54, 1.72, 0.52), Color("74a345")).rotation.z = sin(i) * 0.53
	furnish(Vector3(120.5, top / 2, 34.8), Vector3(28, top, 6.2), stone)
	furnish(Vector3(131.6, top / 2, 24), Vector3(5.8, top, 16), stone)
	landing(Vector3(117, top / 2, 34.8), Vector3(21, top, 6.2))
	for i in 4:
		rounded(
			Vector3(109.6 + 5.4 * i, top / 2, 31.67), Vector3(5.25, top - 1.28, 0.27), WALNUT, 0.08
		)
		ball(Vector3(111.5 + 5.4 * i, top - 1.8, 31.38), Vector3.ONE * 0.26, BRASS)
		rounded(
			Vector3(128.68, top / 2, 18.25 + 4 * i), Vector3(0.25, top - 1.28, 3.84), WALNUT, 0.08
		)
	for y in [16.5, 20.1]:
		box(Vector3(115, y, 36.48), Vector3(16, 0.32, 2.85), WALNUT)
		for i in 5:
			vessel(
				Vector3(109 + i * 2.1, y + 0.16, 36.6),
				1.3 + i * 0.19,
				[IRON, SAND, JADE, SAND, IRON][i]
			)
	box(Vector3(125.8, 21.8, 36.3), Vector3(3.6, 12.6, 3.2), WALNUT)
	box(Vector3(125.8, 15.4, 35.1), Vector3(6.6, 0.7, 5.5), IRON)
	box(Vector3(125, top + 0.09, 34.6), Vector3(6.2, 0.18, 4.8), IRON)
	for z in [5, 15.8]:
		furnish(Vector3(131.7, 14.2, z), Vector3(5.6, 28.4, 0.55), PLASTER)
	furnish(Vector3(131.7, 8.2, 11.8), Vector3(6, 16.4, 6.6), IRON, 0.4)
	for p in [Vector2(5.48, 10.45), Vector2(13.73, 5.12)]:
		rounded(Vector3(128.75, p.x, 11.8), Vector3(0.48, p.y, 6.47), Color("8f9ea6"), 0.21)
	box(Vector3(131.7, 17.5, 10.5), Vector3(5.65, 0.55, 10.8), PLASTER)
	vessel(Vector3(131.7, 17.8, 10.5), 4, IRON)
	for i in 4:
		furnish(
			Vector3(131.6, 2.35 + i * 4.7, 2.83), Vector3(5.7, 4.64, 4.1), Color("48a9af"), 0.12
		)
		box(Vector3(128.69, 2.35 + i * 4.7, 1.7), Vector3(0.2, 1.31, 0.2), IRON)


func _courtyard() -> void:
	for i in 9:
		var plank := rounded(
			Vector3(-0.9 - i * 1.8, -0.35, 18), Vector3(40, 0.42, 1.72), TEAK, 0.065
		)
		plank.rotation.y = PI * 0.5
	box(Vector3(-8, -0.7, 18), Vector3(16, 0.24, 40), IRON)
	var pool := box(Vector3(-32, -0.54, 16), Vector3(32, 0.5, 29), Color("24c8cb"))
	var water := ShaderMaterial.new()
	water.shader = preload("res://pool.gdshader")
	pool.material_override = water
	for z in [0.8, 31]:
		box(Vector3(-32, -0.12, z), Vector3(32, 0.56, 1.35), SAND)
	box(Vector3(-16, -0.12, 16), Vector3(1, 0.56, 30), SAND)
	for z in [-0.7, 38.0]:
		box(Vector3(-24, 6, z), Vector3(48, 13, 0.5), PLASTER)
		box(Vector3(-24, 12.6, z), Vector3(48, 0.3, 0.86), SAND)
	box(Vector3(-48, 3.5, 18), Vector3(0.4, 8, 40), PLASTER)
	box(Vector3(-48, 7.6, 18), Vector3(0.75, 0.3, 40), SAND)
	for z in [0, 13, 27, 38]:
		box(Vector3(-49, 13, z), Vector3(0.75, 26, 0.75), WALNUT)
	for y in [21.0, 25.75]:
		box(Vector3(-49, y, 19), Vector3(0.8, 0.5, 39), WALNUT)
	for i in 24:
		var slat := box(Vector3(-49, 14.1, 0.3 + i * 0.52), Vector3(0.6, 13.1, 0.19), TEAK)
		slat.rotation.y = 0.45
	for i in 14:
		_plant(Vector3(-52, 6.5, 0.2 + i * 2.87), 4.1 + 2.7 * sin(i * 0.79))
	for i in 4:
		houseplant(Vector3(-53, 6, 5 + i * 8.3), 5.5 + i)
	box(Vector3(0, 16, -7.4), Vector3(0.42, 33, 14), PLASTER)
	box(Vector3(135, 16, -7), Vector3(0.45, 33, 14), PLASTER)
	for i in 6:
		_plant(Vector3(-43 + i * 5, 0, 35), 6.0 + cos(i) * 2)
	box(Vector3(-31, -0.22, 34.5), Vector3(34, 0.4, 6.35), Color("577642"))
	for i in 10:
		_plant(Vector3(-45 + i * 3, 0, 32.6), 3.2 + sin(i))
	box(Vector3(67, -0.42, -7), Vector3(135, 0.63, 14), SAND)
	box(Vector3(67, 4.55, -14), Vector3(135, 10.5, 0.5), PLASTER).cast_shadow = (
		GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	)
	for x in [5, 39, 68, 99, 127]:
		for i in 3:
			var stone := rounded(
				Vector3(x + sin(i * 5.0) * 0.54, 1.55 + i * 3.06, -13.05),
				Vector3(6.1 + sin(i), 3.16, 1.77),
				[Color("a79680"), Color("8d8373"), Color("c1af99")][i % 3],
				0.47
			)
			stone.rotation.z = 0.13 * cos(i * 2.0)
	box(Vector3(67, -0.07, -7.5), Vector3(135, 0.12, 6), Color("546834"))
	for i in 28:
		_plant(Vector3(3 + i * 4.8, 0, -5.6), 2.5 + cos(i))
	for i in 20:
		_plant(Vector3(4 + i * 6.7, 0, -7.4), 4.2 + 1.8 * sin(i * 1.75))
