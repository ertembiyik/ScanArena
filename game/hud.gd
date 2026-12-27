extends Control

const Home := preload("res://home.gd")
const FONT := preload("res://art/LilitaOne-Regular.ttf")
const INK := Color("0b243f")
const AQUA := Color("65ffea")
const HONEY := Color("ffce37")
const WHITE := Color("fff9e8")
var game
var splash := ColorRect.new()
var _last_play: Array = []


func _ready() -> void:
	splash.mouse_filter = Control.MOUSE_FILTER_IGNORE
	splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	splash.material = ShaderMaterial.new()
	splash.material.shader = preload("res://title.gdshader")
	splash.show_behind_parent = true
	splash.material.set_shader_parameter("photo", preload("res://art/terrace.jpg"))
	add_child(splash)


func title_visible(active: bool) -> void:
	splash.visible = active


func action_rect() -> Rect2:
	if game.phase == game.Phase.TITLE:
		return Rect2(size.x * 0.25 - 170, size.y * 0.692 - 36, 162, 72)
	return Rect2(size * Vector2(0.5, 0.60) - Vector2(155, 36), Vector2(310, 72))


func explore_rect() -> Rect2:
	if game.phase == game.Phase.REVIEW:
		return _review_button(-1 if game.maps.staging.is_empty() else 0)
	return Rect2(action_rect().end.x + 16, action_rect().position.y, 162, 72)


func fire_rect() -> Rect2:
	return Rect2(size.x - 250, size.y - 236, 156, 156)


func grenade_rect() -> Rect2:
	return Rect2(size.x - 376, size.y - 175, 114, 114)


func ammo_rect() -> Rect2:
	return Rect2(size.x / 2 + 3, size.y - 116, 200, 84)


func mode_rect() -> Rect2:
	return Rect2(size * Vector2(0.5, 0.86) - Vector2(138, 34), Vector2(276, 68))


func scan_rect() -> Rect2:
	return Rect2(Vector2(size.x * 0.25, size.y * 0.692 + 86) - Vector2(146, 23), Vector2(292, 46))


func maps_rect() -> Rect2:
	return Rect2(size.x * 0.25 - 170, size.y * 0.692 + 63, 155, 74)


func new_scan_rect() -> Rect2:
	if game.phase == game.Phase.MAPS:
		return Rect2(size.x - 300, 64, 200, 78)
	return Rect2(maps_rect().end.x + 12, maps_rect().position.y, 173, 74)


func back_rect() -> Rect2:
	return Rect2(100, 21 if game.phase == game.Phase.REVIEW else 64, 150, 78)


func card_rect(index: int) -> Rect2:
	var width := minf(395, (size.x - 240) / 3)
	var x: float = size.x / 2 + (index - (game.maps.covers.size() - 1) * 0.5) * (width + 28)
	return Rect2(x - width / 2, size.y / 2 - 158, width, 330)


func page_rect(step: int) -> Rect2:
	return Rect2(size.x / 2 + step * 165 - 75, size.y - 132, 150, 76)


func home_rect() -> Rect2:
	return Rect2(size * Vector2(0.5, 0.73) - Vector2(100, 28), Vector2(200, 56))


func jump_rect() -> Rect2:
	return Rect2(size.x - 185, size.y - 357, 114, 114)


func pause_rect() -> Rect2:
	return Rect2(size.x - 147, 10, 90, 90)


func _panel(rect: Rect2, color: Color, radius := 14) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.set_corner_radius_all(radius)
	draw_style_box(style, rect)


func _words(content: String, center: Vector2, height: int, color := WHITE, stroke := 0) -> void:
	var length := FONT.get_string_size(content, HORIZONTAL_ALIGNMENT_LEFT, -1, height).x
	var p := (
		(center + Vector2(-length / 2, (FONT.get_ascent(height) - FONT.get_descent(height)) / 2))
		. round()
	)
	if stroke:
		draw_string_outline(FONT, p, content, HORIZONTAL_ALIGNMENT_LEFT, -1, height, stroke, INK)
	draw_string(FONT, p, content, HORIZONTAL_ALIGNMENT_LEFT, -1, height, color)


func _button(content: String) -> void:
	var r := action_rect()
	_panel(r.grow(4), INK, 21)
	_panel(Rect2(r.position + Vector2.DOWN * 7, r.size), Color("e87a11"), 18)
	_panel(r, HONEY, 18)
	draw_line(
		r.position + Vector2(19, 4),
		r.position + Vector2(r.size.x - 19, 4),
		Color("fff498"),
		3,
		true
	)
	_words(content, r.get_center(), 35, INK)


func _draw() -> void:
	if not game:
		return
	if game.phase == game.Phase.REVIEW:
		_review()
	elif game.phase == game.Phase.MAPS:
		_library()
	elif game.phase in [game.Phase.TITLE, game.Phase.IMPORTING, game.Phase.CAPTURING]:
		_title()
	elif game.phase == game.Phase.PLAY:
		_play()
	else:
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.75, 0.9, 0.93, 0.2))
		draw_rect(Rect2(Vector2.ZERO, size), Color(0.015, 0.07, 0.16, 0.79))
		var paused: bool = game.phase == game.Phase.PAUSED
		var result := "DRAW"
		if game.points[0] != game.points[1]:
			result = "BLUE WINS" if game.points[0] > game.points[1] else "ORANGE WINS"
		_words("PAUSED" if paused else result, size * Vector2(0.5, 0.30), 80, HONEY, 9)
		if game.exploring:
			_words("EXPLORE    /    NO BOTS", size * Vector2(0.5, 0.44), 32, AQUA)
		else:
			_words("%d    –    %d" % game.points, size * Vector2(0.5, 0.44), 60, WHITE, 6)
		_button("RESUME" if paused else "PLAY AGAIN")
		_words("MAIN MENU", home_rect().get_center(), 25, WHITE, 3)
		if paused and not game.exploring:
			var enabled: bool = game.arcade.automatic
			var p := mode_rect().get_center()
			_words("AUTO FIRE", p - Vector2(41, 0), 24, WHITE, 3)
			_panel(
				Rect2(p + Vector2(30, -17), Vector2(64, 34)),
				AQUA if enabled else Color("67788c"),
				17
			)
			draw_circle(
				p + Vector2(77 if enabled else 47, 0), 13, INK if enabled else WHITE, true, -1, true
			)


func _backdrop() -> void:
	draw_rect(Rect2(Vector2.ZERO, size), Color("0c3859"))


func _secondary(rect: Rect2, label: String, bright := false) -> void:
	_panel(rect.grow(4), INK, 20)
	_panel(rect, AQUA if bright else Color("143857"), 16)
	_words(label, rect.get_center(), 24, INK if bright else WHITE)


func _library() -> void:
	_backdrop()
	draw_rect(Rect2(Vector2.ZERO, size), Color(INK, 0.89))
	_words("MY MAPS", Vector2(size.x / 2, 101), 72, HONEY, 7)
	_secondary(back_rect(), "BACK")
	_secondary(new_scan_rect(), "+ NEW SCAN", true)
	var maps = game.maps
	for i in maps.covers.size():
		var rect := card_rect(i)
		var id: String = maps.entries[maps.page * 3 + i]
		var active: bool = maps.selected == id
		var accent := HONEY if active else AQUA
		_panel(rect.grow(9), INK, 24)
		_panel(rect.grow(4), accent if active else Color("39708b"), 21)
		_panel(rect, INK, 18)
		var frame := Rect2(rect.position + Vector2(10, 10), Vector2(rect.size.x - 20, 212))
		var texture: Texture2D = maps.covers[i]
		if texture:
			var dims := texture.get_size()
			var crop := frame.size / maxf(frame.size.x / dims.x, frame.size.y / dims.y)
			draw_texture_rect_region(texture, frame, Rect2((dims - crop) / 2, crop))
		else:
			_words("HOME", frame.get_center(), 44, AQUA)
		var center := Vector2(rect.get_center().x, rect.end.y - 73)
		_words(maps.label(id), center, 29)
		_words("VIEW MAP" if id != "" else "PLAY", center + Vector2.DOWN * 43, 25, accent)
	if maps.entries.size() == 1:
		_words("Scan your room to add a map here", Vector2(size.x / 2, size.y - 96), 28, AQUA)
	elif maps.entries.size() > 3:
		if maps.page > 0:
			_secondary(page_rect(-1), "PREV")
		if (maps.page + 1) * 3 < maps.entries.size():
			_secondary(page_rect(1), "NEXT")
		_words(
			"%d  /  %d" % [maps.page + 1, ceili(maps.entries.size() / 3.0)],
			Vector2(size.x / 2, size.y - 94),
			27
		)


func _title() -> void:
	var pivot := size * Vector2(0.25, 0.334)
	draw_set_transform(pivot, -0.065)
	_words("SCAN", Vector2(0, -45), 116, INK, 16)
	_words("SCAN", Vector2(0, -53), 116, WHITE, 12)
	_words("ARENA", Vector2(0, 47), 124, INK, 16)
	_words("ARENA", Vector2(0, 38), 124, HONEY, 12)
	draw_set_transform(Vector2.ZERO)
	var x := pivot.x
	var y := pivot.y
	var imported: bool = game.arena is Home
	var subtitle: String = "MY HOME    /    2 v 2" if imported else "VILLA RUSH    /    2 v 2"
	if game.mobile and imported:
		subtitle = game.maps.label(game.maps.selected) + "    /    2 v 2"
	_words(subtitle, Vector2(x, y + 135), 25, AQUA, 4)
	if game.phase in [game.Phase.IMPORTING, game.Phase.CAPTURING]:
		_panel(scan_rect().grow(4), INK, 18)
		_words(
			"OPENING SCANNER…" if game.phase == game.Phase.CAPTURING else "BUILDING YOUR MAP…",
			scan_rect().get_center(),
			22,
			AQUA
		)
		return
	_button("PLAY")
	_secondary(explore_rect(), "EXPLORE", true)
	if game.mobile:
		_secondary(maps_rect(), "MY MAPS")
		_secondary(new_scan_rect(), "+ NEW SCAN", true)
	else:
		_panel(scan_rect(), INK, 16)
		_words(
			"USE DEMO VILLA" if imported else "OPEN SCAN FOLDER", scan_rect().get_center(), 22, AQUA
		)
	var tips := "WASD   Move     Space   Jump     Esc   Pause"
	if game.mobile or DisplayServer.is_touchscreen_available():
		tips = "First to 10    •    Unlimited respawns"
	if not game.scan_status.is_empty():
		tips = game.scan_status
	_words(
		tips, Vector2(x, size.y - 51), 20, HONEY if not game.scan_status.is_empty() else WHITE, 3
	)


func refresh_play() -> void:
	var player = game.runners[0]
	var a = game.arcade
	var state := [
		game.stick_id,
		game.origin,
		game.stick,
		game.notice if game.notice_left > 0 else "",
		player.charge,
		player.shield > 0,
		player.return_in,
		game.heal_flash,
		game.blink,
		game.feedback,
		game.points[0],
		game.points[1],
		ceili(game.remaining),
		a.ready_in,
		a.ammo,
		a.rounds[a.ammo],
		a.refill[a.ammo],
		a.trigger,
		a.hit > 0,
		a.locked,
		a.automatic,
		a.target_slot,
	]
	# A targeted opponent's health bar tracks its projected position.
	if a.target_slot > 0 or state != _last_play:
		_last_play = state
		queue_redraw()


func _play() -> void:
	var touch: bool = game.mobile or DisplayServer.is_touchscreen_available()
	if touch:
		_touch_controls()
	else:
		_words("ESC    PAUSE", Vector2(size.x - 87, 44), 19, WHITE, 4)
	if not game.exploring:
		_score()
		if game.runners[0].charge > 0:
			_loadout(touch)
		_reticle()
	elif game.notice_left <= 0:
		_words("EXPLORE", Vector2(144, 47), 24, AQUA, 5)
	if game.runners[0].charge > 0 and game.notice_left > 0 and not game.notice.is_empty():
		_words(
			game.notice,
			Vector2(size.x / 2, size.y - 151),
			24,
			HONEY if game.notice.contains("+1") else WHITE,
			4
		)


func _score() -> void:
	var mid := size.x * 0.5
	var time := ceili(game.remaining)
	var runner = game.runners[0]
	if game.blink > 0:
		var incoming: Vector3 = runner.to_local(game.damage_from)
		var angle := Vector2(incoming.x, incoming.z).angle()
		var alpha: float = game.blink / 0.48
		draw_rect(Rect2(Vector2.ZERO, size), Color(1, 0.08, 0.03, alpha * 0.09))
		draw_arc(size / 2, 86, angle - 0.43, angle + 0.43, 28, Color(INK, alpha), 11, true)
		draw_arc(size / 2, 86, angle - 0.42, angle + 0.42, 28, Color(1, 0.23, 0.06, alpha), 7, true)
	var slot: int = game.arcade.target_slot
	if slot > 0 and runner.charge > 0 and slot < game.runners.size():
		_target_health(game.runners[slot])
	var center := Vector2(mid, 42)
	_panel(Rect2(center - Vector2(147, 21), Vector2(294, 42)), Color(INK, 0.61), 21)
	for team in 2:
		var dir := Vector2.RIGHT * (team * 2 - 1)
		var start := center + dir * 43
		var tint: Color = game.COLORS[team].lightened(0.18)
		_panel(
			Rect2(start + Vector2(-64 if team == 0 else -4, -4), Vector2(68, 8)),
			Color(tint, 0.34),
			4
		)
		if game.points[team] > 0:
			_line(start, start + dir * 60 * game.points[team] / game.GOAL, tint, 8)
		_words(str(game.points[team]), center + dir * 125, 28, tint.lightened(0.2), 3)
	_words("%d:%02d" % [time / 60, time % 60], center, 28, HONEY if time <= 10 else WHITE, 3)


func _target_health(other) -> void:
	if not other.in_view or other.charge == 0:
		return
	var world: Vector3 = other.position + Vector3.UP * 1.96
	if game.camera.is_position_behind(world):
		return
	var p: Vector2 = game.camera.unproject_position(world)
	p.y = minf(p.y, size.y / 2 - 44)
	if p.y < 82:
		return
	var tint: Color = WHITE if other.shield > 0 else game.COLORS[other.team]
	_panel(Rect2(p - Vector2(28, 5), Vector2(56, 10)), INK, 5)
	for i in other.charge:
		draw_rect(Rect2(p + Vector2(-25 + i * 13, -3), Vector2(11, 6)), tint)


func _health(runner, p: Vector2) -> void:
	var tint := Color("35f2b3") if runner.charge > 1 else Color("ff6954")
	if game.heal_flash > 0:
		tint = tint.lerp(WHITE, game.heal_flash * 2.0)
	_panel(Rect2(p - Vector2(84, 24), Vector2(168, 48)), Color(INK, 0.62), 24)
	var mark := p - Vector2(60, 0)
	if runner.shield > 0:
		tint = AQUA
		draw_colored_polygon(
			PackedVector2Array(
				[
					mark + Vector2(-10, -8),
					mark + Vector2(0, -12),
					mark + Vector2(10, -8),
					mark + Vector2(9, 3),
					mark + Vector2(0, 12),
					mark + Vector2(-9, 3)
				]
			),
			tint
		)
	else:
		draw_rect(Rect2(mark - Vector2(10, 3), Vector2(20, 6)), tint)
		draw_rect(Rect2(mark - Vector2(3, 10), Vector2(6, 20)), tint)
	for i in runner.CHARGE:
		var cell := Rect2(p + Vector2(-38 + i * 27, -6), Vector2(24, 12))
		_panel(cell, tint if i < runner.charge else Color(WHITE, 0.25), 3)
		if i == runner.charge and runner.recovery <= runner.HEAL_INTERVAL:
			cell.size.x *= 1.0 - runner.recovery / runner.HEAL_INTERVAL
			_panel(cell, AQUA, 3)


func _line(start: Vector2, end: Vector2, color: Color, width: float) -> void:
	draw_line(start, end, color, width, true)
	draw_circle(start, width / 2, color, true, -1, true)
	draw_circle(end, width / 2, color, true, -1, true)


func _disc(p: Vector2, radius: float, active := false) -> void:
	draw_circle(p, radius, Color(INK, 0.60 if active else 0.40), true, -1, true)
	draw_circle(p, radius, HONEY if active else Color(WHITE, 0.54), false, 3 if active else 2, true)


func _touch_controls() -> void:
	var pause := pause_rect().get_center()
	_disc(pause, 26)
	for dx in [-6, 6]:
		var x := pause + Vector2(dx, 0)
		_line(x - Vector2.DOWN * 8, x + Vector2.DOWN * 8, WHITE, 5)
	if game.runners[0].charge == 0:
		return
	if game.stick_id >= 0:
		var thumb: Vector2 = game.origin
		draw_circle(thumb, 75, Color(INK, 0.19), true, -1, true)
		draw_circle(thumb, 75, Color(WHITE, 0.43), false, 2, true)
		draw_circle(thumb + game.stick * 70, 31, Color(WHITE, 0.74), true, -1, true)
	var jump := jump_rect().get_center()
	_disc(jump, 43)
	for y: int in [-16, 0]:
		var top := jump + Vector2.DOWN * y
		for dx in [-16, 16]:
			_line(top, top + Vector2(dx, 13), WHITE, 6)
	if game.exploring:
		return
	var a = game.arcade
	var fire := fire_rect().get_center()
	var active: bool = a.trigger >= 0
	_disc(fire, 55 if active else 60, active)
	var tint := HONEY if active else WHITE
	draw_circle(fire, 19, tint, false, 4, true)
	draw_circle(fire, 4, tint, true, -1, true)
	for i in 4:
		var d := Vector2.RIGHT.rotated(PI * 0.5 * i)
		_line(fire + d * 13, fire + d * 27, tint, 4)
	var g := grenade_rect().get_center()
	_disc(g, 41)
	if a.ready_in > 0:
		draw_arc(
			g, 40, -PI / 2, -PI / 2 + TAU * (1 - a.ready_in / a.GRENADE_TIME), 48, WHITE, 4, true
		)
		_words(str(ceili(a.ready_in)), g, 28)
	else:
		draw_set_transform(g, 0.45)
		draw_circle(Vector2(0, 4), 14, WHITE, true, -1, true)
		draw_rect(Rect2(-6, -14, 12, 8), WHITE)
		draw_arc(Vector2(10, -15), 5, 0, TAU, 16, WHITE, 3, true)
		_line(Vector2(3, -15), Vector2(-12, -15), WHITE, 3)
		_line(Vector2(-12, -15), Vector2(-20, 0), WHITE, 3)
		draw_set_transform(Vector2.ZERO)


func _loadout(touch: bool) -> void:
	var a = game.arcade
	var kind: int = a.ammo
	var count := "%d/%d" % [a.rounds[kind], a.CAPACITY[kind]]
	if not touch:
		var wait := "%ds" % ceili(a.ready_in) if a.ready_in > 0 else "Ready"
		var mode := "Auto" if a.automatic else "Manual"
		_health(game.runners[0], Vector2(151, size.y - 49))
		_words(
			(
				"Click   Fire     F   %s     Q   %s   %s     G   Grenade   %s"
				% [mode, a.TYPES[kind], count, wait]
			),
			Vector2(size.x / 2, size.y - 49),
			21,
			WHITE,
			4
		)
		return
	var p := ammo_rect().get_center()
	_health(game.runners[0], Vector2(p.x - 195, p.y))
	_panel(Rect2(p - Vector2(99, 24), Vector2(198, 48)), Color(INK, 0.62), 24)
	_words(a.TYPES[kind], p - Vector2(52, 0), 20, a.TINT[kind], 3)
	_words(count, p + Vector2(16, 0), 26, WHITE, 3)
	for sign_x in [-1, 1]:
		var tip := p + Vector2(69 + sign_x * 11, -sign_x * 5)
		_line(tip, tip - Vector2(sign_x * 21, 0), WHITE, 3)
		_line(tip, tip - Vector2(sign_x * 5, sign_x * 5), WHITE, 3)
	if a.refill[kind] > 0:
		_line(
			p + Vector2(-72, 19),
			p + Vector2(-72 + 144 * (1 - a.refill[kind] / a.RECHARGE), 19),
			a.TINT[kind],
			4
		)


func _reticle() -> void:
	var mid := size / 2
	var runner = game.runners[0]
	if runner.charge == 0:
		_panel(Rect2(mid - Vector2(116, 29), Vector2(232, 58)), Color(INK, 0.75), 29)
		_words("BACK IN %.1fs" % runner.return_in, mid, 30, WHITE)
		return
	var a = game.arcade
	var radius: float = 8 + game.feedback * 29
	for i in 4:
		var d := Vector2.RIGHT.rotated(PI * 0.5 * i)
		var v := mid + d * radius
		draw_line(v, v + d * 8, INK, 6, true)
		draw_line(v, v + d * 8, HONEY if a.locked else WHITE, 3, true)
	if a.locked:
		draw_circle(mid, radius + 2, HONEY, false, 1.5, true)
	draw_circle(mid, 3, INK)
	draw_circle(mid, 2, WHITE)
	if a.hit > 0:
		for i in 4:
			var d := Vector2.RIGHT.rotated(PI * 0.5 * i + PI / 4)
			draw_line(mid + d * 9, mid + d * 23, INK, 7, true)
			draw_line(mid + d * 9, mid + d * 23, HONEY, 4, true)


func _review_button(column: int) -> Rect2:
	var gap := 151 if game.maps.staging.is_empty() else 302
	return Rect2(size.x / 2 + gap * column - 140, size.y - 109, 280, 78)


func confirm_rect() -> Rect2:
	return _review_button(1)


func more_rect() -> Rect2:
	return _review_button(-1 if game.review.problem.is_empty() else 0)


func _review() -> void:
	var review = game.review
	var draft: bool = not game.maps.staging.is_empty()
	var mid := size.x / 2
	if not review.room:
		_backdrop()
		draw_rect(Rect2(Vector2.ZERO, size), Color(INK, 0.87))
		_words(review.problem, size * 0.5, 37, WHITE, 5)
	_panel(Rect2(0, 0, size.x, 119), INK, 0)
	_secondary(back_rect(), "DISCARD" if draft else "BACK")
	_words("CHECK YOUR MAP" if draft else "YOUR MAP", Vector2(mid, 42), 45, HONEY)
	var hint := "Check the rooms and furniture"
	if draft and review.room:
		hint = "Tap any spot to scan it again"
		if not review.room.layout.issues.is_empty():
			hint = "Yellow spots may need another look. Tap one to check it."
		for point in review.room.layout.issues:
			_pin(review.marker(point), point == review.target)
		if review.target.is_finite() and not review.room.layout.issues.has(review.target):
			_pin(review.marker(review.target), true)
	if not review.problem.is_empty():
		hint = review.problem if review.room else "Let's get a better look"
	if not game.scan_status.is_empty():
		hint = game.scan_status
	_words(hint, Vector2(mid, 87), 24, AQUA)
	draw_rect(Rect2(0, size.y - 129, size.x, 129), INK)
	if draft:
		_secondary(
			more_rect(),
			"RESCAN SPOT" if review.target.is_finite() else "SCAN MORE",
			not review.problem.is_empty()
		)
	if review.problem.is_empty():
		_secondary(explore_rect(), "SAVE & EXPLORE" if draft else "EXPLORE", true)
		var btn := confirm_rect()
		_panel(Rect2(btn.position + Vector2.DOWN * 5, btn.size), Color("eb8710"), 19)
		_panel(btn, HONEY, 19)
		_words("SAVE & PLAY" if draft else "PLAY", btn.get_center(), 30, INK)

	if review.confirming_discard:
		draw_rect(Rect2(Vector2.ZERO, size), Color(INK, 0.92))
		_words("Discard this scan?", size / 2 - Vector2.DOWN * 57, 47, HONEY)
		_secondary(Rect2(size / 2 + Vector2(-258, 15), Vector2(246, 78)), "KEEP MAP", true)
		_secondary(discard_rect(), "DISCARD")


func discard_rect() -> Rect2:
	return Rect2(size / 2 + Vector2(12, 15), Vector2(246, 78))


func _pin(p: Vector2, active: bool) -> void:
	if active:
		draw_circle(p, 34, INK, false, 9, true)
		draw_circle(p, 34, AQUA, false, 5, true)
	draw_circle(p, 25, INK, true, -1, true)
	draw_circle(p, 21, HONEY, true, -1, true)
	_words("!", p, 33, INK)
