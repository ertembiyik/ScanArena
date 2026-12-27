extends Node3D

const NAVY := Color("173452")
const MILK := Color("fff2d6")
const BLUE := Color("00adf1")
const ORANGE := Color("ff542b")
const GOLD := Color("ffba27")
const JADE := Color("16ba9e")
var paints := {}


func paint(color: Color) -> StandardMaterial3D:
	if not paints.has(color):
		var mat := StandardMaterial3D.new()
		mat.albedo_color = color
		mat.roughness = 0.67
		paints[color] = mat
	return paints[color]


func piece(mesh: PrimitiveMesh, pos: Vector3, color: Color) -> MeshInstance3D:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.material_override = paint(color)
	add_child(item)
	item.position = pos
	return item


func box(pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	return piece(mesh, pos, color)


func ball(pos: Vector3, size: Vector3, color: Color) -> MeshInstance3D:
	var mesh := SphereMesh.new()
	mesh.radial_segments = 20
	mesh.rings = 10
	var item := piece(mesh, pos, color)
	item.scale = size
	return item


func tube(pos: Vector3, radius: float, height: float, color: Color, taper := 1.0) -> MeshInstance3D:
	var mesh := CylinderMesh.new()
	mesh.rings = 0
	mesh.top_radius = radius
	mesh.bottom_radius = radius * taper
	mesh.height = height
	mesh.radial_segments = 24
	return piece(mesh, pos, color)
