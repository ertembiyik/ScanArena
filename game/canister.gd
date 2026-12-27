extends Node3D

const Tools := preload("res://toys.gd")
const CASE := Color("252933")
const STEEL := Color("969493")
const SIGNAL := Color("fa367a")
var parts := Tools.new()
var band := StandardMaterial3D.new()


func _init() -> void:
	add_child(parts)
	parts.paint(CASE).metallic = 0.52
	parts.paint(CASE).roughness = 0.34
	parts.paint(STEEL).metallic = 0.8
	parts.paint(STEEL).roughness = 0.23
	band.albedo_color = SIGNAL
	band.emission_enabled = true
	band.emission = SIGNAL
	band.emission_energy_multiplier = 1.2
	parts.tube(Vector3.ZERO, 0.166, 0.29, CASE)
	parts.tube(Vector3.ZERO, 0.17, 0.048, SIGNAL).material_override = band
	for side in [-1, 1]:
		parts.tube(Vector3.UP * 0.125 * side, 0.175, 0.017, STEEL)
		for i in 10:
			var angle := TAU * i / 10
			var point := Vector3(0, 0.076 * side, 0.165).rotated(Vector3.UP, angle)
			parts.box(point, Vector3(0.078, 0.072, 0.027), CASE).rotation.y = angle
	parts.tube(Vector3.UP * 0.162, 0.111, 0.063, STEEL, 1.42)
	parts.box(Vector3(0.04, 0.212, 0), Vector3(0.225, 0.032, 0.084), CASE)
	parts.box(Vector3(0.178, 0.122, 0), Vector3(0.032, 0.197, 0.084), CASE).rotation.z = 0.37
	var ring := TorusMesh.new()
	ring.inner_radius = 0.055
	ring.outer_radius = 0.069
	ring.rings = 20
	ring.ring_segments = 6
	parts.piece(ring, Vector3(-0.12, 0.203, 0), STEEL).rotation.x = PI / 2
