class_name TrafficSim
extends RefCounted

enum State { IDLE, RUNNING, JAMMED, COMPLETED }

const CAR_MIN_GAP := 38.0
const CAR_STOP_GAP := 30.0
const CAR_ACCEL := 230.0
const CAR_DECEL := 420.0
const GRIDLOCK_CAR_TIME := 9.5
const GRIDLOCK_MIN_CARS := 2
const SINGLE_CAR_FREEZE_LIMIT := 14.0
const SPAWN_JAM_LIMIT := 12.0
const PROGRESS_RESET_DIST := 14.0
const UNROUTED_LIMIT := 4.5

var state: int = State.IDLE
var level: LevelData = null
var graph: RoadGraph = null
var concrete_tons: float = 0.0

var sim_time: float = 0.0
var cars: Array[Dictionary] = []
var cars_delivered: int = 0
var speed_sum: float = 0.0
var speed_samples: int = 0
var avg_speed_kmh: float = 0.0
var efficiency_score: float = 0.0
var fail_reason: String = ""
var fail_kind: String = "" # "unconnected", "gridlock", or "spawn_backup"
var fail_pos: Vector2 = Vector2.ZERO
var fail_missing_pairs: Array[Dictionary] = []
var missing_connections: Array[String] = []

var _spawners: Array[Dictionary] = []
var _next_car_id: int = 1
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()


func reset() -> void:
	state = State.IDLE
	sim_time = 0.0
	cars.clear()
	cars_delivered = 0
	speed_sum = 0.0
	speed_samples = 0
	avg_speed_kmh = 0.0
	efficiency_score = 0.0
	fail_reason = ""
	fail_kind = ""
	fail_pos = Vector2.ZERO
	fail_missing_pairs.clear()
	missing_connections.clear()
	_spawners.clear()


func start(p_level: LevelData, p_graph: RoadGraph, p_concrete_tons: float) -> void:
	reset()
	level = p_level
	graph = p_graph
	concrete_tons = p_concrete_tons
	_rng.seed = 424242
	_next_car_id = 1
	state = State.RUNNING

	missing_connections = graph.get_missing_connections(level)
	fail_missing_pairs = collect_missing_pairs(level, graph)

	for term in level.terminals:
		if str(term["type"]) != "in":
			continue
		var tid := str(term["id"])
		var raw_flows: Dictionary = term.get("flows", {})
		var flows: Dictionary = {}
		if raw_flows.is_empty():
			var others := level.get_other_color_ids(str(term["color_id"]))
			var w := 1.0 / float(maxi(1, others.size()))
			for c in others:
				flows[c] = w
		else:
			var sum_w := 0.0
			for k in raw_flows.keys():
				var w := float(raw_flows[k])
				if w > 0.0:
					flows[str(k)] = w
					sum_w += w
			if sum_w > 0.0:
				for k in flows.keys():
					flows[k] = float(flows[k]) / sum_w

		var counts: Dictionary = {}
		for k in flows.keys():
			counts[k] = 0

		var sp_nid := int(graph.in_nodes.get(tid, -1))
		var sp_sid := int(graph.nodes[sp_nid]["stroke_id"]) if sp_nid >= 0 else -1
		_spawners.append({
			"terminal_id": tid,
			"label": str(term.get("label", tid)),
			"node_id": sp_nid,
			"stroke_id": sp_sid,
			"timer": float(term.get("spawn_offset", 0.2)),
			"interval": float(term.get("spawn_interval", 1.5)),
			"flows": flows,
			"spawned_counts": counts,
			"total_spawned": 0,
			"blocked_time": 0.0,
		})


func step(dt: float) -> void:
	if state != State.RUNNING or level == null or graph == null:
		return

	sim_time += dt

	# 1. Spawn cars from IN terminals
	for sp in _spawners:
		sp["timer"] = float(sp["timer"]) - dt
		if float(sp["timer"]) <= 0.0:
			var nid := int(sp["node_id"])
			var target_color := _pick_next_flow_color(sp)
			if target_color.is_empty():
				continue

			if nid < 0:
				sp["blocked_time"] = float(sp["blocked_time"]) + dt
				if float(sp["blocked_time"]) >= UNROUTED_LIMIT:
					_trigger_jam(_format_missing_reason(), Vector2.ZERO, "unconnected")
					return
				continue

			var path := graph.find_path(nid, target_color, _rng)
			if path.is_empty():
				sp["blocked_time"] = float(sp["blocked_time"]) + dt
				if float(sp["blocked_time"]) >= UNROUTED_LIMIT:
					_trigger_jam(_format_missing_reason(), graph.nodes[nid]["pos"], "unconnected")
					return
				continue

			var spawn_pos: Vector2 = graph.nodes[nid]["pos"]
			var sp_sid := int(sp.get("stroke_id", -1))
			if _is_spawn_occupied(sp_sid, spawn_pos):
				sp["blocked_time"] = float(sp["blocked_time"]) + dt
				if float(sp["blocked_time"]) >= SPAWN_JAM_LIMIT:
					_trigger_jam("Bouchon persistant à l'entrée %s !" % str(sp.get("label", "")), spawn_pos, "spawn_backup")
					return
				continue

			sp["blocked_time"] = 0.0
			sp["timer"] = float(sp["interval"])
			sp["total_spawned"] = int(sp["total_spawned"]) + 1
			var counts: Dictionary = sp["spawned_counts"]
			counts[target_color] = int(counts.get(target_color, 0)) + 1
			_spawn_car(target_color, path)
		else:
			var nid_idle := int(sp["node_id"])
			var sid_idle := int(sp.get("stroke_id", -1))
			if nid_idle >= 0 and not _is_spawn_occupied(sid_idle, graph.nodes[nid_idle]["pos"]):
				sp["blocked_time"] = maxf(0.0, float(sp["blocked_time"]) - dt * 1.5)

	# 2. Update each car
	var to_remove: Array[int] = []
	for i in range(cars.size()):
		var car: Dictionary = cars[i]
		var path: Array = car["path_edges"]
		var pidx := int(car["path_idx"])
		if pidx >= path.size():
			to_remove.append(i)
			continue

		var eid := int(path[pidx])
		var _edge: Dictionary = graph.edges[eid]
		var target_speed := _compute_target_speed(car)
		var cur_speed := float(car["speed"])

		if target_speed < cur_speed:
			cur_speed = maxf(target_speed, cur_speed - CAR_DECEL * dt)
			car["braking"] = true
		else:
			cur_speed = minf(target_speed, cur_speed + CAR_ACCEL * dt)
			car["braking"] = false

		car["speed"] = cur_speed
		car["alive_time"] = float(car["alive_time"]) + dt
		speed_sum += cur_speed
		speed_samples += 1

		# Advance along path edges
		var advance := cur_speed * dt
		var edge_dist := float(car["edge_dist"]) + advance
		while pidx < path.size():
			var ceid := int(path[pidx])
			var elen := float(graph.edges[ceid]["length"])
			if edge_dist <= elen:
				break
			edge_dist -= elen
			pidx += 1

		if pidx >= path.size():
			cars_delivered += 1
			to_remove.append(i)
			continue

		car["path_idx"] = pidx
		car["edge_dist"] = edge_dist
		_update_car_transform(car)

		var last_prog := Vector2(car.get("last_progress_pos", car["pos"]))
		if Vector2(car["pos"]).distance_to(last_prog) >= PROGRESS_RESET_DIST:
			car["last_progress_pos"] = car["pos"]
			car["stuck_time"] = 0.0
			car["wait_time"] = 0.0
			car["jammed"] = false
		elif cur_speed < 8.0:
			var st := float(car.get("stuck_time", 0.0)) + dt
			car["stuck_time"] = st
			car["wait_time"] = st

	for k in range(to_remove.size() - 1, -1, -1):
		cars.remove_at(to_remove[k])

	# Detect genuine multi-car gridlock / deadlocked intersection
	var stalled_cars := 0
	var max_stuck := 0.0
	var jam_pos := Vector2.ZERO
	for car in cars:
		var st := float(car.get("stuck_time", 0.0))
		if st >= GRIDLOCK_CAR_TIME:
			stalled_cars += 1
			car["jammed"] = true
		if st > max_stuck:
			max_stuck = st
			jam_pos = Vector2(car["pos"])
	if stalled_cars >= GRIDLOCK_MIN_CARS or max_stuck >= SINGLE_CAR_FREEZE_LIMIT:
		_trigger_jam("Embouteillage ! Les voitures se bloquent.", jam_pos, "gridlock")
		return

	# 3. Check simulation end
	if sim_time >= level.sim_duration:
		if not missing_connections.is_empty() or cars_delivered == 0:
			var miss_pos := Vector2(fail_missing_pairs[0]["from_pos"]) if not fail_missing_pairs.is_empty() else Vector2.ZERO
			var msg := _format_missing_reason() if not fail_missing_pairs.is_empty() else "Aucune voiture n'a atteint la sortie !"
			_trigger_jam(msg, miss_pos, "unconnected")
		else:
			state = State.COMPLETED
			var avg_px := speed_sum / maxf(float(speed_samples), 1.0)
			avg_speed_kmh = clampf((avg_px / RoadGraph.BASE_STRAIGHT_SPEED) * 130.0, 0.0, 150.0)
			var flow_metric := (float(cars_delivered) / maxf(sim_time, 1.0)) * avg_speed_kmh
			efficiency_score = (flow_metric * level.zone_complexity * 2.5) / maxf(concrete_tons, 25.0)


func get_score_int() -> int:
	return roundi(efficiency_score)


func get_live_avg_speed_kmh() -> float:
	if speed_samples <= 0:
		return 0.0
	var avg_px := speed_sum / float(speed_samples)
	return clampf((avg_px / RoadGraph.BASE_STRAIGHT_SPEED) * 130.0, 0.0, 150.0)


func get_star_rating() -> int:
	if state != State.COMPLETED:
		return 0
	if efficiency_score >= 600.0:
		return 3
	if efficiency_score >= 350.0:
		return 2
	return 1


func _pick_next_flow_color(sp: Dictionary) -> String:
	var flows: Dictionary = sp["flows"]
	if flows.is_empty():
		return ""
	var counts: Dictionary = sp["spawned_counts"]
	var next_total := float(int(sp["total_spawned"]) + 1)
	var best_color := ""
	var best_deficit := -INF
	for k in flows.keys():
		var cid := str(k)
		var w := float(flows[k])
		var deficit := w * next_total - float(counts.get(cid, 0))
		if deficit > best_deficit:
			best_deficit = deficit
			best_color = cid
	return best_color


func _trigger_jam(reason: String, pos: Vector2, kind: String = "gridlock") -> void:
	state = State.JAMMED
	fail_reason = reason
	fail_pos = pos
	fail_kind = kind


static func collect_missing_pairs(p_level: LevelData, p_graph: RoadGraph) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	if p_level == null or p_graph == null:
		return out
	for term in p_level.terminals:
		if str(term["type"]) != "in":
			continue
		var tid := str(term["id"])
		var from_label := str(term.get("label", tid))
		var tpts: PackedVector2Array = term["points"]
		var from_pos := tpts[-1] if tpts.size() >= 1 else Vector2.ZERO
		var src_color := str(term["color_id"])

		var flows: Dictionary = term.get("flows", {})
		var required_colors: Array[String] = []
		if flows.is_empty():
			required_colors = p_level.get_other_color_ids(src_color)
		else:
			for c_key in flows.keys():
				if float(flows[c_key]) > 0.0:
					required_colors.append(str(c_key))

		var start_nid := int(p_graph.in_nodes.get(tid, -1))
		for target_color in required_colors:
			var reachable := false
			if start_nid >= 0 and p_graph.dist_to_goal.has(target_color):
				var table: Dictionary = p_graph.dist_to_goal[target_color]
				reachable = table.has(start_nid)
			if not reachable:
				var out_term := p_level.get_out_terminal_for_color(target_color)
				var to_label := str(out_term.get("label", target_color))
				var opts: PackedVector2Array = out_term.get("points", PackedVector2Array())
				var to_pos := opts[0] if opts.size() >= 1 else from_pos
				out.append({
					"from_id": tid,
					"from_label": from_label,
					"to_color": target_color,
					"to_label": to_label,
					"from_pos": from_pos,
					"to_pos": to_pos,
				})
	return out


func _format_missing_reason() -> String:
	if fail_missing_pairs.is_empty():
		return "Une entrée n'a pas de chemin vers ses sorties demandées !"
	var tags: Array[String] = []
	for p in fail_missing_pairs:
		tags.append("%s → %s" % [str(p["from_label"]), str(p["to_label"])])
	return "Connexions manquantes : %s" % ", ".join(tags)


func _is_spawn_occupied(sp_stroke_id: int, pos: Vector2) -> bool:
	for car in cars:
		if float(car["elevation"]) >= RoadGraph.ELEV_TOLERANCE:
			continue
		if Vector2(car["pos"]).distance_to(pos) >= 36.0:
			continue
		var pidx := int(car["path_idx"])
		var path: Array = car["path_edges"]
		var cur_sid := int(graph.edges[int(path[pidx])]["stroke_id"]) if pidx < path.size() else -1
		if sp_stroke_id < 0 or cur_sid == sp_stroke_id or pidx <= 2:
			return true
	return false


func _spawn_car(color_id: String, path: Array[int]) -> void:
	var car := {
		"id": _next_car_id,
		"color_id": color_id,
		"color": level.get_color(color_id),
		"path_edges": path,
		"path_idx": 0,
		"edge_dist": 0.0,
		"pos": Vector2.ZERO,
		"angle": 0.0,
		"elevation": 0.0,
		"speed": 120.0,
		"braking": false,
		"wait_time": 0.0,
		"stuck_time": 0.0,
		"last_progress_pos": Vector2.ZERO,
		"jammed": false,
		"alive_time": 0.0,
	}
	_next_car_id += 1
	_update_car_transform(car)
	car["last_progress_pos"] = car["pos"]
	cars.append(car)


func _update_car_transform(car: Dictionary) -> void:
	var path: Array = car["path_edges"]
	var pidx := int(car["path_idx"])
	var eid := int(path[pidx])
	var edge: Dictionary = graph.edges[eid]
	var n_from: Dictionary = graph.nodes[int(edge["from"])]
	var n_to: Dictionary = graph.nodes[int(edge["to"])]
	var t := clampf(float(car["edge_dist"]) / maxf(float(edge["length"]), 1.0), 0.0, 1.0)
	var p0: Vector2 = n_from["pos"]
	var p1: Vector2 = n_to["pos"]
	car["pos"] = p0.lerp(p1, t)
	car["elevation"] = lerpf(float(n_from["elevation"]), float(n_to["elevation"]), t)
	var dir: Vector2 = edge["dir"]
	car["angle"] = dir.angle()


func _compute_target_speed(car: Dictionary) -> float:
	var path: Array = car["path_edges"]
	var pidx := int(car["path_idx"])
	var eid := int(path[pidx])
	var edge: Dictionary = graph.edges[eid]
	var max_spd := float(edge["max_speed"])

	# Look ahead along path for tight curves
	var look_dist := float(edge["length"]) - float(car["edge_dist"])
	var k := pidx + 1
	while k < path.size() and look_dist < 48.0:
		var ne: Dictionary = graph.edges[int(path[k])]
		max_spd = minf(max_spd, float(ne["max_speed"]))
		look_dist += float(ne["length"])
		k += 1

	var car_pos: Vector2 = car["pos"]
	var car_elev := float(car["elevation"])
	var car_dir := Vector2.from_angle(float(car["angle"]))

	# Car-following along path & local forward cone (strictly path/node-aware)
	var min_gap := INF
	for other in cars:
		if int(other["id"]) == int(car["id"]):
			continue

		var path_gap := _path_distance_ahead(car, other)
		if path_gap >= 0.0 and path_gap < min_gap:
			min_gap = path_gap

		if absf(float(other["elevation"]) - car_elev) >= RoadGraph.ELEV_TOLERANCE:
			continue

		var delta: Vector2 = Vector2(other["pos"]) - car_pos
		var d := delta.length()
		if d < 34.0 and d > 0.1:
			var other_dir := Vector2.from_angle(float(other["angle"]))
			var forward := car_dir.dot(delta / d)
			if forward > 0.78 and car_dir.dot(other_dir) > 0.25 and _cars_share_local_node(car, other):
				min_gap = minf(min_gap, d)

	if min_gap < CAR_MIN_GAP:
		if min_gap <= CAR_STOP_GAP:
			return 0.0
		var ratio := (min_gap - CAR_STOP_GAP) / (CAR_MIN_GAP - CAR_STOP_GAP)
		max_spd = minf(max_spd, max_spd * ratio)

	# Conflict zone yielding (intersections & merges)
	var cz_info := _next_conflict_zone_ahead(car)
	if not cz_info.is_empty():
		var cz_id := int(cz_info["cz_id"])
		var dist_to_cz := float(cz_info["dist"])
		var cz: Dictionary = graph.conflict_zones[cz_id]
		var cz_pos: Vector2 = cz["pos"]
		var cz_rad := float(cz["radius"])
		var to_cz := cz_pos - car_pos
		if to_cz.dot(car_dir) > 0.0 and dist_to_cz > cz_rad * 0.6 and dist_to_cz <= cz_rad + 24.0:
			if _should_yield_at_zone(car, cz_id, cz_pos, cz_rad, float(cz["elevation"])):
				if dist_to_cz <= cz_rad + 12.0:
					return 0.0
				max_spd = minf(max_spd, 45.0)

	return max_spd


func _path_distance_ahead(car: Dictionary, other: Dictionary) -> float:
	var path_a: Array = car["path_edges"]
	var idx_a := int(car["path_idx"])
	var dist_a := float(car["edge_dist"])

	var path_b: Array = other["path_edges"]
	var idx_b := int(other["path_idx"])
	var eid_b := int(path_b[idx_b])
	var dist_b := float(other["edge_dist"])

	var accum := -dist_a
	var limit := mini(path_a.size(), idx_a + 18)
	for i in range(idx_a, limit):
		var eid := int(path_a[i])
		if eid == eid_b:
			var d := accum + dist_b
			if d > 0.0:
				return d
		accum += float(graph.edges[eid]["length"])
		if accum > 76.0:
			break
	return -1.0


func _next_conflict_zone_ahead(car: Dictionary) -> Dictionary:
	var path: Array = car["path_edges"]
	var pidx := int(car["path_idx"])
	var eid := int(path[pidx])
	var accum := float(graph.edges[eid]["length"]) - float(car["edge_dist"])

	var limit := mini(path.size(), pidx + 18)
	for i in range(pidx, limit):
		var to_nid := int(graph.edges[int(path[i])]["to"])
		var cz_id := int(graph.nodes[to_nid]["conflict_zone_id"])
		if cz_id >= 0:
			return {"cz_id": cz_id, "dist": accum}
		if i + 1 < path.size():
			accum += float(graph.edges[int(path[i + 1])]["length"])
		if accum > 76.0:
			break
	return {}


func _car_uses_conflict_zone(car: Dictionary, cz_id: int) -> bool:
	var path: Array = car["path_edges"]
	var pidx := int(car["path_idx"])
	var start_i := maxi(0, pidx - 2)
	for j in range(start_i, pidx + 1):
		var back_edge: Dictionary = graph.edges[int(path[j])]
		if int(graph.nodes[int(back_edge["from"])]["conflict_zone_id"]) == cz_id:
			return true
		if int(graph.nodes[int(back_edge["to"])]["conflict_zone_id"]) == cz_id:
			return true

	var accum := float(graph.edges[int(path[pidx])]["length"]) - float(car["edge_dist"])
	var end_i := mini(path.size(), pidx + 16)
	for i in range(pidx + 1, end_i):
		var edge: Dictionary = graph.edges[int(path[i])]
		if int(graph.nodes[int(edge["from"])]["conflict_zone_id"]) == cz_id:
			return true
		if int(graph.nodes[int(edge["to"])]["conflict_zone_id"]) == cz_id:
			return true
		accum += float(edge["length"])
		if accum > 64.0:
			break
	return false


func _cars_share_local_node(car_a: Dictionary, car_b: Dictionary) -> bool:
	var path_a: Array = car_a["path_edges"]
	var idx_a := int(car_a["path_idx"])
	var path_b: Array = car_b["path_edges"]
	var idx_b := int(car_b["path_idx"])

	var nodes_a: Array[int] = []
	var accum_a := -float(car_a["edge_dist"])
	for i in range(idx_a, mini(path_a.size(), idx_a + 12)):
		var ea: Dictionary = graph.edges[int(path_a[i])]
		nodes_a.append(int(ea["from"]))
		nodes_a.append(int(ea["to"]))
		accum_a += float(ea["length"])
		if i > idx_a and accum_a > 48.0:
			break

	var accum_b := -float(car_b["edge_dist"])
	for j in range(maxi(0, idx_b - 1), mini(path_b.size(), idx_b + 12)):
		var eb: Dictionary = graph.edges[int(path_b[j])]
		if nodes_a.has(int(eb["from"])) or nodes_a.has(int(eb["to"])):
			return true
		if j >= idx_b:
			accum_b += float(eb["length"])
			if j > idx_b and accum_b > 48.0:
				break
	return false


func _should_yield_at_zone(car: Dictionary, cz_id: int, cz_pos: Vector2, cz_rad: float, cz_elev: float) -> bool:
	var my_pos: Vector2 = car["pos"]
	var my_dist := my_pos.distance_to(cz_pos)
	var my_id := int(car["id"])
	var my_wait := float(car.get("stuck_time", 0.0))

	# Once committed inside the core of the conflict zone, keep moving to clear it
	if my_dist < cz_rad * 0.75:
		return false

	for other in cars:
		var other_id := int(other["id"])
		if other_id == my_id:
			continue
		if absf(float(other["elevation"]) - cz_elev) >= RoadGraph.ELEV_TOLERANCE:
			continue
		if not _car_uses_conflict_zone(other, cz_id):
			continue
		var other_pos: Vector2 = other["pos"]
		var odist := other_pos.distance_to(cz_pos)
		if odist > cz_rad + 14.0:
			continue
		# Only yield to another car that is actually heading into/through the zone (not exiting away)
		var other_dir := Vector2.from_angle(float(other["angle"]))
		if odist > cz_rad * 0.5 and (cz_pos - other_pos).dot(other_dir) <= 0.0:
			continue
		# Protect physical box if the other vehicle is already inside the intersection core
		if odist < cz_rad * 0.72:
			return true
		# Anti-starvation zipper-merge fairness: alternate priority if one lane has waited longer
		var other_wait := float(other.get("stuck_time", 0.0))
		if my_wait > other_wait + 0.8:
			continue
		if other_wait > my_wait + 0.8:
			return true
		# Strict acyclic fallback: closer to center wins; ties broken by lower car ID
		if odist < my_dist - 2.0:
			return true
		if absf(odist - my_dist) <= 2.0 and other_id < my_id:
			return true
	return false
