extends RefCounted

const Mix := preload("res://mix.gd")
var _left := [true, false, true, false]
var _travel := [0.0, 0.0, 0.0, 0.0]


func reset() -> void:
	_travel.fill(0.0)


func reset_runner(slot: int) -> void:
	_travel[slot] = 0.0


func walk(who, listener, bus: Node3D) -> void:
	if not who.is_on_floor() or listener.charge == 0:
		return
	var slot: int = who.slot
	_travel[slot] += who.get_position_delta().slide(Vector3.UP).length()
	var step := 1.67 if slot == 0 else 1.16
	if _travel[slot] < step:
		return
	_travel[slot] -= step
	if who.position.distance_squared_to(listener.position) > 225:
		return
	var soft: bool = who.arena.soft_at(who.position)
	_left[slot] = not _left[slot]
	var step_sound := Mix.STEP if _left[slot] else Mix.STEP_ALT
	var level := -18 if who.team else -23
	if slot != 0 and not listener.sees(who):
		level -= 9
	var pitch := 1.0 + 0.075 * sin(who.stride * 12.0)
	Mix.at(
		bus, Mix.SOFT if soft else step_sound, who.position + Vector3.UP * 0.15, level, pitch, 16
	)
