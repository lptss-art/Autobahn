class_name PathRouter
extends RefCounted

const RESAMPLE_STEP := 12.0
const ROAD_MARGIN := 18.0
const RAMP_LENGTH := 52.0
const GRID_CELL := 22.0
const MIN_TURN_RADIUS := 28.0
const MIN_STROKE_LENGTH := 26.0
const MIN_RAMP_SPAN := 38.0
const MAX_SINGLE_STEP_ANGLE := deg_to_rad(52.0)


static func build_freehand_stroke(
	raw_pts: PackedVector2Array,
	raw_elevs: PackedFloat32Array,
	level: LevelData,
	start_term_dir: Vector2 = Vector2.ZERO,
	end_term_dir: Vector2 = Vector2.ZERO
) -> Dictionary:
	if raw_pts.size() < 2:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Tracé trop court.",
			"invalid_points": PackedVector2Array(),
			"valid_prefix_points": PackedVector2Array(),
			"valid_prefix_elevations": PackedFloat32Array(),
		}

	var dedup_pts := PackedVector2Array()
	var dedup_elevs := PackedFloat32Array()
	for i in range(raw_pts.size()):
		var p := raw_pts[i]
		var e := raw_elevs[i] if i < raw_elevs.size() else 0.0
		if dedup_pts.is_empty() or p.distance_to(dedup_pts[-1]) >= 3.0 or i == raw_pts.size() - 1:
			dedup_pts.append(p)
			dedup_elevs.append(e)

	if dedup_pts.size() < 2 or (dedup_pts[0].distance_to(dedup_pts[-1]) < 6.0 and _polyline_length(dedup_pts) < MIN_STROKE_LENGTH):
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Tracé trop court.",
			"invalid_points": PackedVector2Array(),
			"valid_prefix_points": PackedVector2Array(),
			"valid_prefix_elevations": PackedFloat32Array(),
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
			"invalid_points": PackedVector2Array(),
			"valid_prefix_points": PackedVector2Array(),
			"valid_prefix_elevations": PackedFloat32Array(),
		}

	# Map elevations from raw stroke along normalized arc length, then build clean ramps
	var res_cum := _cumulative_lengths(resampled)
	var res_total := maxf(res_cum[-1], 0.001)
	var elevs := PackedFloat32Array()
	elevs.resize(resampled.size())
	for i in range(resampled.size()):
		var norm := res_cum[i] / res_total
		var target_s := norm * raw_total
		elevs[i] = _sample_scalar_along_arc(raw_cum, dedup_elevs, target_s)

	elevs = _apply_freehand_ramps(res_cum, elevs)

	var relaxed := _auto_relax_tight_bends(resampled, elevs, level)
	resampled = relaxed["points"]
	elevs = relaxed["elevations"]

	var validation := _validate_polyline(resampled, elevs, level, start_term_dir, end_term_dir)
	var prefix_pts := PackedVector2Array()
	var prefix_elevs := PackedFloat32Array()
	if not bool(validation["valid"]):
		var prefix := extract_valid_prefix(resampled, elevs, level, start_term_dir)
		if bool(prefix["found"]):
			prefix_pts = prefix["points"]
			prefix_elevs = prefix["elevations"]

	return {
		"points": resampled,
		"elevations": elevs,
		"valid": validation["valid"],
		"reason": validation["reason"],
		"invalid_points": validation["invalid_points"],
		"valid_prefix_points": prefix_pts,
		"valid_prefix_elevations": prefix_elevs,
	}


static func build_snap_stroke(
	waypoints: PackedVector2Array,
	waypoint_elevs: PackedFloat32Array,
	level: LevelData,
	start_term_dir: Vector2 = Vector2.ZERO,
	end_term_dir: Vector2 = Vector2.ZERO
) -> Dictionary:
	if waypoints.size() < 2:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Ajoute au moins 2 points.",
			"invalid_points": PackedVector2Array(),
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
			var e_interp := ea
			if j == 0:
				e_interp = ea
			elif j == sub_pts.size() - 1:
				e_interp = eb
			elif absf(ea - eb) < 0.01:
				e_interp = ea
			else:
				e_interp = lerpf(ea, eb, frac)
			ctrl_elevs.append(e_interp)

	if ctrl_pts.size() < 2:
		return {
			"points": PackedVector2Array(),
			"elevations": PackedFloat32Array(),
			"valid": false,
			"reason": "Points trop proches.",
			"invalid_points": PackedVector2Array(),
		}

	# Generate centripetal Catmull-Rom spline with water-aware compact ramp elevations
	var spline_data := _catmull_rom_with_scalars(ctrl_pts, ctrl_elevs, RESAMPLE_STEP, level)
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

	var relaxed := _auto_relax_tight_bends(resampled, final_elevs, level)
	resampled = relaxed["points"]
	final_elevs = relaxed["elevations"]

	var validation := _validate_polyline(resampled, final_elevs, level, start_term_dir, end_term_dir)
	var valid: bool = bool(validation["valid"]) and not astar_failed
	var reason: String = str(validation["reason"])
	if astar_failed and reason.is_empty():
		reason = "Passe en mode Pont (Molette ou touche 2) pour franchir la rivière !"

	return {
		"points": resampled,
		"elevations": final_elevs,
		"valid": valid,
		"reason": reason,
		"invalid_points": validation["invalid_points"],
	}


static func find_snap_target(
	world_pos: Vector2,
	strokes: Array,
	target_elev: float,
	radius: float = 28.0
) -> Dictionary:
	var best_term := {"snapped": false, "distance": radius + 1.0}
	var best_road := {"snapped": false, "distance": radius + 1.0}
	var best_cross := {"snapped": false, "distance": radius + 1.0}

	for s_var in strokes:
		var s: RoadStroke = s_var
		if s.points.is_empty():
			continue
		if s.is_fixed:
			var snap_pt := s.points[-1] if s.terminal_type == "in" else s.points[0]
			var idx := s.points.size() - 1 if s.terminal_type == "in" else 0
			var term_dir := (s.points[-1] - s.points[0]).normalized() if s.points.size() >= 2 else Vector2.ZERO
			var d := world_pos.distance_to(snap_pt)
			if d <= radius and d < float(best_term["distance"]):
				best_term = {
					"snapped": true,
					"pos": snap_pt,
					"stroke_id": s.id,
					"point_idx": idx,
					"elevation": 0.0,
					"terminal_type": s.terminal_type,
					"terminal_dir": term_dir,
					"cross_tier": false,
					"distance": d,
				}
		else:
			var info := s.closest_point_info(world_pos)
			var d := float(info["distance"])
			var elev := float(info["elevation"])
			if d <= radius:
				if absf(elev - target_elev) < 0.45 and d < float(best_road["distance"]):
					best_road = {
						"snapped": true,
						"pos": info["point"],
						"stroke_id": s.id,
						"point_idx": int(info["index"]),
						"elevation": elev,
						"terminal_type": "",
						"terminal_dir": Vector2.ZERO,
						"cross_tier": false,
						"distance": d,
					}
				elif absf(elev - target_elev) >= 0.45 and d < float(best_cross["distance"]):
					best_cross = {
						"snapped": true,
						"pos": info["point"],
						"stroke_id": s.id,
						"point_idx": int(info["index"]),
						"elevation": elev,
						"terminal_type": "",
						"terminal_dir": Vector2.ZERO,
						"cross_tier": true,
						"distance": d,
					}

	if bool(best_term["snapped"]):
		return best_term
	if bool(best_road["snapped"]):
		return best_road
	if bool(best_cross["snapped"]):
		return best_cross
	return {
		"snapped": false,
		"pos": world_pos,
		"stroke_id": -1,
		"point_idx": -1,
		"elevation": target_elev,
		"terminal_type": "",
		"terminal_dir": Vector2.ZERO,
		"cross_tier": false,
		"distance": INF,
	}


static func compute_stroke_junctions(target: RoadStroke, strokes: Array) -> Array[int]:
	var junctions: Array[int] = [0]
	var last_idx := target.points.size() - 1
	if last_idx <= 0:
		return junctions
	junctions.append(last_idx)

	for other_var in strokes:
		var other: RoadStroke = other_var
		if other.points.size() < 2:
			continue

		# 1. At-grade segment-segment intersections (including self-crossings)
		for i in range(target.points.size() - 1):
			var ea := 0.5 * (RoadGraph._get_elev(target, i) + RoadGraph._get_elev(target, i + 1))
			for j in range(other.points.size() - 1):
				if other.id == target.id and absi(i - j) < 6:
					continue
				var eb := 0.5 * (RoadGraph._get_elev(other, j) + RoadGraph._get_elev(other, j + 1))
				if absf(ea - eb) >= RoadGraph.ELEV_TOLERANCE:
					continue
				var hit := RoadGraph._segment_intersect(
					target.points[i], target.points[i + 1],
					other.points[j], other.points[j + 1]
				)
				if bool(hit["hit"]):
					var t := float(hit["t"])
					var j_idx := i if t < 0.5 else i + 1
					junctions.append(j_idx)

		if other.id == target.id:
			continue

		# 2. Endpoints of other strokes connecting onto the interior of target
		var check_ends := [0, other.points.size() - 1]
		for end_pt_idx in check_ends:
			var pt := other.points[end_pt_idx]
			var elev := RoadGraph._get_elev(other, end_pt_idx)
			var info := target.closest_point_info(pt)
			var d := float(info["distance"])
			var t_elev := float(info["elevation"])
			var t_idx := int(info["index"])
			if d <= RoadGraph.SNAP_CONNECT_RADIUS and absf(elev - t_elev) < RoadGraph.ELEV_TOLERANCE:
				if t_idx > 1 and t_idx < last_idx - 1:
					junctions.append(t_idx)

	junctions.sort()
	var merged: Array[int] = [0]
	for idx in junctions:
		if idx <= 0 or idx >= last_idx:
			continue
		if idx - merged[-1] > 2 and (last_idx - idx) > 2:
			merged.append(idx)
	if merged[-1] != last_idx:
		merged.append(last_idx)
	return merged


static func find_erase_span(world_pos: Vector2, strokes: Array, hit_radius: float = 18.0) -> Dictionary:
	var best_stroke: RoadStroke = null
	var best_dist := hit_radius
	var best_pt_idx := 0

	for s_var in strokes:
		var s: RoadStroke = s_var
		if s.is_fixed or s.points.size() < 2:
			continue
		var info := s.closest_point_info(world_pos)
		var d := float(info["distance"])
		if d < best_dist:
			best_dist = d
			best_stroke = s
			best_pt_idx = int(info["index"])

	if best_stroke == null:
		return {"found": false}

	var junctions := compute_stroke_junctions(best_stroke, strokes)
	var start_idx := 0
	var end_idx := best_stroke.points.size() - 1
	for k in range(junctions.size() - 1):
		if best_pt_idx >= junctions[k] and best_pt_idx <= junctions[k + 1]:
			start_idx = junctions[k]
			end_idx = junctions[k + 1]
			break

	var slice_pts := PackedVector2Array()
	var slice_elevs := PackedFloat32Array()
	for i in range(start_idx, end_idx + 1):
		slice_pts.append(best_stroke.points[i])
		slice_elevs.append(best_stroke.elevations[i] if i < best_stroke.elevations.size() else 0.0)

	return {
		"found": true,
		"stroke_id": best_stroke.id,
		"start_idx": start_idx,
		"end_idx": end_idx,
		"points": slice_pts,
		"elevations": slice_elevs,
	}


static func erase_span_from_strokes(strokes: Array, span: Dictionary, next_id: int) -> Dictionary:
	if not bool(span.get("found", false)):
		return {"strokes": strokes, "next_id": next_id}

	var target_id := int(span["stroke_id"])
	var start_idx := int(span["start_idx"])
	var end_idx := int(span["end_idx"])
	var out_strokes: Array = []
	var cur_next_id := next_id

	for s_var in strokes:
		var s: RoadStroke = s_var
		if s.id != target_id or s.is_fixed:
			out_strokes.append(s)
			continue

		# Prefix [0 .. start_idx]
		if start_idx >= 2:
			var p_pts := PackedVector2Array()
			var p_elevs := PackedFloat32Array()
			for i in range(0, start_idx + 1):
				p_pts.append(s.points[i])
				p_elevs.append(s.elevations[i] if i < s.elevations.size() else 0.0)
			if _polyline_length(p_pts) >= 18.0:
				var pre := RoadStroke.new()
				pre.id = cur_next_id
				cur_next_id += 1
				pre.points = p_pts
				pre.elevations = p_elevs
				pre.recompute_concrete()
				out_strokes.append(pre)

		# Suffix [end_idx .. last]
		var last_idx := s.points.size() - 1
		if last_idx - end_idx >= 2:
			var s_pts := PackedVector2Array()
			var s_elevs := PackedFloat32Array()
			for i in range(end_idx, last_idx + 1):
				s_pts.append(s.points[i])
				s_elevs.append(s.elevations[i] if i < s.elevations.size() else 0.0)
			if _polyline_length(s_pts) >= 18.0:
				var suf := RoadStroke.new()
				suf.id = cur_next_id
				cur_next_id += 1
				suf.points = s_pts
				suf.elevations = s_elevs
				suf.recompute_concrete()
				out_strokes.append(suf)

	return {"strokes": out_strokes, "next_id": cur_next_id}


static func _validate_polyline(
	pts: PackedVector2Array,
	elevs: PackedFloat32Array,
	level: LevelData,
	start_term_dir: Vector2 = Vector2.ZERO,
	end_term_dir: Vector2 = Vector2.ZERO
) -> Dictionary:
	var invalid_pts := PackedVector2Array()
	var reason := ""

	var total_len := _polyline_length(pts)
	if total_len < MIN_STROKE_LENGTH:
		return {
			"valid": false,
			"reason": "Tronçon trop court (min. 26 px).",
			"invalid_points": invalid_pts,
		}

	# 1. Steep elevation ramp check (scaled by elevation jump + per-segment slope check)
	var tier_delta := maxf(1.0, absf(elevs[-1] - elevs[0])) if elevs.size() >= 2 else 1.0
	if elevs.size() >= 2 and absf(elevs[-1] - elevs[0]) >= 0.85 and total_len < MIN_RAMP_SPAN * tier_delta:
		@warning_ignore("integer_division")
		invalid_pts.append(pts[pts.size() / 2])
		return {
			"valid": false,
			"reason": "Rampe de pont trop raide ! Allonge le tracé.",
			"invalid_points": invalid_pts,
		}
	if elevs.size() == pts.size():
		for i in range(pts.size() - 1):
			var seg_len := maxf(pts[i].distance_to(pts[i + 1]), 1.0)
			var slope := absf(elevs[i + 1] - elevs[i]) / seg_len
			if slope > 0.068:
				invalid_pts.append(pts[i].lerp(pts[i + 1], 0.5))
				return {
					"valid": false,
					"reason": "Rampe de pont trop raide ! Allonge le tracé.",
					"invalid_points": invalid_pts,
				}

	# 2. Terminal tangent alignment check
	if start_term_dir.length_squared() > 0.5 and pts.size() >= 2:
		var look_i := mini(2, pts.size() - 1)
		var out_dir := (pts[look_i] - pts[0]).normalized()
		if out_dir.dot(start_term_dir) < -0.15:
			invalid_pts.append(pts[0])
			reason = "Angle trop brusque en sortie d'entrée !"

	if end_term_dir.length_squared() > 0.5 and pts.size() >= 2:
		var look_j := maxi(0, pts.size() - 3)
		var in_dir := (pts[-1] - pts[look_j]).normalized()
		if in_dir.dot(end_term_dir) < -0.15:
			invalid_pts.append(pts[-1])
			if reason.is_empty():
				reason = "Angle trop brusque à l'arrivée sur la sortie !"

	# 3. Obstacle / river collision check
	for i in range(pts.size()):
		var p := pts[i]
		var e := elevs[i] if i < elevs.size() else 0.0
		if level.is_point_blocked(p, e, 10.0):
			invalid_pts.append(p)
			if reason.is_empty():
				reason = level.get_block_reason(p, e, 10.0)

	# 4. Minimum turning radius & sharp bend check
	for i in range(1, pts.size() - 1):
		if _is_point_turn_invalid(pts, i, MIN_TURN_RADIUS):
			invalid_pts.append(pts[i])
			if reason.is_empty():
				reason = "Virage trop serré ! Élargis la courbe."

	return {
		"valid": reason.is_empty(),
		"reason": reason,
		"invalid_points": invalid_pts,
	}


static func _is_point_turn_invalid(pts: PackedVector2Array, i: int, min_radius: float) -> bool:
	if i < 1 or i >= pts.size() - 1:
		return false
	var v1 := pts[i] - pts[i - 1]
	var v2 := pts[i + 1] - pts[i]
	var a := v1.length()
	var b := v2.length()
	if a >= 1.0 and b >= 1.0:
		var theta := absf(v1.angle_to(v2))
		var c := pts[i - 1].distance_to(pts[i + 1])
		var area := 0.5 * absf(v1.cross(v2))
		var r := (a * b * c) / (4.0 * area) if area > 0.001 else INF
		if theta > MAX_SINGLE_STEP_ANGLE or (theta > 0.14 and r < min_radius):
			return true

	if i >= 2 and i <= pts.size() - 3:
		var w1 := pts[i] - pts[i - 2]
		var w2 := pts[i + 2] - pts[i]
		var wa := w1.length()
		var wb := w2.length()
		if wa > 2.0 and wb > 2.0:
			var wtheta := absf(w1.angle_to(w2))
			var wc := pts[i - 2].distance_to(pts[i + 2])
			var warea := 0.5 * absf(w1.cross(w2))
			var wr := (wa * wb * wc) / (4.0 * warea) if warea > 0.001 else INF
			if wtheta > deg_to_rad(88.0) or (wtheta > 0.20 and wr < min_radius):
				return true
	return false


static func _auto_relax_tight_bends(
	pts: PackedVector2Array,
	elevs: PackedFloat32Array,
	level: LevelData
) -> Dictionary:
	var n := pts.size()
	if n < 5:
		return {"points": pts, "elevations": elevs}

	var cur := pts.duplicate()
	var moved := false
	for _pass in range(8):
		var next := cur.duplicate()
		var pass_moved := false
		for i in range(1, n - 1):
			var is_tight := _is_point_turn_invalid(cur, i, MIN_TURN_RADIUS + 4.0)
			var neighbor_tight := _is_point_turn_invalid(cur, i - 1, MIN_TURN_RADIUS + 4.0) or _is_point_turn_invalid(cur, i + 1, MIN_TURN_RADIUS + 4.0)
			if not is_tight and not neighbor_tight:
				continue
			# Leave extreme hairpins (> 130 deg over a 4-step window) unrelaxed so impossible U-turns still reject
			var back_i := maxi(0, i - 4)
			var fwd_i := mini(n - 1, i + 4)
			if back_i < i and fwd_i > i:
				var d_in := (cur[i] - cur[back_i]).normalized()
				var d_out := (cur[fwd_i] - cur[i]).normalized()
				if d_in.dot(d_out) < -0.64:
					continue

			var candidate := cur[i] * 0.5 + 0.25 * (cur[i - 1] + cur[i + 1])
			var e := elevs[i] if i < elevs.size() else 0.0
			if not level.is_point_blocked(candidate, e, 10.0):
				next[i] = candidate
				pass_moved = true
		cur = next
		if pass_moved:
			moved = true
		else:
			break

	if not moved:
		return {"points": pts, "elevations": elevs}

	var cum_before := _cumulative_lengths(cur)
	var resampled := _resample_polyline(cur, RESAMPLE_STEP)
	var cum_after := _cumulative_lengths(resampled)
	var total_before := maxf(cum_before[-1], 0.001)
	var total_after := maxf(cum_after[-1], 0.001)
	var new_elevs := PackedFloat32Array()
	new_elevs.resize(resampled.size())
	for k in range(resampled.size()):
		var s := (cum_after[k] / total_after) * total_before
		new_elevs[k] = _sample_scalar_along_arc(cum_before, elevs, s)
	return {"points": resampled, "elevations": new_elevs}


static func extract_valid_prefix(
	pts: PackedVector2Array,
	elevs: PackedFloat32Array,
	level: LevelData,
	start_term_dir: Vector2 = Vector2.ZERO
) -> Dictionary:
	var empty := {
		"found": false,
		"points": PackedVector2Array(),
		"elevations": PackedFloat32Array(),
	}
	if pts.size() < 4:
		return empty

	if start_term_dir.length_squared() > 0.5:
		var look_i := mini(2, pts.size() - 1)
		if (pts[look_i] - pts[0]).normalized().dot(start_term_dir) < -0.15:
			return empty

	var first_bad := pts.size()
	for i in range(pts.size()):
		var e := elevs[i] if i < elevs.size() else 0.0
		if level.is_point_blocked(pts[i], e, 10.0) or _is_point_turn_invalid(pts, i, MIN_TURN_RADIUS):
			first_bad = i
			break

	if first_bad >= pts.size() or first_bad <= 3:
		return empty

	var cut_idx := maxi(2, first_bad - 2)
	var pre_pts := PackedVector2Array()
	var pre_elevs := PackedFloat32Array()
	for i in range(cut_idx + 1):
		pre_pts.append(pts[i])
		pre_elevs.append(elevs[i] if i < elevs.size() else 0.0)

	if _polyline_length(pre_pts) < 36.0:
		return empty

	var check := _validate_polyline(pre_pts, pre_elevs, level, start_term_dir, Vector2.ZERO)
	if not bool(check["valid"]):
		return empty

	return {
		"found": true,
		"points": pre_pts,
		"elevations": pre_elevs,
	}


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


static func _build_water_aware_span_elevations(
	span_pts: PackedVector2Array,
	ea: float,
	eb: float,
	level: LevelData
) -> PackedFloat32Array:
	var out := PackedFloat32Array()
	out.resize(span_pts.size())
	if span_pts.is_empty():
		return out
	if absf(ea - eb) < 0.01 or span_pts.size() == 1:
		out.fill(ea)
		if out.size() > 1:
			out[-1] = eb
		return out

	var cum := _cumulative_lengths(span_pts)
	var total := maxf(cum[-1], 0.001)
	var tier_delta := absf(eb - ea)
	var ramp := minf(RAMP_LENGTH * tier_delta, total * 0.72)

	var water_start := -1.0
	var water_end := -1.0
	if level != null:
		for k in range(span_pts.size()):
			if level.is_point_in_water(span_pts[k], 12.0):
				if water_start < 0.0:
					water_start = cum[k]
				water_end = cum[k]

	var ramp_start := 0.0
	var ramp_end := total
	if eb > ea:
		if water_start >= 0.0:
			ramp_end = clampf(water_start - 4.0, ramp, total)
			ramp_start = maxf(0.0, ramp_end - ramp)
		else:
			ramp_end = total
			ramp_start = maxf(0.0, total - ramp)
	else:
		if water_end >= 0.0:
			ramp_start = clampf(water_end + 4.0, 0.0, maxf(0.0, total - ramp))
			ramp_end = minf(total, ramp_start + ramp)
		else:
			ramp_start = 0.0
			ramp_end = minf(total, ramp)

	var span := maxf(ramp_end - ramp_start, 0.001)
	for k in range(span_pts.size()):
		var s := cum[k]
		if s <= ramp_start:
			out[k] = ea
		elif s >= ramp_end:
			out[k] = eb
		else:
			var t := clampf((s - ramp_start) / span, 0.0, 1.0)
			var u := t * t * (3.0 - 2.0 * t)
			out[k] = lerpf(ea, eb, u)
	out[0] = ea
	out[-1] = eb
	return out


static func _apply_freehand_ramps(cum: PackedFloat32Array, elevs: PackedFloat32Array) -> PackedFloat32Array:
	var n := elevs.size()
	if n < 2:
		return elevs.duplicate()
	var tiers := PackedFloat32Array()
	tiers.resize(n)
	for i in range(n):
		tiers[i] = float(roundi(elevs[i]))

	var total := maxf(cum[-1], 0.001)
	var ramps: Array[Dictionary] = []
	var prev_tier := tiers[0]
	for i in range(1, n):
		if absf(tiers[i] - prev_tier) >= 0.5:
			var s_trans := cum[i]
			var from_e := prev_tier
			var to_e := tiers[i]
			var tier_delta := maxf(1.0, absf(to_e - from_e))
			var r_len := RAMP_LENGTH * tier_delta
			var r_start := s_trans
			var r_end := s_trans
			if to_e > from_e:
				if s_trans < r_len:
					r_start = 0.0
					r_end = minf(total, r_len)
				else:
					r_end = s_trans
					r_start = maxf(0.0, s_trans - r_len)
			else:
				if total - s_trans < r_len:
					r_end = total
					r_start = maxf(0.0, total - r_len)
				else:
					r_start = s_trans
					r_end = minf(total, s_trans + r_len)
			ramps.append({
				"start": r_start,
				"end": r_end,
				"from": from_e,
				"to": to_e,
			})
			prev_tier = to_e

	if ramps.is_empty():
		return tiers

	var out := tiers.duplicate()
	for r in ramps:
		var r_start := float(r["start"])
		var r_end := float(r["end"])
		var from_e := float(r["from"])
		var to_e := float(r["to"])
		var span := maxf(r_end - r_start, 0.001)
		for i in range(n):
			var s := cum[i]
			if s >= r_start and s <= r_end:
				var t := clampf((s - r_start) / span, 0.0, 1.0)
				var u := t * t * (3.0 - 2.0 * t)
				out[i] = lerpf(from_e, to_e, u)
	out[0] = tiers[0]
	out[n - 1] = tiers[n - 1]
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
		@warning_ignore("integer_division")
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
			@warning_ignore("integer_division")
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
	step_px: float,
	level: LevelData = null
) -> Dictionary:
	if pts.size() < 2:
		return {"points": pts.duplicate(), "elevations": scalars.duplicate()}
	if pts.size() == 2:
		var line_pts := _resample_polyline(pts, step_px * 0.5)
		var e0 := scalars[0] if scalars.size() > 0 else 0.0
		var e1 := scalars[1] if scalars.size() > 1 else e0
		var line_elevs := _build_water_aware_span_elevations(line_pts, e0, e1, level)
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

		var span_pts := PackedVector2Array()
		for s in range(0, samples + 1):
			var u := float(s) / float(samples)
			var t := lerpf(t1, t2, u)
			span_pts.append(_eval_catmull_rom(p0, p1, p2, p3, t0, t1, t2, t3, t))

		var span_elevs := _build_water_aware_span_elevations(span_pts, e1, e2, level)
		var start_s := 0 if i == 0 else 1
		for s in range(start_s, span_pts.size()):
			out_pts.append(span_pts[s])
			out_elevs.append(span_elevs[s])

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
