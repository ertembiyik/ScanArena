extends RefCounted

const PULSE := preload("res://audio/pulse.wav")
const COMET := preload("res://audio/comet.wav")
const CLINK := preload("res://audio/clink.wav")
const BLAST := preload("res://audio/blast.wav")
const THROW := preload("res://audio/throw.wav")
const RELOAD := preload("res://audio/reload.wav")
const HIT := preload("res://audio/hit.wav")
const SCORE := preload("res://audio/score.wav")
const LAND := preload("res://audio/land.wav")
const JUMP := preload("res://audio/jump.wav")
const STEP := preload("res://audio/step.wav")
const STEP_ALT := preload("res://audio/step_alt.wav")
const SOFT := preload("res://audio/soft.wav")
const CLAIM := {
	"health": preload("res://audio/health.wav"),
	"grenade": preload("res://audio/grenade.wav"),
	"ammo": preload("res://audio/ammo.wav"),
}


static func local(parent: Node, clip: AudioStream, db: float, rate := 1.0) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var voice := AudioStreamPlayer.new()
	parent.add_child(voice)
	voice.stream = clip
	voice.pitch_scale = rate
	voice.volume_db = db
	voice.finished.connect(voice.queue_free)
	voice.play()


static func at(
	parent: Node3D, clip: AudioStream, point: Vector3, db: float, rate := 1.0, reach := 38.0
) -> void:
	if DisplayServer.get_name() == "headless":
		return
	var voice := AudioStreamPlayer3D.new()
	parent.add_child(voice)
	voice.global_position = point
	voice.stream = clip
	voice.pitch_scale = rate
	voice.unit_size = reach * 0.19
	voice.max_distance = reach
	voice.volume_db = db
	voice.max_db = db
	voice.finished.connect(voice.queue_free)
	voice.play()
