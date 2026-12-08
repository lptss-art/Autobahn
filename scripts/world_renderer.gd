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
const BRIDGE_1_DECK := Color("#BAE6FD")
const BRIDGE_1_RAIL := Color("#0284C7")
const BRIDGE_2_DECK := Color("#DDD6FE")
const BRIDGE_2_RAIL := Color("#7C3AED")
const RAMP_WALL_1 := Color("#94A3B8")
const BRIDGE_SHADOW := Color(0.12, 0.14, 0.20, 0.28)
const ERASE_HIGHLIGHT := Color("#F43F5E")

var level: LevelData = null
var strokes: Array = []
var sim: TrafficSim = null
var preview: Dictionary = {}
var snap_waypoints: PackedVector2Array = PackedVector2Array()
var snap_target: Dictionary = {}
var hover_erase_id: int = -1
var hover_erase_span: Dictionary = {}
var hovered_terminal_id: String = ""
var show_all_flows: bool = false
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
		_draw_flow_arrows()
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


func _elev_band(avg: float) -> int:
	if avg <= 0.08:
		return 0
	if avg < 0.92:
		return 1
	if avg <= 1.08:
		return 2
	if avg < 1.92:
		return 3
	return 4


func _draw_roads_by_elevation() -> void:
	for band in range(5):
		# Pass 1: Bridge/ramp shadows & pillars
		if band >= 1:
			for s_var in strokes:
				var s: RoadStroke = s_var
				_draw_stroke_band_shadow(s, band)

		# Pass 2: Outlines, bridge decks, and ramp abutment walls
		for s_var in strokes:
			var s: RoadStroke = s_var
			_draw_stroke_band_body(s, band, true)

		# Pass 3: Asphalt surface + directional chevrons
		for s_var in strokes:
			var s: RoadStroke = s_var
			_draw_stroke_band_body(s, band, false)


func _elev_shadow_offset(elev: float) -> Vector2:
	if elev <= 0.0:
		return Vector2.ZERO
	if elev <= 1.0:
		return Vector2(6.0, 9.0) * elev
	return Vector2(6.0, 9.0) + Vector2(7.0, 10.0) * (elev - 1.0)


func _draw_stroke_band_shadow(s: RoadStroke, band: int) -> void:
	var is_ramp := (band == 1 or band == 3)
	if is_ramp:
		for i in range(s.points.size() - 1):
			var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
			var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
			var avg := 0.5 * (e0 + e1)
			if _elev_band(avg) != band:
				continue
			var off0 := _elev_shadow_offset(e0)
			var off1 := _elev_shadow_offset(e1)
			var alpha := clampf(0.10 + avg * 0.14, 0.08, 0.34)
			var sw := 24.0 if band == 1 else 30.0
			draw_line(s.points[i] + off0, s.points[i + 1] + off1, Color(0.12, 0.14, 0.20, alpha), sw, true)
		return

	var run_pts := PackedVector2Array()
	var sh_w := 28.0 if band == 2 else 34.0
	var sh_col := Color(0.12, 0.14, 0.20, 0.26 if band == 2 else 0.34)
	for i in range(s.points.size() - 1):
		var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
		var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
		var avg := 0.5 * (e0 + e1)
		if _elev_band(avg) == band:
			var offset := _elev_shadow_offset(avg)
			if run_pts.is_empty():
				run_pts.append(s.points[i] + offset)
			run_pts.append(s.points[i + 1] + offset)
			if i % 4 == 0:
				var pier_col := Color("#64748B") if band == 2 else Color("#6D28D9")
				draw_line(s.points[i], s.points[i] + offset * 0.9, ROAD_OUTLINE, 6.5, true)
				draw_line(s.points[i], s.points[i] + offset * 0.9, pier_col, 3.8, true)
		else:
			if run_pts.size() >= 2:
				draw_polyline(run_pts, sh_col, sh_w, true)
				draw_circle(run_pts[0], sh_w * 0.5, sh_col)
				draw_circle(run_pts[-1], sh_w * 0.5, sh_col)
			run_pts.clear()
	if run_pts.size() >= 2:
		draw_polyline(run_pts, sh_col, sh_w, true)
		draw_circle(run_pts[0], sh_w * 0.5, sh_col)
		draw_circle(run_pts[-1], sh_w * 0.5, sh_col)


func _draw_stroke_band_body(s: RoadStroke, band: int, outline_pass: bool) -> void:
	var is_ramp := (band == 1 or band == 3)
	var dist_accum := 0.0
	var run_pts := PackedVector2Array()

	for i in range(s.points.size() - 1):
		var p0 := s.points[i]
		var p1 := s.points[i + 1]
		var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
		var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
		var avg := 0.5 * (e0 + e1)
		if _elev_band(avg) == band:
			if outline_pass and is_ramp:
				var local_t := clampf(avg - float(floori(avg)), 0.0, 1.0)
				var base_out := 23.0 if band == 1 else 33.0
				var top_out := 33.0 if band == 1 else 37.0
				var out_w := lerpf(base_out, top_out, local_t)
				var wall_w := lerpf(base_out - 3.0, top_out - 4.0, local_t)
				var wall_col := RAMP_WALL_1.lerp(BRIDGE_1_RAIL, local_t) if band == 1 else BRIDGE_1_RAIL.lerp(BRIDGE_2_RAIL, local_t)
				var deck_w := lerpf(19.0, 26.0 if band == 1 else 30.0, local_t)
				var deck_col := Color("#CBD5E1").lerp(BRIDGE_1_DECK, local_t) if band == 1 else BRIDGE_1_DECK.lerp(BRIDGE_2_DECK, local_t)

				draw_line(p0, p1, ROAD_OUTLINE, out_w, true)
				draw_circle(p0, out_w * 0.5, ROAD_OUTLINE)
				draw_circle(p1, out_w * 0.5, ROAD_OUTLINE)
				draw_line(p0, p1, wall_col, wall_w, true)
				draw_circle(p0, wall_w * 0.5, wall_col)
				draw_circle(p1, wall_w * 0.5, wall_col)
				draw_line(p0, p1, deck_col, deck_w, true)
				draw_circle(p0, deck_w * 0.5, deck_col)
				draw_circle(p1, deck_w * 0.5, deck_col)
				continue

			if run_pts.is_empty():
				run_pts.append(p0)
			run_pts.append(p1)

			if not outline_pass:
				if is_ramp:
					# Draw uphill slope chevron markings ON TOP of asphalt after flushing or per segment below
					pass
				else:
					var seg_len := p0.distance_to(p1)
					dist_accum += seg_len
					if dist_accum >= 44.0 or (i == 0 and seg_len >= 10.0):
						dist_accum = 0.0
						var mid := p0.lerp(p1, 0.5)
						var dir := (p1 - p0).normalized()
						_draw_chevron(mid, dir, Color(1, 1, 1, 0.65), 4.5)
		else:
			_flush_band_run(s, run_pts, band, outline_pass)
			run_pts.clear()

	_flush_band_run(s, run_pts, band, outline_pass)

	# Pass 3 overlays drawn cleanly on top of asphalt: uphill slope bars for ramps & guardrail post dots for bridges
	if not outline_pass:
		if is_ramp:
			for i in range(s.points.size() - 1):
				var p0 := s.points[i]
				var p1 := s.points[i + 1]
				var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
				var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
				var avg := 0.5 * (e0 + e1)
				if _elev_band(avg) != band:
					continue
				var local_t := clampf(avg - float(floori(avg)), 0.0, 1.0)
				var dir := (p1 - p0).normalized()
				var uphill_dir := dir if e1 >= e0 else -dir
				var mid := p0.lerp(p1, 0.5)
				var bar_col := BRIDGE_1_DECK if band == 1 else BRIDGE_2_DECK
				_draw_chevron(mid, uphill_dir, Color(bar_col.r, bar_col.g, bar_col.b, 0.92), 5.5)
				var perp := Vector2(-dir.y, dir.x)
				var rail_off := lerpf(10.0, 14.0 if band == 1 else 16.0, local_t)
				draw_circle(mid + perp * rail_off, 1.8, Color.WHITE)
				draw_circle(mid - perp * rail_off, 1.8, Color.WHITE)
		elif band == 2 or band == 4:
			var post_off := 13.8 if band == 2 else 15.8
			for i in range(0, s.points.size() - 1, 2):
				var p0 := s.points[i]
				var p1 := s.points[i + 1]
				var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
				var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
				if _elev_band(0.5 * (e0 + e1)) != band:
					continue
				var dir := (p1 - p0).normalized()
				var perp := Vector2(-dir.y, dir.x)
				var mid := p0.lerp(p1, 0.5)
				draw_circle(mid + perp * post_off, 2.0, Color.WHITE)
				draw_circle(mid - perp * post_off, 2.0, Color.WHITE)
				if band == 4:
					draw_circle(mid + perp * (post_off - 2.6), 1.4, BRIDGE_2_DECK)
					draw_circle(mid - perp * (post_off - 2.6), 1.4, BRIDGE_2_DECK)


func _flush_band_run(s: RoadStroke, run_pts: PackedVector2Array, band: int, outline_pass: bool) -> void:
	if run_pts.size() < 2:
		return
	if outline_pass:
		var out_w := 23.0
		if band == 2:
			out_w = 33.0
		elif band == 4:
			out_w = 37.0
		draw_polyline(run_pts, ROAD_OUTLINE, out_w, true)
		draw_circle(run_pts[0], out_w * 0.5, ROAD_OUTLINE)
		draw_circle(run_pts[-1], out_w * 0.5, ROAD_OUTLINE)
		if band == 2 or band == 4:
			var rail_w := 30.0 if band == 2 else 34.0
			var rail_col := BRIDGE_1_RAIL if band == 2 else BRIDGE_2_RAIL
			draw_polyline(run_pts, rail_col, rail_w, true)
			draw_circle(run_pts[0], rail_w * 0.5, rail_col)
			draw_circle(run_pts[-1], rail_w * 0.5, rail_col)

			var deck_w := 24.5 if band == 2 else 28.0
			var deck_col := BRIDGE_1_DECK if band == 2 else BRIDGE_2_DECK
			draw_polyline(run_pts, deck_col, deck_w, true)
			draw_circle(run_pts[0], deck_w * 0.5, deck_col)
			draw_circle(run_pts[-1], deck_w * 0.5, deck_col)
	else:
		draw_polyline(run_pts, ROAD_FILL, 18.0, true)
		draw_circle(run_pts[0], 9.0, ROAD_FILL)
		draw_circle(run_pts[-1], 9.0, ROAD_FILL)
		if s.is_fixed:
			var term_col := level.get_color(s.color_id)
			var inner_col := term_col.lerp(ROAD_FILL, 0.45)
			draw_polyline(run_pts, inner_col, 14.0, true)
			draw_circle(run_pts[0], 7.0, inner_col)
			draw_circle(run_pts[-1], 7.0, inner_col)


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

		# Mini proportional traffic demand bar beside each IN terminal
		if is_in:
			var flows: Dictionary = term.get("flows", {})
			if not flows.is_empty():
				var bar_w := 44.0
				var bar_h := 9.0
				var bar_pos := Vector2.ZERO
				if absf(dir.y) > 0.5:
					var side_x := 16.0 if outer.x > 640.0 else -(bar_w + 16.0)
					var stub_mid_y := outer.lerp(tip, 0.5).y
					bar_pos = Vector2(outer.x + side_x, stub_mid_y + (12.0 if outer.y < 360.0 else -20.0))
				else:
					var y_off := 18.0 if outer.x < 640.0 else -(18.0 + bar_h)
					var x_start := tip.x - bar_w - 8.0 if outer.x < 640.0 else tip.x + 8.0
					bar_pos = Vector2(x_start, outer.y + y_off)
				var x_cur := bar_pos.x
				for fk in flows.keys():
					var w := float(flows[fk])
					var seg_w := bar_w * w
					var fcol := level.get_color(str(fk))
					draw_rect(Rect2(Vector2(x_cur, bar_pos.y), Vector2(seg_w, bar_h)), fcol, true)
					x_cur += seg_w
				draw_rect(Rect2(bar_pos, Vector2(bar_w, bar_h)), ROAD_OUTLINE, false, 1.8)


func _draw_flow_arrows() -> void:
	for term in level.terminals:
		if str(term["type"]) != "in":
			continue
		var tid := str(term["id"])
		if not show_all_flows and hovered_terminal_id != tid:
			continue
		var flows: Dictionary = term.get("flows", {})
		if flows.is_empty():
			continue

		var in_pts: PackedVector2Array = term["points"]
		var in_tip := in_pts[-1]
		var in_dir := (in_pts[-1] - in_pts[0]).normalized()
		var flow_idx := 0
		for target_color_var in flows.keys():
			var target_color := str(target_color_var)
			var weight := float(flows[target_color_var])
			if weight <= 0.0:
				continue
			var out_term := level.get_out_terminal_for_color(target_color)
			if out_term.is_empty():
				continue
			var out_pts: PackedVector2Array = out_term["points"]
			var out_tip := out_pts[0]
			var col := level.get_color(target_color)

			var chord := out_tip - in_tip
			var perp := Vector2(-chord.y, chord.x).normalized()
			var curve_sign := -1.0 if (flow_idx % 2 == 0) else 1.0
			var ctrl := in_tip.lerp(out_tip, 0.5) + in_dir * 75.0 + perp * (48.0 * curve_sign)

			var curve_pts := PackedVector2Array()
			var steps := 24
			for s in range(steps + 1):
				var t := float(s) / float(steps)
				var a := in_tip.lerp(ctrl, t)
				var b := ctrl.lerp(out_tip, t)
				curve_pts.append(a.lerp(b, t))

			var line_w := lerpf(4.0, 14.0, weight)
			draw_polyline(curve_pts, Color(col.r, col.g, col.b, 0.36), line_w, true)

			var tip_idx := curve_pts.size() - 2
			var arrow_dir := (curve_pts[tip_idx + 1] - curve_pts[tip_idx]).normalized()
			_draw_chevron(curve_pts[tip_idx], arrow_dir, Color(col.r, col.g, col.b, 0.85), 6.5 + weight * 4.0)

			var label_pt := curve_pts[int(steps * 0.36)]
			var pct_text := "%d%%" % roundi(weight * 100.0)
			var box := Rect2(label_pt - Vector2(18.0, 10.0), Vector2(36.0, 19.0))
			draw_rect(box, Color("#FFFDF7"), true)
			draw_rect(box, col, false, 2.0)
			draw_string(ThemeDB.fallback_font, label_pt + Vector2(-12.0, 4.0), pct_text, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, ROAD_OUTLINE)
			flow_idx += 1


func _draw_editor_overlays() -> void:
	# Intersection-to-intersection erase span highlight
	if tool_mode == "erase" and bool(hover_erase_span.get("found", false)):
		var span_pts: PackedVector2Array = hover_erase_span["points"]
		if span_pts.size() >= 2:
			draw_polyline(span_pts, ERASE_HIGHLIGHT, 28.0, true)
			draw_polyline(span_pts, Color("#9F1239"), 18.0, true)
			draw_circle(span_pts[0], 7.0, ERASE_HIGHLIGHT)
			draw_circle(span_pts[-1], 7.0, ERASE_HIGHLIGHT)
			draw_arc(span_pts[0], 7.0, 0.0, TAU, 14, Color.WHITE, 2.0, true)
			draw_arc(span_pts[-1], 7.0, 0.0, TAU, 14, Color.WHITE, 2.0, true)

	# Active preview stroke (differentiating ground, ramps, Pont 1, and Pont 2)
	var prev_pts: PackedVector2Array = preview.get("points", PackedVector2Array())
	if prev_pts.size() >= 2:
		var valid := bool(preview.get("valid", true))
		var col := Color(0.18, 0.62, 0.56, 0.72) if valid else Color(0.92, 0.24, 0.28, 0.75)
		var prev_elevs: PackedFloat32Array = preview.get("elevations", PackedFloat32Array())
		for i in range(prev_pts.size() - 1):
			var e0 := prev_elevs[i] if i < prev_elevs.size() else float(target_elevation)
			var e1 := prev_elevs[i + 1] if (i + 1) < prev_elevs.size() else e0
			var band := _elev_band(0.5 * (e0 + e1))
			if band == 2:
				draw_line(prev_pts[i], prev_pts[i + 1], Color(BRIDGE_1_RAIL.r, BRIDGE_1_RAIL.g, BRIDGE_1_RAIL.b, 0.85), 29.0, true)
			elif band == 4:
				draw_line(prev_pts[i], prev_pts[i + 1], Color(BRIDGE_2_RAIL.r, BRIDGE_2_RAIL.g, BRIDGE_2_RAIL.b, 0.85), 33.0, true)
			elif band == 1 or band == 3:
				var rcol := BRIDGE_1_RAIL if band == 1 else BRIDGE_2_RAIL
				draw_line(prev_pts[i], prev_pts[i + 1], Color(rcol.r, rcol.g, rcol.b, 0.55), 24.0, true)
		draw_polyline(prev_pts, col, 18.0, true)
		draw_circle(prev_pts[0], 9.0, col)
		draw_circle(prev_pts[-1], 9.0, col)
		for i in range(prev_pts.size() - 1):
			var e0 := prev_elevs[i] if i < prev_elevs.size() else float(target_elevation)
			var e1 := prev_elevs[i + 1] if (i + 1) < prev_elevs.size() else e0
			var band := _elev_band(0.5 * (e0 + e1))
			if band == 1 or band == 3:
				var dir := (prev_pts[i + 1] - prev_pts[i]).normalized()
				var up_dir := dir if e1 >= e0 else -dir
				_draw_chevron(prev_pts[i].lerp(prev_pts[i + 1], 0.5), up_dir, Color("#FEF08A"), 5.0)
			elif i % 3 == 0:
				var dir := (prev_pts[i + 1] - prev_pts[i]).normalized()
				_draw_chevron(prev_pts[i].lerp(prev_pts[i + 1], 0.5), dir, Color.WHITE, 4.0)

		var bad_pts: PackedVector2Array = preview.get("invalid_points", PackedVector2Array())
		for bp in bad_pts:
			draw_circle(bp, 9.5, Color(0.94, 0.27, 0.27, 0.35))
			draw_arc(bp, 9.5, 0.0, TAU, 16, Color("#DC2626"), 2.4, true)
			draw_line(bp + Vector2(-4, -4), bp + Vector2(4, 4), Color("#DC2626"), 2.2, true)
			draw_line(bp + Vector2(-4, 4), bp + Vector2(4, -4), Color("#DC2626"), 2.2, true)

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
