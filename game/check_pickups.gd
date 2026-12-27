extends SceneTree

const Pickups := preload("res://pickups.gd")
const Survey := preload("res://survey.gd")
const Runner := preload("res://runner.gd")
var failures := 0
var runners: Array[Runner] = []
var arcade := preload("res://arcade.gd").new()
var collected := ""


func _initialize() -> void:
	_run.call_deferred()


func _pickup(kind: String) -> void:
	collected = kind


func _check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)


func _run() -> void:
	root.add_child(arcade)
	for slot in 2:
		var actor := Runner.new()
		root.add_child(actor)
		actor.setup(slot, Color.BLUE)
		runners.append(actor)
	await _room(preload("res://villa.gd").new())
	for path in OS.get_cmdline_user_args():
		var survey := Survey.new()
		var result := survey.load_scan(path)
		_check(result.is_empty(), result)
		if result.is_empty():
			await _room(preload("res://home.gd").new(survey))
	print("Pickup failures = ", failures)
	quit(1 if failures else 0)


func _room(arena) -> void:
	root.add_child(arena)
	var items := Pickups.new()
	arena.add_child(items)
	var start := Time.get_ticks_msec()
	items.install(arena)
	print(arena.extent, " took ", Time.get_ticks_msec() - start, " ms")
	_check(not items.visible, "Pickups exposed during review")
	for actor in runners:
		actor.arena = arena
		actor.spawn(arena.starts[actor.slot])
	arcade.reset()
	await physics_frame
	await physics_frame
	var origin: Vector2i = arena.cell_at(arena.starts[0])
	var sample := {}
	for item in items.drops:
		var pos: Vector3 = item.position
		print(item.kind, " ", pos)
		sample.get_or_add(item.kind, item)
		if pos.y > 0:
			var route: Dictionary = arena.routes.to_surface(pos)
			_check(not route.is_empty(), "Unreachable high pickup")
			pos = route.start
		var path: PackedVector2Array = arena.grid.get_point_path(origin, arena.cell_at(pos))
		_check(not path.is_empty(), "Unreachable pickup")
	_check(sample.size() == 3, "Missing pickup kind")
	if sample.size() == 3:
		_test(items, sample)
	arena.free()


func _test(items: Pickups, sample: Dictionary) -> void:
	var player := runners[0]
	var bot := runners[1]
	player.position = sample.health.position
	player.charge = 1
	collected = ""
	items.step(self, 0.1)
	_check(player.charge == 1, "Explore collected health")
	items.enable(true)
	items.step(self, 0.1)
	_check(
		player.charge == 3 and collected == "health" and sample.health.wait > 0, "Health collection"
	)
	items.step(self, 0.075)
	_check(sample.health.node.visible and sample.health.node.scale.x < 0.9, "Missing pickup pull")
	items.step(self, 0.925)
	_check(
		not sample.health.node.visible and not sample.health.ring.visible,
		"Collected pickup remained visible"
	)
	_check(player.charge == 3 and sample.health.wait > 0, "Bypassed health cooldown")
	player.position = sample.ammo.position
	bot.position = sample.health.position
	bot.charge = 3
	bot.recovery = 1
	collected = ""
	items.step(self, 10)
	_check(
		bot.charge == bot.CHARGE and bot.recovery == 0 and collected.is_empty(),
		"Bot healing or wasted ammo"
	)
	bot.position = player.position
	arcade.rounds = [0, 1]
	arcade.refill = [0.8, 0.0]
	player.charge = 0
	items.step(self, 0.1)
	_check(arcade.rounds == [0, 1], "Bot or inactive player took ammo")
	player.charge = player.CHARGE
	items.step(self, 0.1)
	_check(
		arcade.rounds == arcade.CAPACITY and arcade.refill == [0.0, 0.0] and collected == "ammo",
		"Ammo"
	)
	player.position = sample.grenade.position
	arcade.ready_in = 5.0
	arcade.grenade = arcade.Canister.new()
	items.step(self, 0.1)
	_check(arcade.ready_in > 0, "Refilled during grenade flight")
	arcade.grenade.free()
	arcade.grenade = null
	items.step(self, 0.1)
	_check(arcade.ready_in == 0 and collected == "grenade", "Grenade")
	items.enable(false)
	items.enable(true)
	_check(
		items.drops.all(func(d): return d.wait == 0 and d.node.visible and d.ring.visible),
		"Round reset"
	)
