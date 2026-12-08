class_name PathRouter
extends RefCounted

const RESAMPLE_STEP := 12.0
const ROAD_MARGIN := 18.0
const RAMP_LENGTH := 56.0
const GRID_CELL := 22.0


static func build_freehand_stroke(
	raw_pts: PackedVector2Array,
	raw_elevs: PackedFloat32Array,
	level: LevelData
) -> Dictionary:
	if raw_pts.size() < 2:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Tracé trop court.",
		}

	var dedup_pts := PackedVector2Array()
	var dedup_elevs := PackedFloat32Array()
	for i in range(raw_pts.size()):
		var p := raw_pts[i]
		var e := raw_elevs[i] if i < raw_elevs.size() else 0.0
		if dedup_pts.is_empty() or p.distance_to(dedup_pts[-1]) >= 3.0 or i == raw_pts.size() - 1:
			dedup_pts.append(p)
			dedup_elevs.append(e)

	if dedup_pts.size() < 2 or dedup_pts[0].distance_to(dedup_pts[-1]) < 6.0 and _polyline_length(dedup_pts) < 16.0:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Tracé trop court.",
		}

	var raw_cum := _cumulative_lengths(dedup_pts)
	var raw_total := raw_cum[-1] if raw_cum.size() > 0 else 0.0

	var simplified := _rdp_simplify(dedup_pts, 5.0)
	var smoothed := _chaikin_smooth(simplified, 3)
	var resampled := _resample_polyline(smoothed, RESAMPLE_STEP)
	if resampled.size() < 2:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Tracé trop court.",
		}

	# Map elevations from raw stroke along normalized arc length, then smooth ramps
	var res_cum := _cumulative_lengths(resampled)
	var res_total := maxf(res_cum[-1], 0.001)
	var elevs := PackedFloat32Array()
	elevs.resize(resampled.size())
	for i in range(resampled.size()):
		var norm := res_cum[i] / res_total
		var target_s := norm * raw_total
		elevs[i] = _sample_scalar_along_arc(raw_cum, dedup_elevs, target_s)

	elevs = _smooth_elevation_ramps(res_cum, elevs)

	var validation := _validate_polyline(resampled, elevs, level)
	return {
		"points": resampled,
		"elevations": elevs,
		"valid": validation["valid"],
		"reason": validation["reason"],
	}


static func build_snap_stroke(
	waypoints: PackedVector2Array,
	waypoint_elevs: PackedFloat32Array,
	level: LevelData
) -> Dictionary:
	if waypoints.size() < 2:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Ajoute au moins 2 points.",
		}

	var ctrl_pts := PackedVector2Array()
	var ctrl_elevs := PackedFloat32Array()
	var astar_failed := false

	for i in range(waypoints.size() - 1):
		var a := waypoints[i]
		var b := waypoints[i + 1]
		var ea := waypoint_elevs[i] if i < waypoint_elevs.size() else 0.0
		var eb := waypoint_elevs[i + 1] if (i + 1) < waypoint_elevs.size() else ea
		var seg_elev := maxf(ea, eb)

		var sub_pts := PackedVector2Array([a, b])
		if level.segment_hits_obstacle(a, b, seg_elev, ROAD_MARGIN):
			var detour := _find_astar_detour(a, b, seg_elev, level)
			if detour.size() >= 2:
				sub_pts = _string_pull(detour, seg_elev, level)
			else:
				astar_failed = true

		# Append sub_pts into ctrl_pts, avoiding duplicate join points
		var sub_cum := _cumulative_lengths(sub_pts)
		var sub_total := maxf(sub_cum[-1], 0.001)
		for j in range(sub_pts.size()):
			if i > 0 and j == 0:
				continue
			var p := sub_pts[j]
			if not ctrl_pts.is_empty() and p.distance_to(ctrl_pts[-1]) < 2.0:
				continue
			ctrl_pts.append(p)
			var frac := sub_cum[j] / sub_total
			var e_interp := _ramp_segment_elevation(ea, eb, sub_cum[j], sub_total)
			if j == 0:
				e_interp = ea
			elif j == sub_pts.size() - 1:
				e_interp = eb
			elif absf(ea - eb) < 0.01:
				e_interp = ea
			else:
				e_interp = _ramp_segment_elevation(ea, eb, frac * sub_total, sub_total)
			ctrl_elevs.append(e_interp)

	if ctrl_pts.size() < 2:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Points trop proches.",
		}

	# Generate centripetal Catmull-Rom spline with parameter tracking for elevations
	var spline_data := _catmull_rom_with_scalars(ctrl_pts, ctrl_elevs, RESAMPLE_STEP)
	var raw_spline_pts: PackedVector2Array = spline_data["points"]
	var raw_spline_elevs: PackedFloat32Array = spline_data["elevations"]

	# Push out any tiny Catmull-Rom overshoot against solid obstacles
	for k in range(1, raw_spline_pts.size() - 1):
		for obs in level.solid_obstacles:
			var center: Vector2 = obs["center"]
			var min_r := float(obs["radius"]) + 13.0
			var delta := raw_spline_pts[k] - center
			var d := delta.length()
			if d < min_r:
				var dir := delta / d if d > 0.001 else Vector2.UP
				raw_spline_pts[k] = center + dir * min_r

	# Re-resample uniformly for clean simulation spacing
	var cum_before := _cumulative_lengths(raw_spline_pts)
	var resampled := _resample_polyline(raw_spline_pts, RESAMPLE_STEP)
	var cum_after := _cumulative_lengths(resampled)
	var total_before := maxf(cum_before[-1], 0.001)
	var total_after := maxf(cum_after[-1], 0.001)

	var final_elevs := PackedFloat32Array()
	final_elevs.resize(resampled.size())
	for k in range(resampled.size()):
		var s := (cum_after[k] / total_after) * total_before
		final_elevs[k] = _sample_scalar_along_arc(cum_before, raw_spline_elevs, s)
	final_elevs = _smooth_elevation_ramps(cum_after, final_elevs)

	var validation := _validate_polyline(resampled, final_elevs, level)
	var valid: bool = bool(validation["valid"]) and not astar_failed
	var reason: String = str(validation["reason"])
	if astar_failed and reason.is_empty():
		reason = "Passe en mode Pont (Molette ou touche 2) pour franchir la rivière !"

	return {
		"points": resampled,
		"elevations": final_elevs,
		"valid": valid,
		"reason": reason,
	}


static func find_snap_target(
	world_pos: Vector2,
	strokes: Array,
	target_elev: float,
	radius: float = 28.0
) -> Dictionary:
	var best_term := {"snapped": false, "distance": radius + 1.0}
	var best_road := {"snapped": false, "distance": radius + 1.0}

	for s_var in strokes:
		var s: RoadStroke = s_var
		if s.points.is_empty():
			continue
		if s.is_fixed:
			var snap_pt := s.points[-1] if s.terminal_type == "in" else s.points[0]
			var idx := s.points.size() - 1 if s.terminal_type == "in" else 0
			var d := world_pos.distance_to(snap_pt)
			if d <= radius and d < float(best_term["distance"]):
				best_term = {
					"snapped": true,
					"pos": snap_pt,
					"stroke_id": s.id,
					"point_idx": idx,
					"elevation": 0.0,
					"terminal_type": s.terminal_type,
					"distance": d,
				}
		else:
			var info := s.closest_point_info(world_pos)
			var d := float(info["distance"])
			var elev := float(info["elevation"])
			if d <= radius and absf(elev - target_elev) < 0.45 and d < float(best_road["distance"]):
				best_road = {
					"snapped": true,
					"pos": info["point"],
					"stroke_id": s.id,
					"point_idx": int(info["index"]),
					"elevation": elev,
					"terminal_type": "",
					"distance": d,
				}

	if bool(best_term["snapped"]):
		return best_term
	if bool(best_road["snapped"]):
		return best_road
	return {
		"snapped": false,
		"pos": world_pos,
		"stroke_id": -1,
		"point_idx": -1,
		"elevation": target_elev,
		"terminal_type": "",
		"distance": INF,
	}


static func _validate_polyline(
	pts: PackedVector2Array,
	elevs: PackedFloat32Array,
	level: LevelData
) -> Dictionary:
	for i in range(pts.size()):
		var p := pts[i]
		var e := elevs[i] if i < elevs.size() else 0.0
		if level.is_point_blocked(p, e, 10.0):
			return {
				"valid": false,
				"reason": level.get_block_reason(p, e, 10.0),
			}
	return {"valid": true, "reason": ""}


static func _ramp_segment_elevation(ea: float, eb: float, dist_along: float, total_len: float) -> float:
	if absf(ea - eb) < 0.01:
		return ea
	var ramp := minf(RAMP_LENGTH, total_len * 0.45)
	if ramp <= 0.001:
		return eb
	if eb > ea:
		var t := clampf(dist_along / ramp, 0.0, 1.0)
		return lerpf(ea, eb, t)
	else:
		var dist_from_end := total_len - dist_along
		var t := clampf(dist_from_end / ramp, 0.0, 1.0)
		return lerpf(eb, ea, t)


static func _smooth_elevation_ramps(cum: PackedFloat32Array, elevs: PackedFloat32Array) -> PackedFloat32Array:
	if elevs.size() < 3:
		return elevs.duplicate()
	var out := elevs.duplicate()
	# Local smoothing pass preserving exact start and end elevations
	for _pass in range(2):
		var next_arr := out.duplicate()
		for i in range(1, out.size() - 1):
			var span := maxf(cum[i + 1] - cum[i - 1], 1.0)
			var w := clampf(RESAMPLE_STEP / span, 0.15, 0.35)
			next_arr[i] = out[i] * (1.0 - w) + 0.5 * (out[i - 1] + out[i + 1]) * w
		out = next_arr
	return out


static func _find_astar_detour(
	start: Vector2,
	goal: Vector2,
	elevation: float,
	level: LevelData
) -> PackedVector2Array:
	var rect := level.play_rect
	var cols := int(ceil(rect.size.x / GRID_CELL)) + 1
	var rows := int(ceil(rect.size.y / GRID_CELL)) + 1

	var start_c := _world_to_cell(start, rect, cols, rows)
	var goal_c := _world_to_cell(goal, rect, cols, rows)

	var total_cells := cols * rows
	var blocked := PackedByteArray()
	blocked.resize(total_cells)
	for r in range(rows):
		for c in range(cols):
			var wp := _cell_to_world(c, r, rect)
			if level.is_point_blocked(wp, elevation, 13.0):
				blocked[r * cols + c] = 1

	var start_idx := start_c.y * cols + start_c.x
	var goal_idx := goal_c.y * cols + goal_c.x
	blocked[start_idx] = 0
	blocked[goal_idx] = 0

	var g_score := PackedFloat32Array()
	g_score.resize(total_cells)
	g_score.fill(INF)
	g_score[start_idx] = 0.0

	var came_from := PackedInt32Array()
	came_from.resize(total_cells)
	came_from.fill(-1)

	var closed := PackedByteArray()
	closed.resize(total_cells)

	var open_list: Array[int] = [start_idx]
	var f_score := PackedFloat32Array()
	f_score.resize(total_cells)
	f_score.fill(INF)
	f_score[start_idx] = start.distance_to(goal)

	var dirs := [
		Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
		Vector2i(1, 1), Vector2i(-1, 1), Vector2i(1, -1), Vector2i(-1, -1),
	]

	var found := false
	while not open_list.is_empty():
		var best_pos := 0
		var best_f := f_score[open_list[0]]
		for i in range(1, open_list.size()):
			var idx := open_list[i]
			if f_score[idx] < best_f:
				best_f = f_score[idx]
				best_pos = i
		var current := open_list[best_pos]
		open_list.remove_at(best_pos)

		if current == goal_idx:
			found = true
			break
		if closed[current] == 1:
			continue
		closed[current] = 1

		var cx := current % cols
		var cy := current / cols

		for d_vec in dirs:
			var nx: int = cx + d_vec.x
			var ny: int = cy + d_vec.y
			if nx < 0 or nx >= cols or ny < 0 or ny >= rows:
				continue
			var n_idx := ny * cols + nx
			if closed[n_idx] == 1 or blocked[n_idx] == 1:
				continue
			# Prevent diagonal corner cutting through blocked cells
			if d_vec.x != 0 and d_vec.y != 0:
				if blocked[cy * cols + nx] == 1 or blocked[ny * cols + cx] == 1:
					continue

			var step_cost := GRID_CELL * (1.41421356 if (d_vec.x != 0 and d_vec.y != 0) else 1.0)
			var tentative_g := g_score[current] + step_cost
			if tentative_g < g_score[n_idx]:
				came_from[n_idx] = current
				g_score[n_idx] = tentative_g
				var n_world := _cell_to_world(nx, ny, rect)
				f_score[n_idx] = tentative_g + n_world.distance_to(goal)
				if not open_list.has(n_idx):
					open_list.append(n_idx)

	if not found:
		return PackedVector2Array()

	var rev := PackedVector2Array()
	var cur := goal_idx
	while cur != -1:
		if cur == goal_idx:
			rev.append(goal)
		elif cur == start_idx:
			rev.append(start)
		else:
			var rx := cur % cols
			var ry := cur / cols
			rev.append(_cell_to_world(rx, ry, rect))
		cur = came_from[cur]

	var path := PackedVector2Array()
	for i in range(rev.size() - 1, -1, -1):
		path.append(rev[i])
	return path


static func _string_pull(path: PackedVector2Array, elevation: float, level: LevelData) -> PackedVector2Array:
	if path.size() <= 2:
		return path
	var out := PackedVector2Array([path[0]])
	var i := 0
	while i < path.size() - 1:
		var furthest := i + 1
		for j in range(path.size() - 1, i + 1, -1):
			if not level.segment_hits_obstacle(path[i], path[j], elevation, ROAD_MARGIN):
				furthest = j
				break
		out.append(path[furthest])
		i = furthest
	return out


static func _world_to_cell(p: Vector2, rect: Rect2, cols: int, rows: int) -> Vector2i:
	var c := clampi(int(round((p.x - rect.position.x) / GRID_CELL)), 0, cols - 1)
	var r := clampi(int(round((p.y - rect.position.y) / GRID_CELL)), 0, rows - 1)
	return Vector2i(c, r)


static func _cell_to_world(c: int, r: int, rect: Rect2) -> Vector2:
	return Vector2(rect.position.x + float(c) * GRID_CELL, rect.position.y + float(r) * GRID_CELL)


static func _catmull_rom_with_scalars(
	pts: PackedVector2Array,
	scalars: PackedFloat32Array,
	step_px: float
) -> Dictionary:
	if pts.size() < 2:
		return {"points": pts.duplicate(), "elevations": scalars.duplicate()}
	if pts.size() == 2:
		var line_pts := _resample_polyline(pts, step_px)
		var line_elevs := PackedFloat32Array()
		line_elevs.resize(line_pts.size())
		var e0 := scalars[0] if scalars.size() > 0 else 0.0
		var e1 := scalars[1] if scalars.size() > 1 else e0
		var seg_len := line_pts[0].distance_to(line_pts[-1])
		var accum := 0.0
		for i in range(line_pts.size()):
			if i > 0:
				accum += line_pts[i - 1].distance_to(line_pts[i])
			line_elevs[i] = _ramp_segment_elevation(e0, e1, accum, maxf(seg_len, 1.0))
		return {"points": line_pts, "elevations": line_elevs}

	var out_pts := PackedVector2Array()
	var out_elevs := PackedFloat32Array()

	for i in range(pts.size() - 1):
		var p0 := pts[i - 1] if i > 0 else (pts[0] + (pts[0] - pts[1]))
		var p1 := pts[i]
		var p2 := pts[i + 1]
		var p3 := pts[i + 2] if (i + 2) < pts.size() else (pts[-1] + (pts[-1] - pts[-2]))

		var e1 := scalars[i] if i < scalars.size() else 0.0
		var e2 := scalars[i + 1] if (i + 1) < scalars.size() else e1

		var seg_len := p1.distance_to(p2)
		var samples := maxi(4, int(ceil(seg_len / maxf(step_px * 0.5, 4.0))))

		var t0 := 0.0
		var t1 := t0 + pow(maxf(p0.distance_to(p1), 1.0), 0.5)
		var t2 := t1 + pow(maxf(p1.distance_to(p2), 1.0), 0.5)
		var t3 := t2 + pow(maxf(p2.distance_to(p3), 1.0), 0.5)

		var start_s := 0 if i == 0 else 1
		for s in range(start_s, samples + 1):
			var u := float(s) / float(samples)
			var t := lerpf(t1, t2, u)
			var pt := _eval_catmull_rom(p0, p1, p2, p3, t0, t1, t2, t3, t)
			out_pts.append(pt)
			out_elevs.append(_ramp_segment_elevation(e1, e2, u * seg_len, maxf(seg_len, 1.0)))

	return {"points": out_pts, "elevations": out_elevs}


static func _eval_catmull_rom(
	p0: Vector2, p1: Vector2, p2: Vector2, p3: Vector2,
	t0: float, t1: float, t2: float, t3: float, t: float
) -> Vector2:
	var a1 := ((t1 - t) / maxf(t1 - t0, 0.0001)) * p0 + ((t - t0) / maxf(t1 - t0, 0.0001)) * p1
	var a2 := ((t2 - t) / maxf(t2 - t1, 0.0001)) * p1 + ((t - t1) / maxf(t2 - t1, 0.0001)) * p2
	var a3 := ((t3 - t) / maxf(t3 - t2, 0.0001)) * p2 + ((t - t2) / maxf(t3 - t2, 0.0001)) * p3

	var b1 := ((t2 - t) / maxf(t2 - t0, 0.0001)) * a1 + ((t - t0) / maxf(t2 - t0, 0.0001)) * a2
	var b2 := ((t3 - t) / maxf(t3 - t1, 0.0001)) * a2 + ((t - t1) / maxf(t3 - t1, 0.0001)) * a3

	return ((t2 - t) / maxf(t2 - t1, 0.0001)) * b1 + ((t - t1) / maxf(t2 - t1, 0.0001)) * b2


static func _rdp_simplify(pts: PackedVector2Array, epsilon: float) -> PackedVector2Array:
	if pts.size() <= 2:
		return pts.duplicate()
	var max_dist := 0.0
	var index := 0
	var a := pts[0]
	var b := pts[-1]
	for i in range(1, pts.size() - 1):
		var d := LevelData._dist_point_to_segment(pts[i], a, b)
		if d > max_dist:
			max_dist = d
			index = i
	if max_dist > epsilon:
		var left_in := PackedVector2Array()
		for i in range(index + 1):
			left_in.append(pts[i])
		var right_in := PackedVector2Array()
		for i in range(index, pts.size()):
			right_in.append(pts[i])
		var left_res := _rdp_simplify(left_in, epsilon)
		var right_res := _rdp_simplify(right_in, epsilon)
		var combined := PackedVector2Array()
		for i in range(left_res.size() - 1):
			combined.append(left_res[i])
		for i in range(right_res.size()):
			combined.append(right_res[i])
		return combined
	return PackedVector2Array([a, b])


static func _chaikin_smooth(pts: PackedVector2Array, iterations: int) -> PackedVector2Array:
	var cur := pts.duplicate()
	for _it in range(iterations):
		if cur.size() < 3:
			break
		var next := PackedVector2Array([cur[0]])
		for i in range(cur.size() - 1):
			var p0 := cur[i]
			var p1 := cur[i + 1]
			if i > 0:
				next.append(p0.lerp(p1, 0.25))
			if i < cur.size() - 2:
				next.append(p0.lerp(p1, 0.75))
		next.append(cur[-1])
		cur = next
	return cur


static func _resample_polyline(pts: PackedVector2Array, step_px: float) -> PackedVector2Array:
	if pts.size() < 2:
		return pts.duplicate()
	var cum := _cumulative_lengths(pts)
	var total := cum[-1]
	if total <= 0.001:
		return PackedVector2Array([pts[0], pts[-1]])
	var count := maxi(2, int(round(total / step_px)) + 1)
	var out := PackedVector2Array()
	out.resize(count)
	var seg := 0
	for i in range(count):
		var target := (float(i) / float(count - 1)) * total
		while seg < cum.size() - 2 and cum[seg + 1] < target:
			seg += 1
		var s0 := cum[seg]
		var s1 := cum[seg + 1]
		var t := (target - s0) / maxf(s1 - s0, 0.0001)
		out[i] = pts[seg].lerp(pts[seg + 1], clampf(t, 0.0, 1.0))
	return out


static func _cumulative_lengths(pts: PackedVector2Array) -> PackedFloat32Array:
	var cum := PackedFloat32Array()
	cum.resize(pts.size())
	if pts.is_empty():
		return cum
	cum[0] = 0.0
	for i in range(1, pts.size()):
		cum[i] = cum[i - 1] + pts[i - 1].distance_to(pts[i])
	return cum


static func _polyline_length(pts: PackedVector2Array) -> float:
	var total := 0.0
	for i in range(pts.size() - 1):
		total += pts[i].distance_to(pts[i + 1])
	return total


static func _sample_scalar_along_arc(
	cum: PackedFloat32Array,
	values: PackedFloat32Array,
	target_s: float
) -> float:
	if values.is_empty():
		return 0.0
	if values.size() == 1 or cum.size() < 2:
		return values[0]
	for i in range(cum.size() - 1):
		if target_s <= cum[i + 1] or i == cum.size() - 2:
			var span := maxf(cum[i + 1] - cum[i], 0.0001)
			var t := clampf((target_s - cum[i]) / span, 0.0, 1.0)
			var v0 := values[i] if i < values.size() else values[-1]
			var v1 := values[i + 1] if (i + 1) < values.size() else v0
			return lerpf(v0, v1, t)
	return values[-1]
