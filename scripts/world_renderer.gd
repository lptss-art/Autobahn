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
var missing_pairs: Array[Dictionary] = []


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
	_draw_roads_and_cars_by_elevation()
	_draw_terminal_border_badges()

	if is_editing:
		_draw_flow_arrows()
		_draw_editor_overlays()

	if sim != null and not sim.cars.is_empty():
		_draw_car_jam_bubbles()

	_draw_diagnostic_overlays()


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
		if str(obs.get("kind", "solid")) == "building":
			continue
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


func _draw_roads_and_cars_by_elevation() -> void:
	var has_cars := (sim != null and not sim.cars.is_empty())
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

		# Terminal stub chevrons & anchor rings sit on ground (band 0) underneath bridges
		if band == 0:
			_draw_terminal_stub_markings()

		# Pass 4: Cars belonging to this elevation band so lower traffic passes UNDER bridges
		if has_cars:
			_draw_cars_for_band(band)


func _elev_shadow_offset(elev: float) -> Vector2:
	if elev <= 0.0:
		return Vector2.ZERO
	if elev <= 1.0:
		return Vector2(6.0, 9.0) * elev
	return Vector2(6.0, 9.0) + Vector2(7.0, 10.0) * (elev - 1.0)


func _draw_stroke_band_shadow(s: RoadStroke, band: int) -> void:
	if s.points.size() < 2:
		return
	var perps := _compute_vertex_perps(s.points)
	for i in range(s.points.size() - 1):
		var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
		var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
		var avg := 0.5 * (e0 + e1)
		if _elev_band(avg) != band:
			continue
		var p0 := s.points[i] + _elev_shadow_offset(e0)
		var p1 := s.points[i + 1] + _elev_shadow_offset(e1)
		var hw0 := lerpf(13.0, 19.0, clampf(e0 * 0.5, 0.0, 1.0))
		var hw1 := lerpf(13.0, 19.0, clampf(e1 * 0.5, 0.0, 1.0))
		var a0 := clampf(e0 * 0.24, 0.0, 0.34)
		var a1 := clampf(e1 * 0.24, 0.0, 0.34)
		var c0 := Color(0.12, 0.14, 0.20, a0)
		var c1 := Color(0.12, 0.14, 0.20, a1)
		_draw_quad_segment(p0, p1, perps[i], perps[i + 1], hw0, hw1, c0, c1)

		if (band == 2 or band == 4) and i % 4 == 0:
			var pier_col := Color("#64748B") if band == 2 else Color("#6D28D9")
			var off := _elev_shadow_offset(e0)
			draw_line(s.points[i], s.points[i] + off * 0.9, ROAD_OUTLINE, 6.5, true)
			draw_line(s.points[i], s.points[i] + off * 0.9, pier_col, 3.8, true)


func _draw_stroke_band_body(s: RoadStroke, band: int, outline_pass: bool) -> void:
	if s.points.size() < 2:
		return
	var is_ramp := (band == 1 or band == 3)
	var perps := _compute_vertex_perps(s.points)
	var dist_accum := 0.0
	var last_idx := s.points.size() - 1

	for i in range(last_idx):
		var p0 := s.points[i]
		var p1 := s.points[i + 1]
		var e0 := s.elevations[i] if i < s.elevations.size() else 0.0
		var e1 := s.elevations[i + 1] if (i + 1) < s.elevations.size() else e0
		var avg := 0.5 * (e0 + e1)
		if _elev_band(avg) != band:
			continue

		var n0 := perps[i]
		var n1 := perps[i + 1]

		if outline_pass:
			var out0 := _outer_half_width(e0)
			var out1 := _outer_half_width(e1)
			_draw_quad_segment(p0, p1, n0, n1, out0, out1, ROAD_OUTLINE, ROAD_OUTLINE)
			if i == 0:
				draw_circle(p0, out0, ROAD_OUTLINE)
			if i + 1 == last_idx:
				draw_circle(p1, out1, ROAD_OUTLINE)

			if band >= 1:
				var rail0 := _rail_half_width(e0)
				var rail1 := _rail_half_width(e1)
				var rc0 := _rail_color(e0)
				var rc1 := _rail_color(e1)
				_draw_quad_segment(p0, p1, n0, n1, rail0, rail1, rc0, rc1)
				if i == 0:
					draw_circle(p0, rail0, rc0)
				if i + 1 == last_idx:
					draw_circle(p1, rail1, rc1)

				var deck0 := _deck_half_width(e0)
				var deck1 := _deck_half_width(e1)
				var dc0 := _deck_color(e0)
				var dc1 := _deck_color(e1)
				_draw_quad_segment(p0, p1, n0, n1, deck0, deck1, dc0, dc1)
				if i == 0:
					draw_circle(p0, deck0, dc0)
				if i + 1 == last_idx:
					draw_circle(p1, deck1, dc1)

				# Subtle side slope tick marks on ramp bevels (every 2nd segment)
				if is_ramp and i % 2 == 0:
					var mid := p0.lerp(p1, 0.5)
					var dir := (p1 - p0).normalized()
					var perp := Vector2(-dir.y, dir.x)
					var inner_r := lerpf(deck0, deck1, 0.5) - 0.5
					var outer_r := lerpf(rail0, rail1, 0.5) + 0.5
					var tick_col := Color(1, 1, 1, 0.72)
					draw_line(mid + perp * inner_r, mid + perp * outer_r, tick_col, 1.8, true)
					draw_line(mid - perp * inner_r, mid - perp * outer_r, tick_col, 1.8, true)
		else:
			_draw_quad_segment(p0, p1, n0, n1, 11.5, 11.5, ROAD_FILL, ROAD_FILL)
			if i == 0:
				draw_circle(p0, 11.5, ROAD_FILL)
			if i + 1 == last_idx:
				draw_circle(p1, 11.5, ROAD_FILL)

			if s.is_fixed:
				var term_col := level.get_color(s.color_id)
				var inner_col := term_col.lerp(ROAD_FILL, 0.45)
				_draw_quad_segment(p0, p1, n0, n1, 8.5, 8.5, inner_col, inner_col)
				if i == 0:
					draw_circle(p0, 8.5, inner_col)
				if i + 1 == last_idx:
					draw_circle(p1, 8.5, inner_col)

			# Crisp directional arrows across all bands (Ground, Ramps, Pont 1, Pont 2)
			var seg_len := p0.distance_to(p1)
			dist_accum += seg_len
			if dist_accum >= 44.0 or (i == 0 and seg_len >= 10.0):
				dist_accum = 0.0
				var mid := p0.lerp(p1, 0.5)
				var dir := (p1 - p0).normalized()
				_draw_dir_arrow(mid, dir, Color(1.0, 1.0, 1.0, 0.82), 5.8)

			# Bridge guardrail post dots
			if (band == 2 or band == 4) and i % 2 == 0:
				var dir := (p1 - p0).normalized()
				var perp := Vector2(-dir.y, dir.x)
				var mid := p0.lerp(p1, 0.5)
				var post_off := 15.8 if band == 2 else 18.1
				draw_circle(mid + perp * post_off, 2.0, Color.WHITE)
				draw_circle(mid - perp * post_off, 2.0, Color.WHITE)
				if band == 4:
					draw_circle(mid + perp * (post_off - 2.6), 1.4, BRIDGE_2_DECK)
					draw_circle(mid - perp * (post_off - 2.6), 1.4, BRIDGE_2_DECK)


func _outer_half_width(e: float) -> float:
	if e <= 1.0:
		return lerpf(14.0, 18.5, clampf(e, 0.0, 1.0))
	return lerpf(18.5, 21.0, clampf(e - 1.0, 0.0, 1.0))


func _rail_half_width(e: float) -> float:
	if e <= 1.0:
		return lerpf(12.5, 17.0, clampf(e, 0.0, 1.0))
	return lerpf(17.0, 19.5, clampf(e - 1.0, 0.0, 1.0))


func _deck_half_width(e: float) -> float:
	if e <= 1.0:
		return lerpf(11.5, 14.3, clampf(e, 0.0, 1.0))
	return lerpf(14.3, 16.3, clampf(e - 1.0, 0.0, 1.0))


func _rail_color(e: float) -> Color:
	if e <= 1.0:
		return RAMP_WALL_1.lerp(BRIDGE_1_RAIL, clampf(e, 0.0, 1.0))
	return BRIDGE_1_RAIL.lerp(BRIDGE_2_RAIL, clampf(e - 1.0, 0.0, 1.0))


func _deck_color(e: float) -> Color:
	if e <= 1.0:
		return Color("#CBD5E1").lerp(BRIDGE_1_DECK, clampf(e, 0.0, 1.0))
	return BRIDGE_1_DECK.lerp(BRIDGE_2_DECK, clampf(e - 1.0, 0.0, 1.0))


func _compute_vertex_perps(pts: PackedVector2Array) -> PackedVector2Array:
	var n := pts.size()
	var perps := PackedVector2Array()
	perps.resize(n)
	if n < 2:
		return perps
	for i in range(n):
		var d_prev := (pts[i] - pts[i - 1]).normalized() if i > 0 else (pts[1] - pts[0]).normalized()
		var d_next := (pts[i + 1] - pts[i]).normalized() if i < n - 1 else (pts[n - 1] - pts[n - 2]).normalized()
		var n_prev := Vector2(-d_prev.y, d_prev.x)
		var n_next := Vector2(-d_next.y, d_next.x)
		var avg := n_prev + n_next
		if avg.length_squared() < 0.05:
			perps[i] = n_prev
		else:
			perps[i] = avg.normalized()
	return perps


func _draw_quad_segment(
	p0: Vector2, p1: Vector2,
	n0: Vector2, n1: Vector2,
	hw0: float, hw1: float,
	c0: Color, c1: Color
) -> void:
	var v0 := p0 - n0 * hw0
	var v1 := p1 - n1 * hw1
	var v2 := p1 + n1 * hw1
	var v3 := p0 + n0 * hw0
	var seg_dir := p1 - p0
	if seg_dir.length_squared() < 0.01:
		return
	if (v1 - v0).dot(seg_dir) <= 0.0 or (v2 - v3).dot(seg_dir) <= 0.0:
		draw_line(p0, p1, c0.lerp(c1, 0.5), hw0 + hw1, true)
		return
	draw_polygon(
		PackedVector2Array([v0, v1, v2, v3]),
		PackedColorArray([c0, c1, c1, c0])
	)


func _draw_terminal_stub_markings() -> void:
	for term in level.terminals:
		var pts: PackedVector2Array = term["points"]
		var col := level.get_color(str(term["color_id"]))
		var is_in := (str(term["type"]) == "in")
		var tip := pts[-1] if is_in else pts[0]
		var outer := pts[0] if is_in else pts[-1]
		var dir := (pts[1] - pts[0]).normalized()

		# Bold directional arrow on stub
		_draw_chevron(outer.lerp(tip, 0.5), dir, col, 8.0)

		# Connection anchor ring at inner end
		draw_circle(tip, 7.0, Color("#FFFDF7"))
		draw_arc(tip, 7.0, 0.0, TAU, 16, col, 3.0, true)


func _draw_terminal_border_badges() -> void:
	var drawn_buildings: Array[String] = []
	for term in level.terminals:
		var kind := str(term.get("kind", "border"))
		if kind == "house" or kind == "office":
			var bpos := Vector2(term.get("building_pos", Vector2.ZERO))
			var bkey := "%d_%d" % [roundi(bpos.x), roundi(bpos.y)]
			var first_for_building := not drawn_buildings.has(bkey)
			if first_for_building:
				drawn_buildings.append(bkey)
				_draw_interior_building(term)
			if str(term["type"]) == "in":
				var flows: Dictionary = term.get("flows", {})
				if not flows.is_empty():
					_draw_flow_bar(bpos + Vector2(-22.0, 26.0), 44.0, 9.0, flows)
			continue

		var pts: PackedVector2Array = term["points"]
		var col := level.get_color(str(term["color_id"]))
		var is_in := (str(term["type"]) == "in")
		var tip := pts[-1] if is_in else pts[0]
		var outer := pts[0] if is_in else pts[-1]
		var dir := (pts[1] - pts[0]).normalized()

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
				_draw_flow_bar(bar_pos, bar_w, bar_h, flows)


func _draw_flow_bar(bar_pos: Vector2, bar_w: float, bar_h: float, flows: Dictionary) -> void:
	var x_cur := bar_pos.x
	for fk in flows.keys():
		var w := float(flows[fk])
		var seg_w := bar_w * w
		var fcol := level.get_color(str(fk))
		draw_rect(Rect2(Vector2(x_cur, bar_pos.y), Vector2(seg_w, bar_h)), fcol, true)
		x_cur += seg_w
	draw_rect(Rect2(bar_pos, Vector2(bar_w, bar_h)), ROAD_OUTLINE, false, 1.8)


func _draw_interior_building(term: Dictionary) -> void:
	var bpos := Vector2(term.get("building_pos", Vector2.ZERO))
	var kind := str(term.get("kind", "house"))
	var col := level.get_color(str(term["color_id"]))
	var label := str(term.get("label", ""))
	var font := ThemeDB.fallback_font

	if kind == "house":
		# Soft lawn pad + cozy cottage
		draw_circle(bpos + Vector2(0.0, 2.0), 22.0, Color("#D8E8C8"))
		draw_arc(bpos + Vector2(0.0, 2.0), 22.0, 0.0, TAU, 20, Color("#88B372"), 1.6, true)
		var wall := Rect2(bpos + Vector2(-14.0, -8.0), Vector2(28.0, 20.0))
		draw_rect(wall, Color("#FFF7E6"), true)
		draw_rect(wall, ROAD_OUTLINE, false, 2.2)
		var roof := PackedVector2Array([
			bpos + Vector2(-18.0, -7.0),
			bpos + Vector2(0.0, -23.0),
			bpos + Vector2(18.0, -7.0),
		])
		draw_colored_polygon(roof, Color("#D97757"))
		draw_polyline(PackedVector2Array([roof[0], roof[1], roof[2], roof[0]]), ROAD_OUTLINE, 2.2, true)
		draw_rect(Rect2(bpos + Vector2(-4.0, 2.0), Vector2(8.0, 10.0)), Color("#7C4D34"), true)
		draw_rect(Rect2(bpos + Vector2(5.5, -4.0), Vector2(5.5, 5.5)), Color("#BAE6FD"), true)
		var tag := Rect2(bpos + Vector2(-13.0, -34.0), Vector2(26.0, 14.0))
		draw_rect(tag, Color("#FFFDF7"), true)
		draw_rect(tag, ROAD_OUTLINE, false, 1.4)
		draw_string(font, tag.position + Vector2(4.0, 11.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color("#7C2D12"))
	else:
		# Enterprise / Factory / Port block
		draw_circle(bpos + Vector2(2.0, 3.0), 25.0, Color(0.12, 0.14, 0.20, 0.14))
		var body := Rect2(bpos + Vector2(-19.0, -16.0), Vector2(38.0, 32.0))
		draw_rect(body, Color("#F8FAFC"), true)
		draw_rect(body, ROAD_OUTLINE, false, 2.4)
		var band := Rect2(bpos + Vector2(-19.0, -16.0), Vector2(38.0, 11.0))
		draw_rect(band, col, true)
		draw_rect(band, ROAD_OUTLINE, false, 2.0)
		for wx in [-12.0, -2.5, 7.0]:
			for wy in [-1.0, 7.0]:
				draw_rect(Rect2(bpos + Vector2(wx, wy), Vector2(5.5, 5.0)), Color("#CBD5E1"), true)
		var badge_c := bpos + Vector2(0.0, -24.0)
		draw_circle(badge_c, 11.5, col)
		draw_arc(badge_c, 11.5, 0.0, TAU, 16, ROAD_OUTLINE, 2.0, true)
		draw_string(font, badge_c + Vector2(-7.5, 4.0), label, HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color.WHITE)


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
			var chord_scale := clampf(chord.length() / 320.0, 0.25, 1.0)
			var perp := Vector2(-chord.y, chord.x).normalized()
			var curve_sign := -1.0 if (flow_idx % 2 == 0) else 1.0
			var ctrl := in_tip.lerp(out_tip, 0.5) + in_dir * (75.0 * chord_scale) + perp * (48.0 * chord_scale * curve_sign)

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
			draw_polyline(span_pts, ERASE_HIGHLIGHT, 31.0, true)
			draw_polyline(span_pts, Color("#9F1239"), 21.0, true)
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
		var p_perps := _compute_vertex_perps(prev_pts)
		for i in range(prev_pts.size() - 1):
			var e0 := prev_elevs[i] if i < prev_elevs.size() else float(target_elevation)
			var e1 := prev_elevs[i + 1] if (i + 1) < prev_elevs.size() else e0
			if e0 > 0.05 or e1 > 0.05:
				var hw0 := _rail_half_width(e0)
				var hw1 := _rail_half_width(e1)
				var rc0 := _rail_color(e0)
				var rc1 := _rail_color(e1)
				rc0.a = 0.78
				rc1.a = 0.78
				_draw_quad_segment(prev_pts[i], prev_pts[i + 1], p_perps[i], p_perps[i + 1], hw0, hw1, rc0, rc1)
		draw_polyline(prev_pts, col, 23.0, true)
		draw_circle(prev_pts[0], 11.5, col)
		draw_circle(prev_pts[-1], 11.5, col)
		for i in range(0, prev_pts.size() - 1, 3):
			var dir := (prev_pts[i + 1] - prev_pts[i]).normalized()
			_draw_dir_arrow(prev_pts[i].lerp(prev_pts[i + 1], 0.5), dir, Color(1, 1, 1, 0.85), 5.0)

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


func _draw_cars_for_band(band: int) -> void:
	var band_cars: Array[Dictionary] = []
	for car in sim.cars:
		if _elev_band(float(car["elevation"])) == band:
			band_cars.append(car)
	if band_cars.is_empty():
		return
	band_cars.sort_custom(func(a, b): return float(a["elevation"]) < float(b["elevation"]))
	for car in band_cars:
		_draw_car_body(car)


func _draw_car_body(car: Dictionary) -> void:
	var pos: Vector2 = car["pos"]
	var ang := float(car["angle"])
	var elev := float(car["elevation"])
	var col: Color = car["color"]

	# Drop shadow
	var sh_off := Vector2(3.0 + elev * 3.8, 4.0 + elev * 4.8)
	_draw_rotated_box(pos + sh_off, ang, Vector2(27.0, 16.0), Color(0, 0, 0, 0.24))

	# Car body (chunky toy-car silhouette, ~27 x 16.5 px)
	_draw_rotated_box(pos, ang, Vector2(27.0, 16.5), ROAD_OUTLINE)
	_draw_rotated_box(pos, ang, Vector2(23.6, 13.2), col)

	# Front windshield & subtle rear window
	var fwd := Vector2.from_angle(ang)
	_draw_rotated_box(pos + fwd * 4.2, ang, Vector2(6.4, 10.2), Color("#E0F2FE"))
	_draw_rotated_box(pos - fwd * 5.6, ang, Vector2(3.2, 9.2), Color(0.85, 0.94, 1.0, 0.7))

	# Brake lights
	if bool(car["braking"]):
		var perp := Vector2(-fwd.y, fwd.x)
		draw_circle(pos - fwd * 10.6 + perp * 4.2, 2.6, Color("#FF2E2E"))
		draw_circle(pos - fwd * 10.6 - perp * 4.2, 2.6, Color("#FF2E2E"))


func _draw_car_jam_bubbles() -> void:
	for car in sim.cars:
		if bool(car["jammed"]) or float(car.get("stuck_time", car.get("wait_time", 0.0))) > 5.0:
			var pos: Vector2 = car["pos"]
			var bubble_pos := pos + Vector2(0.0, -22.0)
			draw_circle(bubble_pos, 9.0, Color("#EF4444"))
			draw_arc(bubble_pos, 9.0, 0.0, TAU, 14, Color.WHITE, 1.8, true)
			draw_string(ThemeDB.fallback_font, bubble_pos + Vector2(-2.2, 4.5), "!", HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color.WHITE)


func _draw_diagnostic_overlays() -> void:
	if sim == null or sim.state != TrafficSim.State.JAMMED:
		return
	var font := ThemeDB.fallback_font
	if sim.fail_kind == "unconnected":
		for pair in sim.fail_missing_pairs:
			var from_pos: Vector2 = pair["from_pos"]
			var to_pos: Vector2 = pair["to_pos"]
			var to_col := level.get_color(str(pair["to_color"]))
			var line_col := Color(to_col.r, to_col.g, to_col.b, 0.85)
			draw_dashed_line(from_pos, to_pos, Color("#DC2626"), 3.5, 10.0)
			draw_dashed_line(from_pos, to_pos, line_col, 2.0, 10.0)
			var dir := (to_pos - from_pos).normalized()
			if dir.length_squared() > 0.5:
				var tip_pt := from_pos.lerp(to_pos, 0.85)
				_draw_dir_arrow(tip_pt, dir, Color("#DC2626"), 7.5)
			draw_arc(from_pos, 14.0, 0.0, TAU, 20, Color("#DC2626"), 3.0, true)
			draw_arc(to_pos, 14.0, 0.0, TAU, 20, Color("#D97706"), 3.0, true)
			var pill_pos := from_pos + Vector2(-34.0, -28.0)
			var box := Rect2(pill_pos, Vector2(68.0, 20.0))
			draw_rect(box, Color("#FEF2F2"), true)
			draw_rect(box, Color("#DC2626"), false, 1.8)
			draw_string(font, pill_pos + Vector2(6.0, 14.0), "Non relié", HORIZONTAL_ALIGNMENT_LEFT, -1, 11, Color("#B91C1C"))
	elif sim.fail_pos.length_squared() > 1.0:
		var fp := sim.fail_pos
		draw_circle(fp, 34.0, Color(0.94, 0.27, 0.27, 0.18))
		draw_arc(fp, 34.0, 0.0, TAU, 28, Color("#DC2626"), 3.2, true)
		draw_arc(fp, 44.0, 0.0, TAU, 28, Color(0.86, 0.15, 0.15, 0.55), 2.0, true)
		var pill_pos := fp + Vector2(-46.0, -56.0)
		var box := Rect2(pill_pos, Vector2(92.0, 22.0))
		draw_rect(box, Color("#DC2626"), true)
		draw_rect(box, Color.WHITE, false, 1.8)
		draw_string(font, pill_pos + Vector2(8.0, 15.0), "BOUCHON ICI", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)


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


func _draw_dir_arrow(center: Vector2, dir: Vector2, col: Color, size: float) -> void:
	var fwd := dir.normalized()
	var perp := Vector2(-fwd.y, fwd.x)
	var tip := center + fwd * (size * 1.15)
	var left := center - fwd * (size * 0.75) + perp * (size * 0.85)
	var tail := center - fwd * (size * 0.35)
	var right := center - fwd * (size * 0.75) - perp * (size * 0.85)
	draw_colored_polygon(PackedVector2Array([tip, left, tail, right]), col)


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
