extends Node3D

const NAVY := Color("262c31")
const RUBBER := Color("111518")
const IVORY := Color("bfc0b7")
const HONEY := Color("ffae19")
const FOAM := Color("fc6728")
const CYAN := Color("6dfffc")
const LENGTH := 0.46
static var _shells := {}
static var _bursts := {}
var flash := MeshInstance3D.new()
var body := MeshInstance3D.new()
var _surface: SurfaceTool
var _energy: Color
var _glow := OmniLight3D.new()


func _init(team: Color, heavy: bool, handheld := false) -> void:
	var key := Vector2i(team.to_rgba32(), int(heavy))
	if not _shells.has(key):
		_build(team, heavy)
		_shells[key] = body.mesh
	body.mesh = _shells[key]
	add_child(body)
	if handheld:
		body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tint := HONEY if heavy else CYAN
	if not _bursts.has(tint):
		_blast(tint)
	flash.mesh = _bursts[tint]
	flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flash.position.z = -LENGTH
	flash.visible = false
	_glow.light_color = tint
	_glow.omni_range = 4.8
	_glow.omni_attenuation = 1.3
	_glow.light_specular = 0.38
	_glow.position.z = -0.52
	_glow.visible = false
	add_child(_glow)
	add_child(flash)


func recoil(kick: float) -> void:
	body.position.z = kick * 0.042
	flash.visible = kick > 0.42
	_glow.visible = flash.visible
	_glow.light_energy = kick * 1.12
	flash.position.z = body.position.z - LENGTH - 0.035
	flash.rotation.z = 0.68 * kick
	flash.scale = Vector3.ONE * (0.05 + 0.16 * kick)


func _blast(tint: Color) -> void:
	var material := ShaderMaterial.new()
	material.shader = preload("res://art/muzzle.gdshader")
	material.set_shader_parameter("vapor", preload("res://art/vapor.png"))
	material.set_shader_parameter("tint", tint)
	var flash_card := QuadMesh.new()
	flash_card.size = Vector2(3.1, 3.1)
	flash_card.material = material
	_bursts[tint] = flash_card


func _build(team: Color, heavy: bool) -> void:
	_surface = SurfaceTool.new()
	_surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	_energy = HONEY if heavy else CYAN
	var energy := _energy
	var shell := FOAM if heavy else team
	_block(Vector3(0, -0.101, 0.032), Vector3(0.087, 0.228, 0.098), NAVY, 0.018, -0.23)
	_block(Vector3(0, -0.065, -0.132), Vector3(0.113, 0.115, 0.096), RUBBER)
	_block(Vector3(0, 0, -0.051), Vector3(0.17, 0.165, 0.357), RUBBER, 0.032)
	_block(Vector3(0, 0.008, -0.058), Vector3(0.184, 0.15, 0.32), IVORY, 0.035)
	_block(Vector3(0, 0.021, 0.054), Vector3(0.192, 0.157, 0.136), shell, 0.031)
	_block(Vector3(0, 0.008, 0.121), Vector3(0.135, 0.107, 0.031), NAVY)
	for i in 3:
		_block(Vector3(0.032 * (i - 1), 0.012, 0.139), Vector3(0.02, 0.041, 0.01), energy)
	_block(Vector3(0, 0.088, -0.052), Vector3(0.084, 0.042, 0.233), NAVY)
	_block(Vector3(0, 0.11, -0.052), Vector3(0.027, 0.006, 0.168), energy)
	for side: int in [-1, 1]:
		_block(Vector3(side * 0.046, 0.11, 0.054), Vector3(0.028, 0.063, 0.038), RUBBER)
		_block(Vector3(side * 0.046, 0.121, 0.075), Vector3(0.012, 0.014, 0.006), energy)
		var flank := side * 0.094
		_block(Vector3(flank, 0, -0.087), Vector3(0.013, 0.063, 0.152), NAVY)
		for i in 3:
			_block(
				Vector3(side * 0.102, 0, -0.045 - 0.041 * i),
				Vector3(0.008, 0.044, 0.02),
				energy,
				0.002,
				-0.31
			)
	_barrel(-0.206, 0.098, 0.053, NAVY)
	_barrel(-0.24, 0.09, 0.029, energy)
	_barrel(-0.317, 0.108 if heavy else 0.08, 0.132, shell)
	if heavy:
		_block(Vector3(0, 0.124, -0.05), Vector3(0.078, 0.05, 0.115), RUBBER)
		_barrel(-0.068, 0.052, 0.24, NAVY, 0.17)
		for z in [0.046, -0.183]:
			_barrel(z, 0.063, 0.063, shell, 0.17)
		_barrel(0.075, 0.048, 0.012, RUBBER, 0.17)
		_barrel(0.081, 0.037, 0.008, Color("2672a6"), 0.17)
		_block(Vector3(0, 0.17, 0.086), Vector3(0.014, 0.014, 0.005), energy)
		for i in 8:
			var a := i * TAU / 8
			var pos := Vector3(cos(a) * 0.098, sin(a) * 0.098, -0.318)
			_block(pos, Vector3(0.044, 0.044, 0.096), NAVY)
	else:
		for i in 2:
			_barrel(-0.278 - 0.05 * i, 0.087, 0.022, IVORY)
	_barrel(-0.391, 0.112 if heavy else 0.085, 0.05, NAVY)
	_barrel(-0.425, 0.103 if heavy else 0.074, 0.053, HONEY if heavy else FOAM)
	_barrel(-0.453, 0.073 if heavy else 0.05, 0.012, RUBBER)
	_barrel(-0.46, 0.044 if heavy else 0.032, 0.006, energy)
	var paint := ShaderMaterial.new()
	paint.shader = preload("res://art/enamel.gdshader")
	paint.set_shader_parameter("surface_detail", preload("res://art/surfaces/lime_relief.jpg"))
	_surface.set_material(paint)

	_surface.index()
	body.mesh = _surface.commit()
	_surface = null


func _barrel(z: float, radius: float, depth: float, color: Color, y := 0.0) -> void:
	var tube := CylinderMesh.new()
	tube.radial_segments = 16
	tube.top_radius = radius
	tube.bottom_radius = radius
	tube.height = depth
	var arrays := tube.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	for i in arrays[Mesh.ARRAY_INDEX]:
		_vertex(vertices[i], normals[i], Vector3(0, y, z), color, PI / 2)


func _block(at: Vector3, size: Vector3, color: Color, radius := 0.008, angle := 0.0) -> void:
	var half := size * 0.5
	radius = minf(radius, half[half.min_axis_index()] * 0.93)
	var box := BoxMesh.new()
	box.size = Vector3.ONE
	box.subdivide_width = 2
	box.subdivide_height = 2
	box.subdivide_depth = 2
	var arrays := box.get_mesh_arrays()
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	for i in arrays[Mesh.ARRAY_INDEX]:
		var p := vertices[i]
		var normal := (p.sign() * (p.abs() * 3.0).floor()).normalized()
		var core := p.sign() * (half - Vector3.ONE * radius)
		_vertex(core + normal * radius, normal, at, color, angle)


func _vertex(p: Vector3, normal: Vector3, at: Vector3, color: Color, angle: float) -> void:
	_surface.set_normal(normal.rotated(Vector3.RIGHT, angle))
	var finish := 0.33
	if color == NAVY or color == IVORY:
		finish = 0.66
	elif color == RUBBER:
		finish = 0.0
	elif color == _energy:
		finish = 1.0
	_surface.set_color(Color(color, finish))
	_surface.add_vertex(at + p.rotated(Vector3.RIGHT, angle))
