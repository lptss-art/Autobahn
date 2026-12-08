class_name WorldMapView
extends Node2D

signal map_selected(map_idx: int)
signal mute_toggled()

const GRID_RECT := Rect2(20.0, 64.0, 1240.0, 636.0)
const MUTE_RECT := Rect2(1164.0, 14.0, 86.0, 34.0)
const COLS := 5
const ROWS := 4

var maps: Array[LevelData] = []
var save_manager: SaveManager = null
var hovered_idx: int = -1
var _tile_strokes_cache: Array = []


func refresh(p_maps: Array[LevelData], p_save: SaveManager) -> void:
	maps = p_maps
	save_manager = p_save
	_tile_strokes_cache.clear()
	for lvl in maps:
		if save_manager != null:
			var loaded := save_manager.load_map_strokes(lvl.map_id, 100)
			_tile_strokes_cache.append(loaded["strokes"])
		else:
			_tile_strokes_cache.append([])
	queue_redraw()


func get_tile_rect(idx: int) -> Rect2:
	if idx < 0 or idx >= COLS * ROWS:
		return Rect2()
	var c := idx % COLS
	@warning_ignore("integer_division")
	var r := idx / COLS
	var tw := GRID_RECT.size.x / float(COLS)
	var th := GRID_RECT.size.y / float(ROWS)
	return Rect2(GRID_RECT.position.x + float(c) * tw, GRID_RECT.position.y + float(r) * th, tw, th)


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event is InputEventMouseMotion:
		var me := event as InputEventMouseMotion
		var pos: Vector2 = get_canvas_transform().affine_inverse() * me.position
		var next_hover := _hit_test_tile(pos)
		if next_hover != hovered_idx:
			hovered_idx = next_hover
			queue_redraw()
		return
	if event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT:
		var be := event as InputEventMouseButton
		var pos: Vector2 = get_canvas_transform().affine_inverse() * be.position
		if MUTE_RECT.has_point(pos):
			get_viewport().set_input_as_handled()
			mute_toggled.emit()
			return
		var idx := _hit_test_tile(pos)
		if idx >= 0 and idx < maps.size():
			get_viewport().set_input_as_handled()
			map_selected.emit(idx)


func _hit_test_tile(pos: Vector2) -> int:
	if not GRID_RECT.has_point(pos):
		return -1
	var tw := GRID_RECT.size.x / float(COLS)
	var th := GRID_RECT.size.y / float(ROWS)
	var c := clampi(int(floor((pos.x - GRID_RECT.position.x) / tw)), 0, COLS - 1)
	var r := clampi(int(floor((pos.y - GRID_RECT.position.y) / th)), 0, ROWS - 1)
	var idx := r * COLS + c
	if idx >= 0 and idx < maps.size():
		return idx
	return -1


func _draw() -> void:
	# Paper backdrop
	draw_rect(Rect2(Vector2.ZERO, Vector2(1280.0, 720.0)), WorldRenderer.PAPER_BG, true)
	for x in range(32, 1280, 32):
		for y in range(32, 720, 32):
			draw_circle(Vector2(x, y), 1.2, WorldRenderer.PAPER_DOT)

	_draw_header()

	# Outer border around world grid
	draw_rect(GRID_RECT.grow(2.0), WorldRenderer.ROAD_OUTLINE, false, 2.5)

	# Draw each interconnected tile (zero gap between adjacent maps!)
	for i in range(maps.size()):
		_draw_tile(i, maps[i], get_tile_rect(i))

	# Crisp sketchbook seam dividers on top of background edges
	var tw := GRID_RECT.size.x / float(COLS)
	var th := GRID_RECT.size.y / float(ROWS)
	var seam_col := Color(0.28, 0.30, 0.34, 0.35)
	for c in range(1, COLS):
		var sx := GRID_RECT.position.x + float(c) * tw
		draw_dashed_line(Vector2(sx, GRID_RECT.position.y), Vector2(sx, GRID_RECT.end.y), seam_col, 1.5, 6.0)
	for r in range(1, ROWS):
		var sy := GRID_RECT.position.y + float(r) * th
		draw_dashed_line(Vector2(GRID_RECT.position.x, sy), Vector2(GRID_RECT.end.x, sy), seam_col, 1.5, 6.0)

	# Hover highlight ring on top
	if hovered_idx >= 0 and hovered_idx < maps.size():
		var hr := get_tile_rect(hovered_idx)
		draw_rect(hr.grow(-1.5), Color("#0284C7"), false, 3.5)


func _draw_header() -> void:
	var panel := Rect2(18.0, 8.0, 1244.0, 46.0)
	draw_rect(panel, Color("#FFFDF7"), true)
	draw_rect(panel, WorldRenderer.ROAD_OUTLINE, false, 2.0)

	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(34.0, 37.0), "Autobahn — Carte du Monde (20 secteurs)", HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("#1E293B"))

	var mid_text := "Clique sur un secteur pour tracer ton échangeur"
	var mid_col := Color("#475569")
	if hovered_idx >= 0 and hovered_idx < maps.size():
		var hlvl := maps[hovered_idx]
		var rec := save_manager.get_map_record(hlvl.map_id) if save_manager != null else {}
		var best := int(rec.get("best_score", 0))
		var stars := int(rec.get("best_stars", 0))
		var diff_tag := hlvl.get_difficulty_label()
		if bool(rec.get("completed", false)):
			var s_str := "★".repeat(stars)
			mid_text = "%s [%s]  |  %d %s" % [hlvl.level_name, diff_tag, best, s_str]
			mid_col = Color("#15803D")
		else:
			mid_text = "%s [%s]  |  %s" % [hlvl.level_name, diff_tag, hlvl.archetype_hint]
			mid_col = Color("#0F766E")
	draw_string(font, Vector2(440.0, 36.0), mid_text, HORIZONTAL_ALIGNMENT_LEFT, 470, 14, mid_col)

	var total_score := save_manager.get_total_score() if save_manager != null else 0
	var completed := save_manager.get_completed_count() if save_manager != null else 0
	var score_pill := Rect2(930.0, 14.0, 224.0, 34.0)
	draw_rect(score_pill, Color("#FEF3C7"), true)
	draw_rect(score_pill, Color("#D97706"), false, 2.0)
	var total_str := "Total : %d ★ (%d/%d)" % [total_score, completed, maps.size()]
	draw_string(font, Vector2(944.0, 36.0), total_str, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, Color("#92400E"))

	var is_muted := save_manager.is_muted() if save_manager != null else false
	var mute_bg := Color("#E2E8F0") if is_muted else Color("#EFF6FF")
	var mute_border := Color("#64748B") if is_muted else Color("#0284C7")
	var mute_txt := "🔇 Muet" if is_muted else "🔊 Son"
	var mute_col := Color("#475569") if is_muted else Color("#0369A1")
	draw_rect(MUTE_RECT, mute_bg, true)
	draw_rect(MUTE_RECT, mute_border, false, 1.8)
	draw_string(font, MUTE_RECT.position + Vector2(12.0, 22.0), mute_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, mute_col)


func _draw_tile(idx: int, lvl: LevelData, rect: Rect2) -> void:
	var rec := save_manager.get_map_record(lvl.map_id) if save_manager != null else {}
	var completed := bool(rec.get("completed", false))
	var best_score := int(rec.get("best_score", 0))
	var best_stars := int(rec.get("best_stars", 0))
	var tile_strokes: Array = _tile_strokes_cache[idx] if idx < _tile_strokes_cache.size() else []

	var bg := WorldRenderer.PAPER_BG
	if completed:
		bg = Color("#EFFAF3")
	if hovered_idx == idx:
		bg = Color("#FFFBEB")
	draw_rect(rect, bg, true)

	var sx := rect.size.x / lvl.play_rect.size.x
	var sy := rect.size.y / lvl.play_rect.size.y
	var scale_avg := 0.5 * (sx + sy)

	# 1. Continuous rivers across tile seams (clamped inside tile edges)
	for riv in lvl.rivers:
		var raw_pts: PackedVector2Array = riv["points"]
		var mpts := PackedVector2Array()
		for p in raw_pts:
			mpts.append(_map_pt_clamped(p, lvl.play_rect, rect))
		var rhw := maxf(3.0, float(riv["half_width"]) * scale_avg * 1.45)
		draw_polyline(mpts, WorldRenderer.RIVER_OUTLINE, rhw + 2.2, true)
		draw_polyline(mpts, WorldRenderer.RIVER_FILL, rhw, true)

	# 2. Solid villages/hills
	for obs in lvl.solid_obstacles:
		if str(obs.get("kind", "solid")) == "building":
			continue
		var c := _map_pt(obs["center"], lvl.play_rect, rect)
		var r := maxf(5.5, float(obs["radius"]) * scale_avg)
		draw_circle(c, r, WorldRenderer.HILL_FILL)
		draw_arc(c, r, 0.0, TAU, 16, WorldRenderer.HILL_OUTLINE, 1.5, true)
		draw_rect(Rect2(c - Vector2(3.5, 2.5), Vector2(7.0, 5.5)), Color("#E07A5F"), true)

	# 3. Fixed corridor stubs + interior Houses & Offices
	var drawn_world_pois: Array[String] = []
	for term in lvl.terminals:
		var pts: PackedVector2Array = term["points"]
		var p0 := _map_pt(pts[0], lvl.play_rect, rect)
		var p1 := _map_pt(pts[1], lvl.play_rect, rect)
		var tcol := lvl.get_color(str(term["color_id"]))
		draw_line(p0, p1, WorldRenderer.ROAD_OUTLINE, 5.4, true)
		draw_line(p0, p1, tcol.lerp(WorldRenderer.ROAD_FILL, 0.35), 3.2, true)

		var tkind := str(term.get("kind", "border"))
		if tkind == "house" or tkind == "office":
			var bpos := Vector2(term.get("building_pos", Vector2.ZERO))
			var bkey := "%d_%d" % [roundi(bpos.x), roundi(bpos.y)]
			if drawn_world_pois.has(bkey):
				continue
			drawn_world_pois.append(bkey)
			var mp := _map_pt(bpos, lvl.play_rect, rect)
			if tkind == "house":
				var hrect := Rect2(mp - Vector2(4.0, 4.0), Vector2(8.0, 8.0))
				draw_rect(hrect, Color("#D97757"), true)
				draw_rect(hrect, WorldRenderer.ROAD_OUTLINE, false, 1.2)
			else:
				var orect := Rect2(mp - Vector2(5.5, 5.5), Vector2(11.0, 11.0))
				draw_rect(orect, tcol, true)
				draw_rect(orect, WorldRenderer.ROAD_OUTLINE, false, 1.4)

	# 4. Player's saved roads on this tile (sorted by elevation band)
	if not tile_strokes.is_empty():
		var sorted_strokes := tile_strokes.duplicate()
		for band in range(3):
			for s_var in sorted_strokes:
				var s: RoadStroke = s_var
				if s.points.size() < 2:
					continue
				for k in range(s.points.size() - 1):
					var e0 := s.elevations[k] if k < s.elevations.size() else 0.0
					var e1 := s.elevations[k + 1] if (k + 1) < s.elevations.size() else e0
					var avg := 0.5 * (e0 + e1)
					var sband := 0
					if avg >= 1.4:
						sband = 2
					elif avg >= 0.5:
						sband = 1
					if sband != band:
						continue
					var a := _map_pt(s.points[k], lvl.play_rect, rect)
					var b := _map_pt(s.points[k + 1], lvl.play_rect, rect)
					var edge_col := WorldRenderer.ROAD_OUTLINE
					if band == 1:
						edge_col = WorldRenderer.BRIDGE_1_RAIL
					elif band == 2:
						edge_col = WorldRenderer.BRIDGE_2_RAIL
					draw_line(a, b, edge_col, 4.8, true)
					draw_line(a, b, WorldRenderer.ROAD_FILL, 2.8, true)

	# 5. Freeways-style corner score badge: "7: 645 ★" or "7"
	var font := ThemeDB.fallback_font
	var label_txt := "%d" % lvl.map_index
	var pill_bg := Color(1.0, 0.99, 0.96, 0.92)
	var pill_border := Color("#94A3B8")
	var txt_col := Color("#334155")
	if completed:
		var star_mark := "★" if best_stars >= 1 else ""
		label_txt = "%d: %d%s" % [lvl.map_index, best_score, star_mark]
		pill_bg = Color(0.99, 0.96, 0.82, 0.95)
		pill_border = Color("#16A34A")
		txt_col = Color("#14532D")
	elif not tile_strokes.is_empty():
		label_txt = "%d •" % lvl.map_index
		pill_border = Color("#0284C7")
		txt_col = Color("#0369A1")

	var pill_w := maxf(26.0, float(label_txt.length()) * 7.2 + 12.0)
	var badge_rect := Rect2(rect.position + Vector2(6.0, 6.0), Vector2(pill_w, 20.0))
	draw_rect(badge_rect, pill_bg, true)
	draw_rect(badge_rect, pill_border, false, 1.4)
	draw_string(font, badge_rect.position + Vector2(6.0, 14.5), label_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, txt_col)

	# Difficulty indicator dots at bottom-right corner
	var diff := clampi(lvl.difficulty, 1, 4)
	var dot_colors := [Color("#22C55E"), Color("#0EA5E9"), Color("#F59E0B"), Color("#EF4444")]
	var dot_col: Color = dot_colors[diff - 1]
	for d_i in range(diff):
		var dot_p := rect.end - Vector2(10.0 + float(d_i) * 6.5, 10.0)
		draw_circle(dot_p, 2.4, dot_col)


func _map_pt(p: Vector2, level_rect: Rect2, tile_rect: Rect2) -> Vector2:
	var u := (p.x - level_rect.position.x) / maxf(level_rect.size.x, 1.0)
	var v := (p.y - level_rect.position.y) / maxf(level_rect.size.y, 1.0)
	return Vector2(tile_rect.position.x + u * tile_rect.size.x, tile_rect.position.y + v * tile_rect.size.y)


func _map_pt_clamped(p: Vector2, level_rect: Rect2, tile_rect: Rect2) -> Vector2:
	var u := clampf((p.x - level_rect.position.x) / maxf(level_rect.size.x, 1.0), 0.0, 1.0)
	var v := clampf((p.y - level_rect.position.y) / maxf(level_rect.size.y, 1.0), 0.0, 1.0)
	return Vector2(tile_rect.position.x + u * tile_rect.size.x, tile_rect.position.y + v * tile_rect.size.y)
