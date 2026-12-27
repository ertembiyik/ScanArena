extends Node3D

enum Phase { TITLE, MAPS, CAPTURING, IMPORTING, REVIEW, ENTRY, PLAY, PAUSED, RESULT }
const DropIn := preload("res://drop_in.gd")
const Review := preload("res://review.gd")
const Maps := preload("res://maps.gd")
const Home := preload("res://home.gd")
const Survey := preload("res://survey.gd")
const Villa := preload("res://villa.gd")
const Lanes := preload("res://lanes.gd")
const Pickups := preload("res://pickups.gd")
const Runner := preload("res://runner.gd")
const Mix := preload("res://mix.gd")
const HUD := preload("res://hud.gd")
const Gauntlet := preload("res://gauntlet.gd")
const COLORS := [Color("009eff"), Color("ff5322")]
const Interior := preload("res://interior.gd")
const GOAL := 10
const LENGTH := 90.0
const CHAIN_TIME := 6.0
var phase := Phase.TITLE
var arena: Interior = Villa.new()
var camera := Camera3D.new()
var glove := Gauntlet.new()
var hud := HUD.new()
var runners: Array[Runner] = []
var points := [0, 0]
var remaining := LENGTH
var feedback := 0.0
var blink := 0.0
var damage_from := Vector3.ZERO
var heal_flash := 0.0
var chain := 0
var chain_left := 0.0
var notice := ""
var notice_left := 0.0
var stick_id := -1
var look_id := -1
var origin := Vector2.ZERO
var stick := Vector2.ZERO
var arcade := preload("res://arcade.gd").new()
var exploring: bool:
	get:
		return runners.size() == 1
var spring_offset := 0.0
var spring_velocity := 0.0
var mobile := OS.has_feature("ios")
var maps := Maps.new()
var review: Review
var entry: DropIn
var first_match := true
var steps := preload("res://footsteps.gd").new()
var look_start := Vector2.ZERO
var dragging := false
var scan_status := ""
var scan_thread := Thread.new()
var _eye := Runner.EYE
var _eye_step := Vector3.ZERO
var _budget := preload("res://frame_budget.gd").new()
var _refresh := 60.0


func _ready() -> void:
	if mobile:
		_refresh = clampf(DisplayServer.screen_get_refresh_rate(), 60.0, 120.0)
		_apply_budget()
	add_child(arena)
	add_child(arcade)
	_roster(false)
	runners[0].add_child(camera)
	camera.position = Runner.EYE
	camera.near = 0.035
	camera.fov = 72
	camera.add_child(glove)
	var layer := CanvasLayer.new()
	add_child(layer)
	layer.add_child(hud)
	hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	hud.game = self
	_change(Phase.TITLE)
	if mobile:
		var previous := maps.previous()
		if previous != "":
			import_scan(maps.folder.path_join(previous))
		return
	get_window().files_dropped.connect(_dropped)
	var args := OS.get_cmdline_user_args()
	var index := args.find("--scan")
	if index >= 0 and index + 1 < args.size():
		import_scan.call_deferred(args[index + 1])


func _roster(solo: bool) -> void:
	var count := 1 if solo else 4
	while runners.size() > count:
		runners.pop_back().free()
	for i in range(runners.size(), count):
		var runner := Runner.new()
		add_child(runner)
		runner.arena = arena
		runner.setup(i, COLORS[i / 2])
		if i == 0:
			runner.bounced.connect(_bounce)
			runner.landed.connect(_land)
			runner.leapt.connect(_jump)
		runner.spawn(arena.starts[i])
		runners.append(runner)


func _dropped(files: PackedStringArray) -> void:
	if phase == Phase.TITLE and files.size() == 1:
		import_scan(files[0])


func _choose_scan() -> void:
	var dialog := FileDialog.new()
	dialog.access = FileDialog.ACCESS_FILESYSTEM
	dialog.file_mode = FileDialog.FILE_MODE_OPEN_DIR
	dialog.title = "Choose a scan folder containing mesh.bin"
	dialog.use_native_dialog = true
	dialog.dir_selected.connect(import_scan)
	dialog.dir_selected.connect(func(_path): dialog.queue_free())
	dialog.canceled.connect(dialog.queue_free)
	add_child(dialog)
	dialog.popup_centered_ratio(0.7)


func _new_scan() -> void:
	_change(Phase.CAPTURING)
	scan_status = await maps.capture(get_tree())
	if maps.staging.is_empty():
		_change(Phase.TITLE)
	else:
		import_scan(maps.staging, true)


func import_scan(path: String, play_after := false) -> void:
	if phase not in [Phase.TITLE, Phase.CAPTURING, Phase.MAPS]:
		return
	if path.get_file() == "mesh.bin":
		path = path.get_base_dir()
	scan_status = ""
	_change(Phase.IMPORTING)
	if mobile:
		await maps.analyze(get_tree(), path)
	var survey := Survey.new()
	var result := scan_thread.start(
		func():
			var message := survey.load_scan(path)
			_finish_scan.call_deferred(survey, message, path.get_file(), play_after)
	)
	if result != OK:
		maps.discard_capture()
		scan_status = "Could not start scan import"
		_change(Phase.TITLE)


func _exit_tree() -> void:
	get_viewport().disable_3d = false
	if mobile:
		get_viewport().use_occlusion_culling = false
	if review:
		arena.free()
	if scan_thread.is_started():
		scan_thread.wait_to_finish()


func _finish_scan(survey: Survey, message: String, id: String, play_after: bool) -> void:
	scan_thread.wait_to_finish()
	if mobile and play_after:
		remove_child(arena)
		for runner in runners:
			runner.hide()
		if not message.is_empty() and message.contains("mesh.bin"):
			message = "Look down and scan more floor"
		review = Review.new(Home.new(survey) if message.is_empty() else null, id, message)
		add_child(review)
		_change(Phase.REVIEW)
		return
	if not message.is_empty():
		maps.discard_capture()
		scan_status = (
			"Scan more of the room and floor"
			if mobile and message.contains("mesh.bin")
			else message
		)
		_change(Phase.TITLE)
		return
	_switch_room(Home.new(survey), id, play_after)


func _leave_review(keep := false) -> void:
	if review.room:
		if keep:
			review.room.cutaway(false)
			remove_child(review.room)
		else:
			review.room.free()
	review.free()
	review = null
	add_child(arena)
	camera.make_current()
	for runner in runners:
		runner.show()


func _back() -> void:
	var draft := not maps.staging.is_empty()
	if draft and not review.confirming_discard:
		review.confirming_discard = true
		hud.queue_redraw()
		return
	_leave_review()
	maps.discard_capture()
	_change(Phase.TITLE if draft else Phase.MAPS)


func _review_input(pos: Vector2) -> void:
	var draft := not maps.staging.is_empty()
	if review.confirming_discard:
		if hud.discard_rect().has_point(pos):
			_back()
		else:
			review.confirming_discard = false
			hud.queue_redraw()
	elif hud.back_rect().has_point(pos):
		_back()
	elif (
		(hud.confirm_rect().has_point(pos) or hud.explore_rect().has_point(pos))
		and review.problem.is_empty()
	):
		var solo: bool = hud.explore_rect().has_point(pos)
		var id := review.id
		if draft:
			id = maps.save_capture()
			if id.is_empty():
				scan_status = "Could not save map. Check free space."
				hud.queue_redraw()
				return
		var next := review.room
		_leave_review(true)
		_switch_room(next, id, true, solo)
	elif draft and hud.more_rect().has_point(pos):
		var aim := review.aim()
		_leave_review()
		_change(Phase.CAPTURING)
		scan_status = await maps.resume_capture(get_tree(), aim)
		if not scan_status.is_empty() or maps.staging.is_empty():
			maps.discard_capture()
			_change(Phase.TITLE)
		else:
			import_scan(maps.staging, true)
	elif draft:
		review.select(pos)
		hud.queue_redraw()


func _switch_room(next: Interior, id := "", play_after := false, solo := false) -> void:
	remove_child(arena)
	add_child(next)
	scan_status = ""
	if next.starts.size() != 4:
		scan_status = "Scan a larger connected floor"
	if not scan_status.is_empty():
		maps.discard_capture()
		next.free()
		add_child(arena)
	else:
		arena.free()
		arena = next
		for runner in runners:
			runner.arena = arena
			runner.spawn(arena.starts[runner.slot])
		if mobile and not maps.choose(id):
			scan_status = "Could not remember map selection"
		print("Map loaded ", arena.extent, " routes ", arena.routes.paths.size())
		if play_after and scan_status == "":
			start(solo, true)
			return
	_change(Phase.TITLE)


func _jump(soft: bool) -> void:
	spring_velocity = -1.3
	Mix.local(arcade, Mix.JUMP, -17, 1.32 if soft else 1.12)


func _land(speed: float, soft: bool) -> void:
	var weight := clampf(speed / 14, 0.32, 1.0)
	if soft and exploring and notice == "BOUNCE!":
		notice = "Jump as you land for a boost!"
		notice_left = 2.1
	spring_velocity = -weight * (8.0 if soft else 4.4)
	Mix.local(arcade, Mix.SOFT if soft else Mix.LAND, lerpf(-20, -11, weight), 0.95)
	if OS.has_feature("ios"):
		Input.vibrate_handheld(33 if soft else 16, weight * (0.34 if soft else 0.58))


func _bounce() -> void:
	spring_velocity = -6.0
	Mix.local(arcade, Mix.JUMP, -12, 0.82)
	if OS.has_feature("ios"):
		Input.vibrate_handheld(32, 0.62)
	notice = "BOUNCE!"
	notice_left = 0.62


func _change(next: Phase) -> void:
	if phase == Phase.ENTRY:
		camera.make_current()
		entry.finish()
		entry = null
	hud.visible = next != Phase.ENTRY
	phase = next
	hud.title_visible(next in [Phase.TITLE, Phase.IMPORTING, Phase.CAPTURING])
	arcade.reset_input()
	arcade.visible = next in [Phase.PLAY, Phase.PAUSED, Phase.RESULT] and not exploring
	glove.visible = arcade.visible and runners[0].charge > 0
	arena.visible = next in [Phase.ENTRY, Phase.PLAY, Phase.PAUSED, Phase.RESULT]
	get_viewport().disable_3d = not arena.visible and next != Phase.REVIEW
	if mobile:
		_budget.reset()
		get_viewport().use_occlusion_culling = (
			arena is Home and arena.visible and next != Phase.ENTRY
		)
		_apply_budget()
	if arena.reflections:
		arena.reflections.set_process(arena.visible and next != Phase.PAUSED)
	if next == Phase.TITLE:
		arcade.reset()
		if arena.pickups:
			arena.pickups.enable(false)
	stick = Vector2.ZERO
	stick_id = -1
	look_id = -1
	Input.mouse_mode = (
		Input.MOUSE_MODE_CAPTURED
		if next == Phase.PLAY and not DisplayServer.is_touchscreen_available()
		else Input.MOUSE_MODE_VISIBLE
	)
	hud.queue_redraw()


func start(solo := false, reveal := false) -> void:
	_roster(solo)
	steps.reset()
	arcade.reset()
	if not solo and not arena.pickups:
		arena.pickups = Pickups.new()
		arena.add_child(arena.pickups)
		arena.pickups.install(arena)
	if arena.pickups:
		arena.pickups.enable(not solo)
	for i in runners.size():
		runners[i].spawn(arena.starts[i])
		if i == 0:
			runners[i].cooldown = 0
		var enemy: Vector3 = arena.starts[(i + 2) % 4]
		var facing: Vector3 = enemy - arena.starts[i]
		runners[i].rotation.y = atan2(-facing.x, -facing.z)
		if arena is Home:
			runners[i].rotation.y = Lanes.facing(arena, arena.starts[i], enemy)
	points = [0, 0]
	chain = 0
	chain_left = 0
	remaining = LENGTH
	feedback = 0
	blink = 0
	heal_flash = 0
	_settle()
	camera.rotation.x = 0.085 if arena is Home else 0.0
	glove.pose(0, 0, 0, arcade.TINT[arcade.ammo])
	notice = "EXPLORE   /   NO BOTS" if solo else ""
	notice_left = 2.5
	if solo and arena is Home:
		_explore_entry()
	if reveal and arena is Home and not solo:
		_change(Phase.ENTRY)
		entry = DropIn.new(arena, camera)
		add_child(entry)
		Mix.local(arcade, Mix.JUMP, -12, 0.82)
	else:
		_begin()


func _begin() -> void:
	if mobile and not exploring and first_match:
		notice = "Left to move    •    Right to aim"
		notice_left = 2.4
		first_match = false
	_change(Phase.PLAY)
	Mix.local(arcade, Mix.CLINK, -16, 1.3)


func _explore_entry() -> void:
	var best := 0.0
	var player := runners[0]
	for path in arena.routes.paths:
		if path.steps:
			continue
		var forward: Vector3 = path.dir
		for distance in [5.0, 3.5, 2.0, 1.25]:
			var pos: Vector3 = path.start - forward * distance
			var corridor := AABB(pos, Vector3.ZERO).expand(path.start).grow(0.5)
			corridor.size.y = 2.25
			if arena.obstacles.any(func(box: AABB): return box.intersects(corridor)):
				continue
			if not arena.routes.pad_at(pos).is_empty():
				continue
			var score: float = distance + (6 if arena.soft_at(path.end) else 0)
			if score > best:
				best = score
				player.spawn(pos)
				player.rotation.y = atan2(-forward.x, -forward.z)
				camera.rotation.x = -0.13
				notice = "Walk onto the glowing pad"
			break


func _return_position(who: Runner) -> Vector3:
	var best := -INF
	var spawn: Vector3 = arena.starts[who.slot]
	for pos: Vector3 in arena.returns[who.team]:
		var score := 32.0
		var exposed := false
		for other in runners:
			if other.charge <= 0:
				continue
			var distance := other.position.distance_to(pos)
			if distance < 2:
				score = minf(score, -100.0 + distance)
			elif other.team != who.team:
				if (
					distance < arcade.REACH.max()
					and other.clear_path(other.position + Runner.EYE, pos + Runner.EYE)
				):
					exposed = true
				score = minf(score, distance)
		if exposed:
			score -= 35
		if pos.distance_to(who.position) < 7:
			score -= 8
		if arena is Home:
			score -= 0.45 * absf(pos.distance_to(arena.rally) - 19)
		if score > best:
			best = score
			spawn = pos
	return spawn


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and phase in [Phase.ENTRY, Phase.PLAY]:
		_change(Phase.PAUSED)


func _map_input(pos: Vector2) -> void:
	if hud.new_scan_rect().has_point(pos):
		_new_scan()
	elif phase == Phase.TITLE:
		if hud.maps_rect().has_point(pos):
			maps.refresh()
			_change(Phase.MAPS)
		elif hud.action_rect().has_point(pos):
			start(false, true)
	elif hud.back_rect().has_point(pos):
		_change(Phase.TITLE)
	else:
		for step in [-1, 1]:
			var page: int = maps.page + step
			if page >= 0 and page * 3 < maps.entries.size() and hud.page_rect(step).has_point(pos):
				maps.show_page(page)
				hud.queue_redraw()
				return
		for i in maps.covers.size():
			if hud.card_rect(i).has_point(pos):
				var id := maps.entries[maps.page * 3 + i]
				if id.is_empty() and id == maps.selected:
					start()
				elif id.is_empty():
					_switch_room(Villa.new(), "", true)
				else:
					import_scan(maps.folder.path_join(id), true)
				return


func _input(event: InputEvent) -> void:
	if phase in [Phase.ENTRY, Phase.REVIEW, Phase.CAPTURING, Phase.IMPORTING]:
		_scan_input(event)
	else:
		_game_input(event)


func _scan_input(event: InputEvent) -> void:
	if phase == Phase.ENTRY:
		if (
			(
				event is InputEventScreenTouch
				or event is InputEventMouseButton
				or event is InputEventKey
			)
			and event.pressed
		):
			_begin()
		return
	if phase == Phase.REVIEW:
		if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
			_review_input(event.position)
		elif event is InputEventKey and event.pressed and event.keycode == KEY_ESCAPE:
			review.confirming_discard = false
			_back()
		return


func _game_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			if phase == Phase.PLAY:
				_change(Phase.PAUSED)
			elif phase == Phase.PAUSED:
				_change(Phase.PLAY)
			else:
				_change(Phase.TITLE)
		elif event.keycode == KEY_E and phase == Phase.TITLE:
			start(true)
		elif phase == Phase.PLAY and not exploring and event.keycode in [KEY_G, KEY_Q, KEY_F]:
			_action(event.keycode)
		elif event.keycode == KEY_SPACE and phase == Phase.PLAY:
			runners[0].jump()
		elif event.keycode == KEY_ENTER and phase != Phase.PLAY:
			_primary()
		return
	if phase != Phase.PLAY:
		if (event is InputEventScreenTouch or event is InputEventMouseButton) and event.pressed:
			if phase == Phase.TITLE and hud.explore_rect().has_point(event.position):
				start(true)
			elif mobile and phase in [Phase.TITLE, Phase.MAPS]:
				_map_input(event.position)
			elif phase == Phase.TITLE and hud.scan_rect().has_point(event.position):
				if arena is Home:
					_switch_room(Villa.new())
				else:
					_choose_scan()
			elif (
				phase == Phase.PAUSED
				and not exploring
				and hud.mode_rect().has_point(event.position)
			):
				_action(KEY_F)
				hud.queue_redraw()
			elif hud.action_rect().has_point(event.position):
				_primary()
			elif phase != Phase.TITLE and hud.home_rect().has_point(event.position):
				_change(Phase.TITLE)
		return
	if runners[0].charge <= 0:
		if (
			event is InputEventScreenTouch
			and event.pressed
			and hud.pause_rect().has_point(event.position)
		):
			_change(Phase.PAUSED)
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		_look(event.relative * 0.0024)
	elif (
		event is InputEventMouseButton and not exploring and event.button_index == MOUSE_BUTTON_LEFT
	):
		arcade.trigger = -2 if event.pressed else -1
		if event.pressed:
			arcade.tap = 0.13
	elif event is InputEventScreenTouch:
		if event.pressed:
			if hud.pause_rect().has_point(event.position):
				_change(Phase.PAUSED)
			elif hud.jump_rect().has_point(event.position):
				runners[0].jump()
			elif not exploring and hud.fire_rect().has_point(event.position):
				if arcade.trigger == -1 and runners[0].charge > 0:
					arcade.trigger = event.index
					arcade.tap = 0.13
			elif not exploring and hud.grenade_rect().has_point(event.position):
				_action(KEY_G)
			elif not exploring and hud.ammo_rect().has_point(event.position):
				_action(KEY_Q)
			elif event.position.x < hud.size.x * 0.5 and stick_id < 0:
				stick_id = event.index
				origin = event.position
			elif event.position.x >= hud.size.x * 0.5 and look_id < 0:
				look_id = event.index
				look_start = event.position
				dragging = false
		elif event.index == arcade.trigger:
			arcade.trigger = -1
			if event.canceled:
				arcade.tap = 0
		elif event.index == stick_id:
			stick_id = -1
			stick = Vector2.ZERO
		elif event.index == look_id:
			look_id = -1
			if not event.canceled and not dragging and event.position.distance_to(look_start) < 9:
				camera.rotation.x = 0
	elif event is InputEventScreenDrag:
		if event.index == stick_id:
			var travel: Vector2 = event.position - origin
			origin += travel - travel.limit_length(86.0)
			var magnitude := clampf((travel.length() - 7.0) / 64.0, 0, 1)
			stick = travel.normalized() * magnitude
		elif event.index == look_id or event.index == arcade.trigger:
			if (
				event.index == look_id
				and not dragging
				and event.position.distance_to(look_start) < 5
			):
				return
			if event.index == look_id:
				dragging = true
			var gain := lerpf(0.72, 1.12, smoothstep(90.0, 790.0, event.velocity.length()))
			var delta: Vector2 = event.relative * Vector2(0.0056, 0.0035)
			_look(delta * gain * (0.72 if arcade.locked else 1.0))
			camera.rotation.x = clampf(camera.rotation.x, -0.94, 0.94)


func _action(key: Key) -> void:
	match key:
		KEY_Q:
			arcade.ammo = 1 - arcade.ammo
			Mix.local(arcade, Mix.RELOAD, -13, 1.45)
		KEY_F:
			arcade.automatic = not arcade.automatic
			Mix.local(arcade, Mix.HIT, -16)
		KEY_G:
			arcade.lob = true


func _primary() -> void:
	if phase == Phase.PAUSED:
		_change(Phase.PLAY)
	else:
		start(false, phase == Phase.TITLE)


func _look(delta: Vector2) -> void:
	runners[0].rotation.y -= delta.x
	glove.sway = (glove.sway + delta * 0.35).limit_length(0.12)
	camera.rotation.x = clampf(camera.rotation.x - delta.y, -1.15, 1.15)


func _apply_budget() -> void:
	var window := get_window()
	window.scaling_3d_scale = _budget.scale_for(window.size)
	if arena.reflections:
		arena.reflections.interval = 1 if _budget.level == 0 else 2 if _budget.level == 1 else 3


func _process(dt: float) -> void:
	if mobile and phase == Phase.PLAY:
		_refresh = maxf(_refresh, minf(120.0, Engine.get_frames_per_second()))
		if _budget.sample(dt, _refresh):
			_apply_budget()
	if mobile and phase == Phase.PLAY and runners[0].charge > 0 and not _eye_step.is_zero_approx():
		var fraction := Engine.get_physics_interpolation_fraction()
		camera.position = _eye - (runners[0].global_basis.inverse() * _eye_step) * (1.0 - fraction)


func _physics_process(dt: float) -> void:
	if phase == Phase.ENTRY:
		if entry.advance(dt):
			_begin()
		return
	if phase == Phase.RESULT:
		arcade.advance_effects(dt)
		for who in runners:
			if who.charge == 0:
				who.sink(dt)
	if phase != Phase.PLAY:
		return
	# Interpolate translation for display only. Aim and shots use the simulation pose.
	if mobile and not _eye_step.is_zero_approx():
		camera.position = _eye
		_eye_step = Vector3.ZERO
	chain_left -= dt
	if not exploring:
		remaining = maxf(0, remaining - dt)
		arcade.step(self, dt)
		_separate_runners()
	heal_flash = maxf(0.0, heal_flash - dt)
	notice_left -= dt
	feedback = maxf(0, feedback - dt)
	blink = maxf(0, blink - dt)
	for who in runners:
		if points.max() >= GOAL:
			break
		if who.charge == 0:
			who.return_in -= dt
			who.sink(dt)
			if who.slot == 0:
				_drop_view(dt)
			if who.return_in <= 0:
				who.spawn(_return_position(who))
				steps.reset_runner(who.slot)
				var opposite: Vector3 = (
					arena.rally if arena is Home else arena.starts[2 if who.team == 0 else 0]
				)
				who.rotation.y = Lanes.facing(arena, who.position, opposite)
				if who.slot == 0:
					_settle()
					glove.show()
					stick = Vector2.ZERO
					stick_id = -1
					arcade.reset_input()
					arcade.rounds = arcade.CAPACITY.duplicate()
					arcade.refill = [0.0, 0.0]
					who.cooldown = 0
					notice = "BACK IN PLAY"
					notice_left = 0.82
					camera.rotation.x = 0
			continue
		var before := who.charge
		who.recover(dt)
		if who.slot == 0 and who.charge > before:
			heal_flash = 0.4
			Mix.local(arcade, Mix.CLAIM["health"], -24, 1.3 + who.charge * 0.06)
		who.cooldown -= dt
		who.shield -= dt
		if who.slot == 0:
			_player(who, dt)
		else:
			arcade.bot(self, who, dt)
		if not exploring and DisplayServer.get_name() != "headless":
			steps.walk(who, runners[0], arcade)
	if not exploring and points.max() < GOAL:
		arena.pickups.step(self, dt)
	arcade.advance_effects(dt)
	for other in runners:
		other.in_view = (
			other.slot == arcade.target_slot and other.charge > 0 and runners[0].sees(other)
		)
	if remaining <= 0 or points.max() >= GOAL:
		_change(Phase.RESULT)
		Mix.local(arcade, Mix.SCORE, -8, 1.2 if points[0] > points[1] else 0.65)
	hud.refresh_play()


func _separate_runners() -> void:
	for runner in runners:
		runner.separation = Vector3.ZERO
	for i in runners.size():
		var a := runners[i]
		for j in range(i + 1, runners.size()):
			var b := runners[j]
			var delta := a.position - b.position
			if a.charge == 0 or b.charge == 0 or absf(delta.y) > 1.3:
				continue
			delta.y = 0
			var distance := delta.length()
			if distance >= 1.42:
				continue
			var normal := delta / distance if distance > 0.01 else Vector3.RIGHT
			var force := normal * minf(11.0, (1.42 - distance) * 16)
			a.separation += force * (0.26 if i == 0 else 1.0)
			b.separation -= force


func _settle() -> void:
	_eye_step = Vector3.ZERO
	spring_velocity = 0
	spring_offset = 0
	camera.position = Runner.EYE
	camera.rotation.z = 0
	camera.fov = 72


func _drop_view(dt: float) -> void:
	var ease_in := 1.0 - exp(-dt * 7.0)
	camera.position.y = lerpf(camera.position.y, 0.55, ease_in)
	camera.rotation.z = lerpf(camera.rotation.z, 0.14, ease_in)


func _motion(who: Runner, dt: float) -> void:
	spring_velocity -= (spring_offset * 295.0 + spring_velocity * 21.0) * dt
	spring_offset += spring_velocity * dt
	var speed := Vector2(who.velocity.x, who.velocity.z).length() / Runner.SPEED
	var bob := 0.019 * sin(who.stride * 13) * speed if who.is_on_floor() else 0.0
	camera.position.y = Runner.EYE.y + spring_offset + bob + who.pad_offset
	var lift := 7.0 if who.assisted else 1.8 * speed
	camera.fov = lerpf(camera.fov, 72.0 + lift, 1.0 - exp(-dt * 8.0))


func _player(who: Runner, dt: float) -> void:
	var move := (
		stick
		+ Vector2(
			(
				float(Input.is_physical_key_pressed(KEY_D))
				- float(Input.is_physical_key_pressed(KEY_A))
			),
			(
				float(Input.is_physical_key_pressed(KEY_S))
				- float(Input.is_physical_key_pressed(KEY_W))
			)
		)
	)
	var previous_eye := camera.global_position
	who.walk(who.basis * Vector3(move.x, 0, move.y), dt)
	_motion(who, dt)
	_eye = camera.position
	_eye_step = camera.global_position - previous_eye
	if exploring:
		return
	arcade.fire(self, dt)
	glove.pose(
		who.stride * 9,
		minf(1, who.velocity.length() / Runner.SPEED),
		feedback / 0.18,
		arcade.TINT[arcade.ammo],
		float(arcade.rounds[arcade.ammo]) / arcade.CAPACITY[arcade.ammo],
		arcade.refill[arcade.ammo] / arcade.RECHARGE,
		arcade.FLIGHT_TIME - arcade.fuse if arcade.grenade else 1.0
	)


func _tag(who: Runner, target: Runner, damage: int, push := Vector3.ZERO, precise := false) -> void:
	if target.charge == 0 or damage <= 0 or who.team == target.team or target.shield > 0:
		return
	if push.is_zero_approx():
		push = target.position - who.position
	push = push.normalized()
	target.recovery = Runner.HEAL_DELAY
	if target.brain and target.charge > damage:
		target.brain.alert(target, who.position)
	if who.slot == 0:
		arcade.hit = 0.15
		if OS.has_feature("ios"):
			Input.vibrate_handheld(24, 0.36)
		Mix.local(arcade, Mix.HIT, -9, 1.33 if precise else 1.0)
	if target.slot == 0:
		damage_from = who.position
		heal_flash = 0
		blink = 0.48
		if OS.has_feature("ios"):
			Input.vibrate_handheld(38, 0.58)
		Mix.local(arcade, Mix.LAND, -9, 0.73)
	target.charge = maxi(0, target.charge - damage)
	if target.charge > 0:
		target.strike(push, 1.0 + 0.45 * (damage - 1))
	if target.charge == 0:
		arcade.effects().impact(target.position + Vector3.UP, Vector3.UP, COLORS[target.team], true)
		points[who.team] += 1
		if target.slot == 0:
			arcade.reset_input()
			look_id = -1
			stick_id = -1
			stick = Vector2.ZERO
			glove.hide()
			chain = 0
		target.fall(push)
		target.return_in = 1.8
		notice = ["YOU SCORED  +1", "BLUE SCORED  +1", "ORANGE SCORED  +1"][mini(who.slot, 2)]
		notice_left = 1.45
		if who.slot == 0:
			_reward(precise)


func _reward(precise: bool) -> void:
	var player := runners[0]
	if player.charge == 0:
		return
	chain = chain + 1 if chain_left > 0 else 1
	chain_left = CHAIN_TIME
	arcade.rounds[arcade.ammo] = arcade.CAPACITY[arcade.ammo]
	arcade.refill[arcade.ammo] = 0.0
	if player.charge < Runner.CHARGE:
		player.charge += 1
		heal_flash = 0.4
	if chain > 1 or precise:
		arcade.ready_in = maxf(0.0, arcade.ready_in - 2.0)
	if chain > 1:
		notice = "%s  +1" % ["DOUBLE", "TRIPLE", "UNSTOPPABLE"][mini(chain - 2, 2)]
	elif precise:
		notice = "HEADSHOT  +1"
	Mix.local(arcade, Mix.SCORE, -10, 1.0 + 0.1 * mini(chain - 1, 3))


func _pickup(kind: String) -> void:
	notice = {"health": "HEALTH UP", "ammo": "AMMO FULL", "grenade": "GRENADE READY"}[kind]
	notice_left = 1.05
	Mix.local(arcade, Mix.CLAIM[kind], -9)
	glove.claim(Pickups.TINT[kind])
	if kind == "health":
		heal_flash = 0.44
	if OS.has_feature("ios"):
		Input.vibrate_handheld(23, 0.36)


func _shot(who: Runner, ammo := 0) -> void:
	var clip := Mix.COMET if ammo else Mix.PULSE
	var pitch := 1.0 + 0.035 * sin(remaining * 41 + who.slot)
	if who.slot == 0:
		Mix.local(arcade, clip, -7.5 if ammo else -10, pitch)
		if OS.has_feature("ios"):
			Input.vibrate_handheld(13 if ammo == 0 else 28, 0.24 if ammo == 0 else 0.52)
	else:
		var clear := who.clear_path(who.position + Runner.EYE, camera.global_position)
		Mix.at(
			arcade,
			clip,
			who.position + Runner.EYE,
			-11.0 if clear else -20.0,
			pitch * (0.91 if who.team else 1.08)
		)
