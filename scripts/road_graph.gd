class_name RoadGraph
extends RefCounted

const SNAP_CONNECT_RADIUS := 30.0
const ELEV_TOLERANCE := 0.28
const BASE_STRAIGHT_SPEED := 215.0
const MIN_CURVE_SPEED := 115.0

var nodes: Array[Dictionary] = []
var edges: Array[Dictionary] = []
var conflict_zones: Array[Dictionary] = []
var in_nodes: Dictionary = {} # terminal_id -> node_id
var out_nodes_by_color: Dictionary = {} # color_id -> Array[int]
var dist_to_goal: Dictionary = {} # color_id -> Dictionary[node_id -> float]


func build(strokes: Array) -> void:
	nodes.clear()
	edges.clear()
	conflict_zones.clear()
	in_nodes.clear()
	out_nodes_by_color.clear()
	dist_to_goal.clear()

	if strokes.is_empty():
		return

	# Step A: Detect all at-grade segment-segment intersections
	# splits[stroke_id][seg_idx] = Array of {t, pair_id, pos}
	var splits: Dictionary = {}
	var pair_counter := 0
	var pair_positions: Dictionary = {}
	var recorded_pair_hits: Dictionary = {} # "%d_%d" -> Array[Vector2]

	for si in range(strokes.size()):
		var s_a: RoadStroke = strokes[si]
		if s_a.points.size() < 2:
			continue
		for sj in range(si, strokes.size()):
			var s_b: RoadStroke = strokes[sj]
			if s_b.points.size() < 2:
				continue
			var pair_key := "%d_%d" % [s_a.id, s_b.id]
			for i in range(s_a.points.size() - 1):
				var j_start := i + 6 if si == sj else 0
				for j in range(j_start, s_b.points.size() - 1):
					var ea := 0.5 * (_get_elev(s_a, i) + _get_elev(s_a, i + 1))
					var eb := 0.5 * (_get_elev(s_b, j) + _get_elev(s_b, j + 1))
					if absf(ea - eb) >= ELEV_TOLERANCE:
						continue
					var hit := _segment_intersect(
						s_a.points[i], s_a.points[i + 1],
						s_b.points[j], s_b.points[j + 1]
					)
					if bool(hit["hit"]):
						var t := float(hit["t"])
						var u := float(hit["u"])
						var a_end := (i == 0 and t <= 0.02) or (i == s_a.points.size() - 2 and t >= 0.98)
						var b_end := (j == 0 and u <= 0.02) or (j == s_b.points.size() - 2 and u >= 0.98)
						if a_end or b_end:
							continue
						var hit_pos: Vector2 = hit["pos"]
						var already_hit := false
						var existing_hits: Array = recorded_pair_hits.get(pair_key, [])
						for ep_var in existing_hits:
							if Vector2(ep_var).distance_to(hit_pos) < 8.0:
								already_hit = true
								break
						if already_hit:
							continue
						existing_hits.append(hit_pos)
						recorded_pair_hits[pair_key] = existing_hits
						var t_clamped := clampf(t, 0.02, 0.98)
						var u_clamped := clampf(u, 0.02, 0.98)
						var pid := pair_counter
						pair_counter += 1
						pair_positions[pid] = hit_pos
						_add_split(splits, s_a.id, i, t_clamped, pid, hit_pos)
						_add_split(splits, s_b.id, j, u_clamped, pid, hit_pos)

	# Step B: Create nodes & directed edges along each stroke
	var stroke_first_node: Dictionary = {}
	var stroke_last_node: Dictionary = {}
	var stroke_meta: Dictionary = {}
	var pair_nodes: Dictionary = {} # pair_id -> Array[int]

	for s_var in strokes:
		var s: RoadStroke = s_var
		if s.points.size() < 2:
			continue
		stroke_meta[s.id] = s

		var prev_node := _create_node(
			s.points[0],
			_get_elev(s, 0),
			s.id,
			0,
			s.terminal_type,
			s.color_id
		)
		stroke_first_node[s.id] = prev_node

		for i in range(s.points.size() - 1):
			var p0 := s.points[i]
			var p1 := s.points[i + 1]
			var e0 := _get_elev(s, i)
			var e1 := _get_elev(s, i + 1)

			var seg_splits: Array = []
			if splits.has(s.id) and splits[s.id].has(i):
				seg_splits = splits[s.id][i]
				seg_splits.sort_custom(func(a, b): return float(a["t"]) < float(b["t"]))

			for sp in seg_splits:
				var t := float(sp["t"])
				var pos := p0.lerp(p1, t)
				var elev := lerpf(e0, e1, t)
				var sp_node := _create_node(pos, elev, s.id, i, "", "")
				_add_edge(prev_node, sp_node, s.id)
				var pid := int(sp["pair_id"])
				if not pair_nodes.has(pid):
					pair_nodes[pid] = []
				pair_nodes[pid].append(sp_node)
				prev_node = sp_node

			var next_node := _create_node(
				p1,
				e1,
				s.id,
				i + 1,
				s.terminal_type,
				s.color_id
			)
			_add_edge(prev_node, next_node, s.id)
			prev_node = next_node

		stroke_last_node[s.id] = prev_node

		if s.is_fixed:
			if s.terminal_type == "in":
				in_nodes[s.terminal_id] = stroke_first_node[s.id]
			elif s.terminal_type == "out":
				if not out_nodes_by_color.has(s.color_id):
					out_nodes_by_color[s.color_id] = []
				out_nodes_by_color[s.color_id].append(stroke_last_node[s.id])

	# Step C: Link crossing nodes at intersections (preserving legal turn angles) & assign conflict zones
	for pid in pair_nodes.keys():
		var p_list: Array = pair_nodes[pid]
		if p_list.size() < 2:
			continue
		var na := int(p_list[0])
		var nb := int(p_list[1])
		var center: Vector2 = pair_positions[pid]
		var elev := 0.5 * (float(nodes[na]["elevation"]) + float(nodes[nb]["elevation"]))
		var cz_id := _create_conflict_zone(center, elev, 22.0)
		nodes[na]["conflict_zone_id"] = cz_id
		nodes[nb]["conflict_zone_id"] = cz_id

		_connect_crossing_turns(na, nb)
		_connect_crossing_turns(nb, na)

	# Step D: Connect stroke starts and ends to nearby strokes/terminals
	for s_var in strokes:
		var s: RoadStroke = s_var
		if s.is_fixed or s.points.size() < 2:
			continue

		var start_nid := int(stroke_first_node[s.id])
		var start_pos: Vector2 = nodes[start_nid]["pos"]
		var start_elev := float(nodes[start_nid]["elevation"])
		var start_dir := (s.points[1] - s.points[0]).normalized()
		var host_in := _find_nearest_host_node(start_pos, start_elev, s.id, strokes, stroke_meta, true, start_dir)
		if host_in >= 0:
			_add_edge(host_in, start_nid, s.id)

		var end_nid := int(stroke_last_node[s.id])
		var end_pos: Vector2 = nodes[end_nid]["pos"]
		var end_elev := float(nodes[end_nid]["elevation"])
		if s.points.size() >= 6 and absf(start_elev - end_elev) < ELEV_TOLERANCE and end_pos.distance_to(start_pos) <= SNAP_CONNECT_RADIUS:
			_add_edge(end_nid, start_nid, s.id)
		var end_dir := (s.points[-1] - s.points[-2]).normalized()
		var host_out := _find_nearest_host_node(end_pos, end_elev, s.id, strokes, stroke_meta, false, end_dir)
		if host_out >= 0:
			_add_edge(end_nid, host_out, s.id)

	# Assign conflict zones to any merge node (multiple incoming edges),
	# excluding downstream nodes whose incoming edges only originate from the same crossing.
	for nid in range(nodes.size()):
		var n: Dictionary = nodes[nid]
		var in_e: Array = n["in_edges"]
		if in_e.size() >= 2 and int(n["conflict_zone_id"]) < 0:
			var shared_from_cz := -1
			var all_same_crossing := true
			for in_eid_var in in_e:
				var from_nid := int(edges[int(in_eid_var)]["from"])
				var from_cz := int(nodes[from_nid]["conflict_zone_id"])
				if from_cz < 0:
					all_same_crossing = false
					break
				if shared_from_cz < 0:
					shared_from_cz = from_cz
				elif shared_from_cz != from_cz:
					all_same_crossing = false
					break
			if not all_same_crossing:
				var cz_id := _create_conflict_zone(n["pos"], float(n["elevation"]), 20.0)
				n["conflict_zone_id"] = cz_id

	# Inherit real tangent direction for zero-length snap edges before curvature pass
	for eid in range(edges.size()):
		var ez: Dictionary = edges[eid]
		var f_nid := int(ez["from"])
		var t_nid := int(ez["to"])
		if Vector2(nodes[f_nid]["pos"]).distance_squared_to(Vector2(nodes[t_nid]["pos"])) <= 0.0001:
			var to_out: Array = nodes[t_nid]["out_edges"]
			var from_in: Array = nodes[f_nid]["in_edges"]
			if not to_out.is_empty():
				ez["dir"] = edges[int(to_out[0])]["dir"]
			elif not from_in.is_empty():
				ez["dir"] = edges[int(from_in[0])]["dir"]

	# Step E: Compute max_speed per edge from curvature
	for eid in range(edges.size()):
		var e: Dictionary = edges[eid]
		var from_n: Dictionary = nodes[int(e["from"])]
		var to_n: Dictionary = nodes[int(e["to"])]
		var dir: Vector2 = e["dir"]
		var min_dot := 1.0

		for in_eid in from_n["in_edges"]:
			var prev_dir: Vector2 = edges[int(in_eid)]["dir"]
			min_dot = minf(min_dot, prev_dir.dot(dir))
		for out_eid in to_n["out_edges"]:
			var next_dir: Vector2 = edges[int(out_eid)]["dir"]
			min_dot = minf(min_dot, dir.dot(next_dir))

		var curve_t := clampf((min_dot + 0.2) / 1.2, 0.0, 1.0)
		e["max_speed"] = lerpf(MIN_CURVE_SPEED, BASE_STRAIGHT_SPEED, curve_t)

	# Step F: Reverse Dijkstra per destination color
	for color_id in out_nodes_by_color.keys():
		dist_to_goal[color_id] = _compute_reverse_dijkstra(out_nodes_by_color[color_id])


func get_missing_connections(level: LevelData) -> Array[String]:
	var missing: Array[String] = []
	for term in level.terminals:
		if str(term["type"]) != "in":
			continue
		var tid := str(term["id"])
		var src_color := str(term["color_id"])
		if not in_nodes.has(tid):
			missing.append(tid)
			continue
		var start_nid := int(in_nodes[tid])
		var flows: Dictionary = term.get("flows", {})
		var required_colors: Array[String] = []
		if flows.is_empty():
			required_colors = level.get_other_color_ids(src_color)
		else:
			for c_key in flows.keys():
				if float(flows[c_key]) > 0.0:
					required_colors.append(str(c_key))

		for target_color in required_colors:
			if not dist_to_goal.has(target_color):
				missing.append("%s->%s" % [tid, target_color])
				continue
			var table: Dictionary = dist_to_goal[target_color]
			if not table.has(start_nid) or float(table[start_nid]) >= INF * 0.5:
				missing.append("%s->%s" % [tid, target_color])
	return missing


func find_path(start_node: int, color_id: String, rng: RandomNumberGenerator) -> Array[int]:
	var path: Array[int] = []
	if start_node < 0 or start_node >= nodes.size():
		return path
	if not dist_to_goal.has(color_id):
		return path

	var table: Dictionary = dist_to_goal[color_id]
	if not table.has(start_node):
		return path

	var goals: Array = out_nodes_by_color.get(color_id, [])
	var cur := start_node
	var visited: Dictionary = {cur: true}
	var max_steps := nodes.size() + 4

	for _step in range(max_steps):
		if goals.has(cur):
			return path
		var out_e: Array = nodes[cur]["out_edges"]
		if out_e.is_empty():
			return []

		var best_eid := -1
		var best_score := INF
		for eid_var in out_e:
			var eid := int(eid_var)
			var to_nid := int(edges[eid]["to"])
			if visited.has(to_nid):
				continue
			if not table.has(to_nid):
				continue
			var rem := float(table[to_nid])
			var edge_cost := _edge_travel_cost(eid)
			var jitter := rng.randf_range(0.96, 1.04)
			var total := (edge_cost + rem) * jitter
			if total < best_score:
				best_score = total
				best_eid = eid

		if best_eid < 0:
			return []
		path.append(best_eid)
		cur = int(edges[best_eid]["to"])
		visited[cur] = true

	return []


func _compute_reverse_dijkstra(goal_nodes: Array) -> Dictionary:
	var dist: Dictionary = {}
	var frontier: Array[int] = []
	for g_var in goal_nodes:
		var gid := int(g_var)
		dist[gid] = 0.0
		frontier.append(gid)

	while not frontier.is_empty():
		var best_i := 0
		var best_d := float(dist[frontier[0]])
		for i in range(1, frontier.size()):
			var d := float(dist[frontier[i]])
			if d < best_d:
				best_d = d
				best_i = i
		var cur := frontier[best_i]
		frontier.remove_at(best_i)

		var in_e: Array = nodes[cur]["in_edges"]
		for eid_var in in_e:
			var eid := int(eid_var)
			var prev_nid := int(edges[eid]["from"])
			var new_d := best_d + _edge_travel_cost(eid)
			if not dist.has(prev_nid) or new_d < float(dist[prev_nid]):
				dist[prev_nid] = new_d
				if not frontier.has(prev_nid):
					frontier.append(prev_nid)
	return dist


func _edge_travel_cost(eid: int) -> float:
	var e: Dictionary = edges[eid]
	var spd := maxf(float(e["max_speed"]), 10.0)
	var base := maxf(float(e["length"]), 1.0) / spd
	var to_cz := int(nodes[int(e["to"])]["conflict_zone_id"])
	if to_cz >= 0:
		base += 0.12
	return base


func _connect_crossing_turns(from_cross_nid: int, other_cross_nid: int) -> void:
	var in_e: Array = nodes[from_cross_nid]["in_edges"]
	var out_e: Array = nodes[other_cross_nid]["out_edges"]
	if in_e.is_empty() or out_e.is_empty():
		return
	var in_dir: Vector2 = edges[int(in_e[0])]["dir"]
	for out_eid_var in out_e:
		var out_eid := int(out_eid_var)
		var next_nid := int(edges[out_eid]["to"])
		var out_dir: Vector2 = edges[out_eid]["dir"]
		if in_dir.dot(out_dir) > -0.45:
			_add_edge(from_cross_nid, next_nid, int(nodes[other_cross_nid]["stroke_id"]))


func _find_nearest_host_node(
	pos: Vector2,
	elev: float,
	self_stroke_id: int,
	_strokes: Array,
	stroke_meta: Dictionary,
	for_start: bool,
	stroke_dir: Vector2 = Vector2.ZERO
) -> int:
	var best_nid := -1
	var best_dist := SNAP_CONNECT_RADIUS + 0.01
	var best_is_terminal := false

	for nid in range(nodes.size()):
		var n: Dictionary = nodes[nid]
		var host_sid := int(n["stroke_id"])
		if host_sid == self_stroke_id:
			continue
		var host_stroke: RoadStroke = stroke_meta.get(host_sid, null)
		if host_stroke == null:
			continue

		if absf(float(n["elevation"]) - elev) >= ELEV_TOLERANCE:
			continue

		if host_stroke.is_fixed:
			# Snap starts only to IN stubs (near their inner tip), ends only to OUT stubs (near their inner tip)
			if for_start and host_stroke.terminal_type != "in":
				continue
			if not for_start and host_stroke.terminal_type != "out":
				continue
			if for_start and int(n["point_idx"]) != host_stroke.points.size() - 1:
				continue
			if not for_start and int(n["point_idx"]) != 0:
				continue

		var host_pos: Vector2 = n["pos"]
		var d := pos.distance_to(host_pos)
		if d > SNAP_CONNECT_RADIUS:
			continue

		# Avoid backward hairpin hooks and sideways parallel-lane false snaps
		if not host_stroke.is_fixed and d > 4.0 and stroke_dir.length_squared() > 0.5:
			var conn_dir := (pos - host_pos).normalized() if for_start else (host_pos - pos).normalized()
			if conn_dir.dot(stroke_dir) < -0.25:
				continue
			if d > 14.0 and conn_dir.dot(stroke_dir) < 0.45:
				continue

		var is_term := host_stroke.is_fixed
		if (is_term and not best_is_terminal) or (is_term == best_is_terminal and d < best_dist):
			best_dist = d
			best_nid = nid
			best_is_terminal = is_term

	return best_nid


func _create_node(
	pos: Vector2,
	elevation: float,
	stroke_id: int,
	point_idx: int,
	terminal_type: String,
	color_id: String
) -> int:
	var nid := nodes.size()
	nodes.append({
		"id": nid,
		"pos": pos,
		"elevation": elevation,
		"stroke_id": stroke_id,
		"point_idx": point_idx,
		"out_edges": [],
		"in_edges": [],
		"conflict_zone_id": -1,
		"terminal_type": terminal_type,
		"color_id": color_id,
	})
	return nid


func _add_edge(from_nid: int, to_nid: int, stroke_id: int) -> int:
	if from_nid == to_nid:
		return -1
	for existing_eid in nodes[from_nid]["out_edges"]:
		if int(edges[int(existing_eid)]["to"]) == to_nid:
			return int(existing_eid)

	var p0: Vector2 = nodes[from_nid]["pos"]
	var p1: Vector2 = nodes[to_nid]["pos"]
	var delta := p1 - p0
	var length := delta.length()
	var dir := delta / length if length > 0.001 else Vector2.RIGHT
	if length <= 0.001:
		var prev_in: Array = nodes[from_nid]["in_edges"]
		if not prev_in.is_empty():
			dir = edges[int(prev_in[-1])]["dir"]

	var eid := edges.size()
	edges.append({
		"id": eid,
		"from": from_nid,
		"to": to_nid,
		"length": maxf(length, 1.0),
		"dir": dir,
		"max_speed": BASE_STRAIGHT_SPEED,
		"stroke_id": stroke_id,
	})
	nodes[from_nid]["out_edges"].append(eid)
	nodes[to_nid]["in_edges"].append(eid)
	return eid


func _create_conflict_zone(pos: Vector2, elevation: float, radius: float) -> int:
	var cid := conflict_zones.size()
	conflict_zones.append({
		"id": cid,
		"pos": pos,
		"elevation": elevation,
		"radius": radius,
	})
	return cid


static func _get_elev(s: RoadStroke, idx: int) -> float:
	if idx >= 0 and idx < s.elevations.size():
		return s.elevations[idx]
	return 0.0


static func _add_split(
	splits: Dictionary,
	stroke_id: int,
	seg_idx: int,
	t: float,
	pair_id: int,
	pos: Vector2
) -> void:
	if not splits.has(stroke_id):
		splits[stroke_id] = {}
	if not splits[stroke_id].has(seg_idx):
		splits[stroke_id][seg_idx] = []
	splits[stroke_id][seg_idx].append({"t": t, "pair_id": pair_id, "pos": pos})


static func _segment_intersect(a1: Vector2, a2: Vector2, b1: Vector2, b2: Vector2) -> Dictionary:
	var r := a2 - a1
	var s := b2 - b1
	var denom := r.cross(s)
	if absf(denom) < 0.0001:
		return {"hit": false}
	var qp := b1 - a1
	var t := qp.cross(s) / denom
	var u := qp.cross(r) / denom
	if t >= 0.0 and t <= 1.0 and u >= 0.0 and u <= 1.0:
		return {"hit": true, "t": t, "u": u, "pos": a1 + r * t}
	return {"hit": false}
