class_name WorldRenderer
extends Node2D

const PAPER_BG := Color("#F7F3E8")
const PAPER_DOT := Color("#E4DCC6")
const PLAY_BORDER := Color("#C9BFA6")
const RIVER_FILL := Color("#81C9FA")
const RIVER_OUTLINE := Color("#4A90D9")
const HILL_FILL := Color("#A7D78C")
const HILL_OUTLINE := Color("#5B9A46")
const ROAD_OUTLINE := Color("#2B2E35")
const ROAD_FILL := Color("#4B4E56")
const BRIDGE_DECK := Color("#DED7C8")
const BRIDGE_SHADOW := Color(0.14, 0.16, 0.22, 0.24)
const ERASE_HIGHLIGHT := Color("#F43F5E")

var level: LevelData = null
var strokes: Array = []
var sim: TrafficSim = null
var preview: Dictionary = {}
var snap_waypoints: PackedVector2Array = PackedVector2Array()
var snap_target: Dictionary = {}
var hover_erase_id: int = -1
var tool_mode: String = "draw"
var target_elevation: int = 0
var mouse_pos: Vector2 = Vector2.ZERO
var is_editing: bool = true


func _draw() -> void:
	# 1. Sketchbook paper background & dot grid
	draw_rect(Rect2(Vector2.ZERO, Vector2(1280.0, 720.0)), PAPER_BG, true)
	for x in range(32, 1280, 32):
		for y in range(32, 720, 32):
			draw_circle(Vector2(x, y), 1.3, PAPER_DOT)

	if level == null:
		return

	_draw_play_border()
	_draw_rivers()
	_draw_solid_obstacles()
	_draw_roads_by_elevation()
	_draw_terminal_badges()

	if is_editing:
		_draw_editor_overlays()

	if sim != null and not sim.cars.is_empty():
		_draw_cars()


func _draw_play_border() -> void:
	var r := level.play_rect
	var corners := PackedVector2Array([
		r.position,
		Vector2(r.end.x, r.position.y),
		r.end,
		Vector2(r.position.x, r.end.y),
		r.position,
	])
	var wobbled := _wobble_polyline(corners, 11, 1.5, 48.0)
	draw_polyline(wobbled, PLAY_BORDER, 2.5, true)


func _draw_rivers() -> void:
	for river in level.rivers:
		var raw_pts: PackedVector2Array = river["points"]
		var hw: float = float(river["half_width"])
		var smooth_pts := _subdivide_polyline(raw_pts, 18.0)
		var wobbled := _wobble_polyline(smooth_pts, 77, 2.2, 18.0)

		draw_polyline(wobbled, RIVER_OUTLINE, hw * 2.0 + 6.0, true)
		draw_polyline(wobbled, RIVER_FILL, hw * 2.0, true)

		# Cute white water ripples
		for i in range(1, wobbled.size() - 2, 3):
			var p0 := wobbled[i]
			var p1 := wobbled[i + 1]
			var dir := (p1 - p0).normalized()
			var perp := Vector2(-dir.y, dir.x)
			var offset := perp * (8.0 if (i % 2 == 0) else -8.0)
			draw_line(p0 + offset, p0 + offset + dir * 14.0, Color(1, 1, 1, 0.72), 2.5, true)


func _draw_solid_obstacles() -> void:
	for obs in level.solid_obstacles:
		var c: Vector2 = obs["center"]
		var r: float = float(obs["radius"])

		# Hand-drawn green hill circle
		var ring := PackedVector2Array()
		var segs := 28
		for i in range(segs + 1):
			var ang := (float(i) / float(segs)) * TAU
			var wobble_r := r + sin(ang * 5.0) * 2.5 + cos(ang * 3.0) * 1.8
			ring.append(c + Vector2(cos(ang), sin(ang)) * wobble_r)
		draw_colored_polygon(ring, HILL_FILL)
		draw_polyline(ring, HILL_OUTLINE, 3.0, true)

		# Cute little house in the middle
		var house_pos := c + Vector2(-6.0, 6.0)
		var wall := Rect2(house_pos + Vector2(-18.0, -14.0), Vector2(36.0, 26.0))
		draw_rect(wall, Color("#FFF7E6"), true)
		draw_rect(wall, ROAD_OUTLINE, false, 2.5)

		var roof := PackedVector2Array([
			house_pos + Vector2(-23.0, -13.0),
			house_pos + Vector2(0.0, -32.0),
			house_pos + Vector2(23.0, -13.0),
		])
		draw_colored_polygon(roof, Color("#E07A5F"))
		draw_polyline(PackedVector2Array([roof[0], roof[1], roof[2], roof[0]]), ROAD_OUTLINE, 2.5, true)

		# Door & window
		draw_rect(Rect2(house_pos + Vector2(-5.0, 0.0), Vector2(10.0, 12.0)), Color("#8D5B4C"), true)
		draw_rect(Rect2(house_pos + Vector2(7.0, -8.0), Vector2(7.0, 7.0)), Color("#BAE6FD"), true)

		# Two fluffy lollipop trees
		_draw_tree(c + Vector2(26.0, -12.0))
		_draw_tree(c + Vector2(-28.0, -16.0))


func _draw_tree(pos: Vector2) -> void:
	draw_line(pos + Vector2(0.0, 4.0), pos + Vector2(0.0, 18.0), Color("#7C4D34"), 4.0, true)
	draw_circle(pos, 12.0, Color("#4D9B4A"))
	draw_arc(pos, 12.0, 0.0, TAU, 18, ROAD_OUTLINE, 2.0, true)


func _draw_roads_by_elevation() -> void:
	for tier in range(3):
		# Pass 1: Bridge shadows & pillars for elevated tiers
		if tier > 0:
			for s_var in strokes:
				var s: RoadStroke = s_var
				_draw_stroke_tier_shadow(s, tier)

		# Pass 2: Concrete bridge decks / road outlines
		for s_var in strokes:
			var s: RoadStroke = s_var
			_draw_stroke_tier_body(s, tier, true)

		# Pass 3: Asphalt surface + chevrons + hover erase highlight
		for s_var in strokes:
			var s: RoadStroke = s_var
			_draw_stroke_tier_body(s, tier, false)


func _draw_stroke_tier_shadow(s: RoadStroke, tier: int) -> void:
	for i in range(s.points.size() - 1):
		var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
		var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
		var avg := 0.5 * (e0 + e1)
		if roundi(avg) != tier or avg <= 0.15:
			continue
		var offset := Vector2(5.0, 7.0) * avg
		draw_line(s.points[i] + offset, s.points[i + 1] + offset, BRIDGE_SHADOW, 26.0, true)
		if i % 4 == 0:
			draw_line(s.points[i], s.points[i] + Vector2(0.0, 7.0 * avg), Color("#8B8476"), 4.0, true)


func _draw_stroke_tier_body(s: RoadStroke, tier: int, outline_pass: bool) -> void:
	var is_hovered_erase := (is_editing and tool_mode == "erase" and hover_erase_id == s.id and not s.is_fixed)
	var dist_accum := 0.0

	for i in range(s.points.size() - 1):
		var p0 := s.points[i]
		var p1 := s.points[i + 1]
		var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
		var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
		var avg := 0.5 * (e0 + e1)
		if roundi(avg) != tier:
			continue

		if outline_pass:
			if avg > 0.2:
				draw_line(p0, p1, ROAD_OUTLINE, 28.0, true)
				draw_line(p0, p1, BRIDGE_DECK, 24.0, true)
			else:
				draw_line(p0, p1, ROAD_OUTLINE, 23.0, true)
			if is_hovered_erase:
				draw_line(p0, p1, ERASE_HIGHLIGHT, 30.0, true)
		else:
			var fill_col := ROAD_FILL
			if is_hovered_erase:
				fill_col = Color("#9F1239")
			draw_line(p0, p1, fill_col, 18.0, true)
			if s.is_fixed:
				var term_col := level.get_color(s.color_id)
				draw_line(p0, p1, term_col.lerp(ROAD_FILL, 0.45), 14.0, true)

			var seg_len := p0.distance_to(p1)
			dist_accum += seg_len
			if dist_accum >= 44.0 or (i == 0 and seg_len >= 10.0):
				dist_accum = 0.0
				var mid := p0.lerp(p1, 0.5)
				var dir := (p1 - p0).normalized()
				_draw_chevron(mid, dir, Color(1, 1, 1, 0.65), 4.5)


func _draw_terminal_badges() -> void:
	for term in level.terminals:
		var pts: PackedVector2Array = term["points"]
		var col := level.get_color(str(term["color_id"]))
		var is_in := (str(term["type"]) == "in")
		var tip := pts[-1] if is_in else pts[0]
		var outer := pts[0] if is_in else pts[-1]
		var dir := (pts[1] - pts[0]).normalized()

		# Bold directional arrow on stub
		_draw_chevron(outer.lerp(tip, 0.5), dir, col, 7.5)

		# Connection anchor ring at inner end
		draw_circle(tip, 6.5, Color("#FFFDF7"))
		draw_arc(tip, 6.5, 0.0, TAU, 16, col, 3.0, true)

		# Colored pill badge at screen border (kept clear of top/bottom HUD bars)
		var badge_pos := outer - dir * 16.0 if is_in else outer + dir * 16.0
		if absf(dir.y) > 0.5:
			badge_pos.x += 26.0 if outer.x > 640.0 else -26.0
			badge_pos.y = clampf(outer.y + (18.0 if outer.y < 360.0 else -18.0), 74.0, 626.0)
		else:
			badge_pos.x = clampf(badge_pos.x, 20.0, 1260.0)
			badge_pos.y = clampf(badge_pos.y, 74.0, 626.0)
		draw_circle(badge_pos, 13.0, col)
		draw_arc(badge_pos, 13.0, 0.0, TAU, 18, ROAD_OUTLINE, 2.2, true)
		var label := str(term["label"])
		var font := ThemeDB.fallback_font
		draw_string(font, badge_pos + Vector2(-5.0, 5.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)


func _draw_editor_overlays() -> void:
	# Active preview stroke
	var prev_pts: PackedVector2Array = preview.get("points", PackedVector2Array())
	if prev_pts.size() >= 2:
		var valid := bool(preview.get("valid", true))
		var col := Color(0.18, 0.62, 0.56, 0.72) if valid else Color(0.92, 0.24, 0.28, 0.75)
		var elevs: PackedFloat32Array = preview.get("elevations", PackedFloat32Array())
		for i in range(prev_pts.size() - 1):
			var e := elevs[i] if i < elevs.size() else float(target_elevation)
			var w := 22.0 if e > 0.2 else 18.0
			draw_line(prev_pts[i], prev_pts[i + 1], col, w, true)
			if i % 3 == 0:
				var dir := (prev_pts[i + 1] - prev_pts[i]).normalized()
				_draw_chevron(prev_pts[i].lerp(prev_pts[i + 1], 0.5), dir, Color.WHITE, 4.0)

	# Snap waypoints pins
	for i in range(snap_waypoints.size()):
		var wp := snap_waypoints[i]
		draw_circle(wp, 7.0, Color("#FBBF24"))
		draw_arc(wp, 7.0, 0.0, TAU, 16, ROAD_OUTLINE, 2.2, true)

	# Magnetic snap ring at cursor
	if bool(snap_target.get("snapped", false)):
		var sp: Vector2 = snap_target["pos"]
		draw_arc(sp, 14.0, 0.0, TAU, 24, Color("#0EA5E9"), 2.5, true)

	# Cursor mode/elevation pill
	if level.play_rect.grow(30.0).has_point(mouse_pos):
		var tag := "Gomme" if tool_mode == "erase" else _elev_label(target_elevation)
		var tag_col := Color("#F43F5E") if tool_mode == "erase" else _elev_color(target_elevation)
		var pill_pos := mouse_pos + Vector2(14.0, -24.0)
		var box := Rect2(pill_pos, Vector2(58.0, 22.0))
		draw_rect(box, tag_col, true)
		draw_rect(box, ROAD_OUTLINE, false, 1.5)
		draw_string(ThemeDB.fallback_font, pill_pos + Vector2(7.0, 15.0), tag, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func _draw_cars() -> void:
	var sorted_cars := sim.cars.duplicate()
	sorted_cars.sort_custom(func(a, b): return float(a["elevation"]) < float(b["elevation"]))

	for car in sorted_cars:
		var pos: Vector2 = car["pos"]
		var ang := float(car["angle"])
		var elev := float(car["elevation"])
		var col: Color = car["color"]

		# Drop shadow
		var sh_off := Vector2(2.0 + elev * 3.0, 3.0 + elev * 4.0)
		_draw_rotated_box(pos + sh_off, ang, Vector2(15.0, 9.0), Color(0, 0, 0, 0.22))

		# Car body
		_draw_rotated_box(pos, ang, Vector2(15.0, 9.5), ROAD_OUTLINE)
		_draw_rotated_box(pos, ang, Vector2(12.5, 7.0), col)

		# Windshield
		var fwd := Vector2.from_angle(ang)
		_draw_rotated_box(pos + fwd * 2.2, ang, Vector2(3.5, 5.4), Color("#E0F2FE"))

		# Brake lights
		if bool(car["braking"]):
			var perp := Vector2(-fwd.y, fwd.x)
			draw_circle(pos - fwd * 5.8 + perp * 2.2, 1.5, Color("#FF2E2E"))
			draw_circle(pos - fwd * 5.8 - perp * 2.2, 1.5, Color("#FF2E2E"))

		# Warning bubble if stuck for a while
		if bool(car["jammed"]) or float(car["wait_time"]) > 2.5:
			var bubble_pos := pos + Vector2(0.0, -16.0)
			draw_circle(bubble_pos, 7.5, Color("#EF4444"))
			draw_arc(bubble_pos, 7.5, 0.0, TAU, 14, Color.WHITE, 1.5, true)
			draw_string(ThemeDB.fallback_font, bubble_pos + Vector2(-2.0, 4.0), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


func _draw_rotated_box(center: Vector2, angle: float, size: Vector2, color: Color) -> void:
	var hx := size.x * 0.5
	var hy := size.y * 0.5
	var fwd := Vector2.from_angle(angle)
	var right := Vector2(-fwd.y, fwd.x)
	var pts := PackedVector2Array([
		center + fwd * hx - right * hy,
		center + fwd * hx + right * hy,
		center - fwd * hx + right * hy,
		center - fwd * hx - right * hy,
	])
	draw_colored_polygon(pts, color)


func _draw_chevron(center: Vector2, dir: Vector2, col: Color, size: float) -> void:
	var back := -dir
	var perp := Vector2(-dir.y, dir.x)
	var tip := center + dir * size
	var left := center + back * (size * 0.7) + perp * (size * 0.85)
	var right := center + back * (size * 0.7) - perp * (size * 0.85)
	draw_polyline(PackedVector2Array([left, tip, right]), col, 2.2, true)


func _subdivide_polyline(pts: PackedVector2Array, step: float) -> PackedVector2Array:
	return PathRouter._resample_polyline(pts, step)


func _wobble_polyline(pts: PackedVector2Array, seed_val: int, amp: float, _step: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	out.resize(pts.size())
	for i in range(pts.size()):
		var p := pts[i]
		var wx := sin(float(i * 17 + seed_val) * 0.85) * amp
		var wy := cos(float(i * 23 + seed_val) * 0.75) * amp
		out[i] = p + Vector2(wx, wy)
	return out


func _elev_label(e: int) -> String:
	match e:
		1:
			return "Pont 1"
		2:
			return "Pont 2"
		_:
			return "Sol"


func _elev_color(e: int) -> Color:
	match e:
		1:
			return Color("#0284C7")
		2:
			return Color("#7C3AED")
		_:
			return Color("#334155")
