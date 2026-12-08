extends SceneTree

func _init() -> void:
	var ok := _run_all()
	if ok:
		print("ALL_TESTS_PASSED")
		quit(0)
	else:
		printerr("TESTS_FAILED")
		quit(1)


func _assert(cond: bool, msg: String) -> bool:
	if not cond:
		printerr("ASSERTION FAILED: ", msg)
		return false
	return true


func _run_all() -> bool:
	var lvl := LevelData.create_level_1()
	if not _assert(lvl.terminals.size() == 8, "Level 1 should have 8 terminals (4 IN, 4 OUT)"):
		return false
	if not _assert(lvl.solid_obstacles.size() == 1, "Level 1 should have 1 solid obstacle"):
		return false
	if not _assert(lvl.rivers.size() == 1, "Level 1 should have 1 river"):
		return false

	# Test 1: Snap-point path across solid obstacle automatically detours around it
	var obs_res := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(112.0, 384.0), Vector2(668.0, 132.0)]),
		PackedFloat32Array([0.0, 0.0]),
		lvl
	)
	if not _assert(bool(obs_res["valid"]), "Snap path across solid obstacle should auto-detour cleanly: " + str(obs_res["reason"])):
		return false
	var obs_pts: PackedVector2Array = obs_res["points"]
	if not _assert(obs_pts.size() >= 10, "Detour spline should have >= 10 points"):
		return false
	for p in obs_pts:
		if not _assert(not lvl.is_point_in_solid(p, 8.0), "Detour point should not penetrate solid obstacle"):
			return false

	# Test 2: Ground path across river is rejected, bridge level 1 succeeds
	var river_ground := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(760.0, 350.0), Vector2(1168.0, 384.0)]),
		PackedFloat32Array([0.0, 0.0]),
		lvl
	)
	if not _assert(not bool(river_ground["valid"]), "Ground path across river must be rejected"):
		return false

	var river_bridge := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(760.0, 350.0), Vector2(1168.0, 384.0)]),
		PackedFloat32Array([1.0, 1.0]),
		lvl
	)
	if not _assert(bool(river_bridge["valid"]), "Bridge level 1 path across river should succeed: " + str(river_bridge["reason"])):
		return false

	# Test 3: Freehand smoothing & concrete cost
	var raw_fh := PackedVector2Array([
		Vector2(112.0, 384.0), Vector2(160.0, 395.0), Vector2(210.0, 370.0),
		Vector2(265.0, 388.0), Vector2(320.0, 365.0), Vector2(400.0, 360.0),
	])
	var raw_fhe := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var fh_res := PathRouter.build_freehand_stroke(raw_fh, raw_fhe, lvl)
	if not _assert(bool(fh_res["valid"]), "Freehand smoothed stroke should be valid"):
		return false
	var fh_stroke := RoadStroke.new()
	fh_stroke.id = 200
	fh_stroke.points = fh_res["points"]
	fh_stroke.elevations = fh_res["elevations"]
	fh_stroke.recompute_concrete()
	if not _assert(fh_stroke.concrete_cost > 5.0, "Freehand stroke concrete cost should be positive"):
		return false

	# Test 4: RoadGraph bridge isolation + full 4-way roundabout TrafficSim COMPLETED
	var strokes: Array = []
	var sid := 1
	for term in lvl.terminals:
		strokes.append(RoadStroke.create_from_terminal(sid, term))
		sid += 1

	# Build a clean counterclockwise central roundabout (sol) west of the river,
	# plus elevated bridge strokes connecting East over the river.
	var r_center := Vector2(640.0, 356.0)
	var r_rad := 85.0
	var ring_pts := PackedVector2Array()
	var ring_elevs := PackedFloat32Array()
	for k in range(17):
		# Counterclockwise screen coords: angle decreasing
		var ang := -float(k) / 16.0 * TAU
		ring_pts.append(r_center + Vector2(cos(ang), sin(ang)) * r_rad)
		ring_elevs.append(0.0)
	var ring_res := PathRouter.build_freehand_stroke(ring_pts, ring_elevs, lvl)
	if not _assert(bool(ring_res["valid"]), "Roundabout ring should be valid"):
		return false
	var ring_stroke := RoadStroke.new()
	ring_stroke.id = sid
	sid += 1
	ring_stroke.points = ring_res["points"]
	ring_stroke.elevations = ring_res["elevations"]
	ring_stroke.recompute_concrete()
	strokes.append(ring_stroke)

	# Connect North, South, West stubs to roundabout, and East stub over river bridge (elev 1 -> 0)
	var connectors := [
		[PackedVector2Array([Vector2(612.0, 132.0), Vector2(612.0, 275.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(668.0, 275.0), Vector2(668.0, 132.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(668.0, 568.0), Vector2(668.0, 437.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(612.0, 437.0), Vector2(612.0, 568.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(112.0, 384.0), Vector2(558.0, 380.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(558.0, 332.0), Vector2(112.0, 328.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(1168.0, 328.0), Vector2(980.0, 328.0), Vector2(724.0, 330.0)]), PackedFloat32Array([0.0, 1.0, 0.0])],
		[PackedVector2Array([Vector2(724.0, 382.0), Vector2(980.0, 384.0), Vector2(1168.0, 384.0)]), PackedFloat32Array([0.0, 1.0, 0.0])],
	]
	for conn in connectors:
		var cres := PathRouter.build_snap_stroke(conn[0], conn[1], lvl)
		if not _assert(bool(cres["valid"]), "Connector should be valid: " + str(cres["reason"])):
			return false
		var cs := RoadStroke.new()
		cs.id = sid
		sid += 1
		cs.points = cres["points"]
		cs.elevations = cres["elevations"]
		cs.recompute_concrete()
		strokes.append(cs)

	# Also verify a bridge crossing OVER a ground road creates zero intersection between them
	var g_road := RoadStroke.new()
	g_road.id = 901
	g_road.points = PackedVector2Array([Vector2(300.0, 500.0), Vector2(500.0, 500.0)])
	g_road.elevations = PackedFloat32Array([0.0, 0.0])
	var b_road := RoadStroke.new()
	b_road.id = 902
	b_road.points = PackedVector2Array([Vector2(400.0, 420.0), Vector2(400.0, 580.0)])
	b_road.elevations = PackedFloat32Array([1.0, 1.0])
	var test_graph := RoadGraph.new()
	test_graph.build([g_road, b_road])
	if not _assert(test_graph.conflict_zones.is_empty(), "Bridge over ground road must NOT create a conflict zone"):
		return false

	var graph := RoadGraph.new()
	graph.build(strokes)
	var missing := graph.get_missing_connections(lvl)
	if not _assert(missing.is_empty(), "All 4 hubs should be mutually reachable, missing: " + str(missing)):
		return false

	var concrete := 0.0
	for s_var in strokes:
		concrete += (s_var as RoadStroke).concrete_cost

	var sim := TrafficSim.new()
	sim.start(lvl, graph, concrete)
	var dt := 1.0 / 30.0
	var max_steps := int(ceil((lvl.sim_duration + 2.0) / dt))
	for _step in range(max_steps):
		sim.step(dt)
		if sim.state != TrafficSim.State.RUNNING:
			break
	if not _assert(sim.state == TrafficSim.State.COMPLETED, "Valid roundabout network should complete, got state=%d reason=%s" % [sim.state, sim.fail_reason]):
		return false
	if not _assert(sim.cars_delivered > 0, "Cars delivered should be > 0"):
		return false
	if not _assert(sim.efficiency_score > 0.0, "Efficiency score should be > 0"):
		return false

	# Test 5: Disconnected/dead-ended network triggers JAMMED
	var bad_strokes: Array = []
	sid = 1
	for term in lvl.terminals:
		bad_strokes.append(RoadStroke.create_from_terminal(sid, term))
		sid += 1
	var bad_graph := RoadGraph.new()
	bad_graph.build(bad_strokes)
	var bad_sim := TrafficSim.new()
	bad_sim.start(lvl, bad_graph, 0.0)
	for _step in range(300):
		bad_sim.step(dt)
		if bad_sim.state != TrafficSim.State.RUNNING:
			break
	if not _assert(bad_sim.state == TrafficSim.State.JAMMED, "Disconnected network must trigger JAMMED"):
		return false

	return true
