extends RefCounted

# Step down quickly under load and wait for sustained headroom before stepping up.
const PIXELS := [2560000, 1880000, 1420000, 1080000]
var level := 0
var thermal := "unknown"
var _elapsed := 0.0
var _frames := 0
var _late := 0
var _good := 0


func scale_for(size: Vector2i) -> float:
	return minf(1.0, sqrt(float(PIXELS[level]) / maxi(1, size.x * size.y)))


func sample(dt: float, refresh: float) -> bool:
	if dt > 0.25:
		reset()
		return false
	_elapsed += dt
	_frames += 1
	if dt > 1.25 / refresh:
		_late += 1
	if _elapsed < 1.0:
		return false
	var inbox := OS.get_environment("SCANARENA_INBOX")
	var path := inbox.path_join("thermal")
	if not inbox.is_empty() and FileAccess.file_exists(path):
		thermal = FileAccess.get_file_as_string(path)
	var previous := level
	if thermal == "critical":
		level = PIXELS.size() - 1
	elif _late > _frames * 0.08 or _frames < refresh * _elapsed * 0.93:
		level = mini(level + 1, PIXELS.size() - 1)
		_good = 0
	elif _late <= 1 and thermal not in ["serious", "critical"]:
		_good += 1
		if _good >= 12:
			level = maxi(0, level - 1)
			_good = 0
	else:
		_good = 0
	if thermal == "serious":
		level = maxi(level, 2)
	_frames = 0
	_late = 0
	_elapsed = 0.0
	return previous != level


func reset() -> void:
	_frames = 0
	_late = 0
	_elapsed = 0.0
	_good = 0
