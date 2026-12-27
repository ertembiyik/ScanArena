extends Node3D

const Lanes := preload("res://lanes.gd")
const Canister := preload("res://canister.gd")
const TINT := {"health": Color("21e69a"), "ammo": Color("ffbb28"), "grenade": Canister.SIGNAL}
const PULL := 0.15
const DELAY := {"health": 9.0, "ammo": 6.0, "grenade": 10.0}
const ORDER := ["health", "ammo", "grenade", "health", "ammo", "grenade", "health", "health"]
var drops: Array[Dictionary] = []
var _time := 0.0


func install(arena) -> void:
	hide()
	if arena.starts.size() != 4:
		return
	var origin: Vector3 = arena.starts[0]
	var opposite: Vector3 = arena.starts[2]
	var a := _distances(arena.grid, arena.cell_at(origin))
	var b := _distances(arena.grid, arena.cell_at(opposite))
	var options := _candidates(arena, a, b)
	var rally: Vector3 = arena.rally if "rally" in arena else origin.lerp(opposite, 0.5)
	var limit := clampi(3 + a.size() / 750, 3, ORDER.size())
	var shown := false
	for i in limit:
		var best := INF
		var chosen := Vector3.ZERO
		for site in options:
			var point: Vector3 = site.p
			var nearest := 32.0
			for other in drops:
				nearest = minf(nearest, point.distance_to(other.position))
			if nearest < 5:
				continue
			var score := -nearest * 0.4 + maxf(0, 13 - nearest) * 4
			score += maxf(0, 12 - site.distance) * 8
			if i == 0 or i == 3:
				score += absf((site.a if i == 0 else site.b) - 19)
				score += 0 if site.cover else 6
			elif i == 2:
				score += absf(site.a - site.b) * 0.4 + absf(point.distance_to(rally) - 9)
			if (point.y > 0) != (i == 2 or i == 4):
				score += 15
			if site.visible:
				score += 120 if shown else 4
			if score < best:
				best = score
				chosen = point
		if best == INF:
			break
		_create(arena, chosen, ORDER[i])
		shown = shown or Lanes.clear_view(arena, origin, chosen)


func _distances(grid: AStarGrid2D, start: Vector2i) -> Dictionary:
	var queue: Array[Vector2i] = [start]
	var reached := {start: 0}
	# Four neighbours span the walkable floor since diagonal corners are blocked.
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for dir: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := current + dir
			if not reached.has(next) and grid.is_in_boundsv(next) and not grid.is_point_solid(next):
				reached[next] = reached[current] + 1
				queue.append(next)
	return reached


func _candidates(arena, a: Dictionary, b: Dictionary) -> Array:
	var result := []
	var spacing := maxi(1, ceili(sqrt(a.size() / 1000.0)))
	var starts: Array = arena.starts + arena.returns[0] + arena.returns[1]
	for cell: Vector2i in a:
		if cell.x % spacing or cell.y % spacing:
			continue
		var point := Vector3(cell.x + 0.5, 0, cell.y + 0.5)
		if arena.routes.paths.any(func(path): return path.area.grow(0.5).has_point(point)):
			continue
		var box := AABB(point - Vector3(0.88, 0, 0.88), Vector3(1.76, 1.85, 1.76))
		if arena.obstacles.any(func(obstacle): return obstacle.intersects(box)):
			continue
		result.append(
			{
				"p": point,
				"cell": cell,
				"cover": arena.obstacles.any(func(o): return o.intersects(box.grow(1.5)))
			}
		)
	for path in arena.routes.paths:
		var entry: Vector2i = arena.cell_at(path.start)
		if a.has(entry):
			result.append({"p": path.end, "cell": entry, "cover": false})
	var sites: Array = []
	for site in result:
		if starts.any(func(pos): return site.p.distance_to(pos) < 2.4):
			continue
		site.a = a[site.cell]
		site.b = b[site.cell]
		site.visible = Lanes.clear_view(arena, arena.starts[0], site.p)
		site.distance = INF
		for start in arena.starts:
			site.distance = minf(site.distance, site.p.distance_to(start))
		sites.append(site)
	return sites


func enable(active: bool) -> void:
	visible = active
	_time = 0
	for item in drops:
		item.wait = 0.0
		item.node.position = item.position
		item.node.show()
		item.ring.show()
		item.node.scale = Vector3.ONE


func step(game, dt: float) -> void:
	if not visible:
		return
	_time += dt
	for i in drops.size():
		var item := drops[i]
		var node: Node3D = item.node
		if item.wait > 0:
			item.wait = maxf(0, item.wait - dt)
			if item.wait > 0:
				var age: float = DELAY[item.kind] - item.wait
				if age >= 0 and age < PULL:
					var t := smoothstep(0.0, PULL, age)
					var hand: Vector3 = game.runners[item.collector].position + Vector3.UP * 0.92
					node.position = item.position.lerp(hand, t)
					node.scale = Vector3.ONE * maxf(0.01, 1.0 - t)
				else:
					node.hide()
				continue
			node.position = item.position
			node.scale = Vector3.ONE * 0.1
			node.show()
			item.ring.show()
		var pos: Vector3 = item.position
		var delta: Vector3 = game.runners[0].position - pos
		node.rotation.y = atan2(delta.x, delta.z) + 0.21 * sin(2 * _time + i)
		node.scale = node.scale.move_toward(Vector3.ONE, 8 * dt)
		item.icon.position.y = 0.96 + 0.1 * sin(_time * 3.8 + i)
		for who in game.runners:
			if who.charge <= 0 or (who.slot != 0 and item.kind != "health"):
				continue
			var gap: Vector3 = who.position - pos
			if absf(gap.y) > 0.9 or gap.x * gap.x + gap.z * gap.z > 1.44:
				continue
			if not who.clear_path(who.position + who.EYE, pos + Vector3.UP):
				continue
			if _apply(item.kind, who, game.arcade):
				item.wait = DELAY[item.kind]
				item.ring.hide()
				game.arcade.effects().claim(item.icon.global_position, who, TINT[item.kind])
				item.collector = who.slot
				if who.slot == 0:
					game._pickup(item.kind)
				break


func _apply(kind: String, who, weapons) -> bool:
	match kind:
		"health":
			if who.charge >= who.CHARGE:
				return false
			who.charge = mini(who.CHARGE, who.charge + 2)
			if who.charge == who.CHARGE:
				who.recovery = 0
		"ammo":
			if weapons.rounds == weapons.CAPACITY:
				return false
			for i in weapons.rounds.size():
				weapons.rounds[i] = weapons.CAPACITY[i]
				weapons.refill[i] = 0.0
		"grenade":
			if weapons.grenade or weapons.ready_in <= 0:
				return false
			weapons.ready_in = 0.0
	return true


func _create(arena, pos: Vector3, kind: String) -> void:
	var node := Node3D.new()
	node.position = pos
	add_child(node)
	var icon := Node3D.new()
	icon.position.y = 0.96
	node.add_child(icon)
	var tint: Color = TINT[kind]
	var ink := Color("242932")
	var white := Color("fff9ec")
	var light: StandardMaterial3D = arena.paint(tint).duplicate()
	light.emission_enabled = true
	light.emission = tint
	light.emission_energy_multiplier = 0.64
	var ring: MeshInstance3D = arena.hoop(Vector3.UP * 0.065, 0.56, 0.046, tint)
	ring.material_override = light
	var base: MeshInstance3D = arena.tube(Vector3.UP * 0.031, 0.56, 0.054, ink, 1.05)
	base.reparent(self, false)
	base.position += pos
	var trim: MeshInstance3D = arena.hoop(Vector3.UP * 0.066, 0.415, 0.014, white)
	ring.reparent(base, false)
	ring.position.y -= 0.031
	trim.reparent(base, false)
	trim.position.y -= 0.031
	trim.material_override = arena.paint(Color("5d686a"))
	drops.append(
		{"kind": kind, "position": pos, "node": node, "icon": icon, "ring": ring, "wait": 0.0}
	)
	var start: int = arena.get_child_count()
	match kind:
		"health":
			arena.rounded(Vector3.UP * 0.37, Vector3(0.46, 0.26, 0.16), ink, 0.08)
			arena.rounded(Vector3.ZERO, Vector3(1.02, 0.76, 0.49), ink, 0.14)
			arena.rounded(Vector3.ZERO, Vector3(0.96, 0.68, 0.52), Color("09795b"), 0.13)
			for side in [-1, 1]:
				arena.rounded(Vector3(side * 0.345, 0, 0), Vector3(0.06, 0.69, 0.535), ink, 0.022)
				arena.rounded(
					Vector3(side * 0.345, 0.13, 0), Vector3(0.086, 0.08, 0.55), tint, 0.012
				)
			arena.rounded(Vector3.ZERO, Vector3(0.5, 0.16, 0.57), white, 0.045)
			arena.rounded(Vector3.ZERO, Vector3(0.16, 0.5, 0.57), white, 0.045)
		"ammo":
			var brass: StandardMaterial3D = arena.paint(Color("c08946"))
			brass.metallic = 0.7
			brass.roughness = 0.31
			for i in [-1, 0, 1]:
				var center := Vector3(i * 0.31, 0.06, 0)
				arena.tube(center, 0.13, 0.65, Color("c08946"))
				arena.tube(center + Vector3.UP * 0.197, 0.134, 0.053, tint)
				arena.tube(center + Vector3.UP * 0.33, 0.13, 0.16, white, 0.44)
			arena.rounded(Vector3.DOWN * 0.18, Vector3(1.04, 0.41, 0.4), ink, 0.08)
			arena.rounded(Vector3.DOWN * 0.22, Vector3(0.74, 0.09, 0.42), tint, 0.04)
		"grenade":
			var charge := Canister.new()
			charge.scale = Vector3.ONE * 2.25
			charge.position.y = -0.11
			charge.rotation.z = -0.24
			icon.add_child(charge)
	for i in range(start, arena.get_child_count()):
		var part := arena.get_child(start) as MeshInstance3D
		if part.material_override == arena.paint(tint):
			part.material_override = light
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.reparent(icon, false)
