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

	# Test 6: Asymmetric Level 1 flows (0% pairs not required, proportional spawning)
	var sp_north: Dictionary = sim._spawners[0]
	var north_counts: Dictionary = sp_north["spawned_counts"]
	if not _assert(int(north_counts.get("orange", 0)) == 0, "north_in must spawn 0 orange cars"):
		return false
	if not _assert(int(north_counts.get("green", 0)) > int(north_counts.get("blue", 0)), "north_in should spawn more green (65%) than blue (35%)"):
		return false

	# Verify missing_connections ignores 0% destinations (e.g. north_in -> orange)
	var partial_strokes: Array = []
	sid = 1
	for term in lvl.terminals:
		partial_strokes.append(RoadStroke.create_from_terminal(sid, term))
		sid += 1
	var asym_pairs := [
		[Vector2(612.0, 132.0), Vector2(612.0, 568.0)], # north_in -> south_out (green)
		[Vector2(612.0, 132.0), Vector2(900.0, 180.0), Vector2(1168.0, 384.0)], # north_in -> east_out (blue) via bridge
		[Vector2(668.0, 568.0), Vector2(668.0, 132.0)], # south_in -> north_out (red)
		[Vector2(668.0, 568.0), Vector2(360.0, 520.0), Vector2(112.0, 328.0)], # south_in -> west_out (orange)
		[Vector2(1168.0, 328.0), Vector2(920.0, 200.0), Vector2(668.0, 132.0)], # east_in -> north_out (red)
		[Vector2(1168.0, 328.0), Vector2(880.0, 440.0), Vector2(112.0, 328.0)], # east_in -> west_out (orange)
		[Vector2(112.0, 384.0), Vector2(350.0, 530.0), Vector2(612.0, 568.0)], # west_in -> south_out (green)
		[Vector2(112.0, 384.0), Vector2(500.0, 460.0), Vector2(920.0, 460.0), Vector2(1168.0, 384.0)], # west_in -> east_out (blue)
	]
	for ap in asym_pairs:
		var pe := PackedFloat32Array()
		for p_i in range(ap.size()):
			pe.append(1.0 if (ap[p_i].x > 760.0 and ap[p_i].x < 1050.0) else 0.0)
		var ar := PathRouter.build_snap_stroke(PackedVector2Array(ap), pe, lvl)
		if bool(ar["valid"]):
			var as_s := RoadStroke.new()
			as_s.id = sid
			sid += 1
			as_s.points = ar["points"]
			as_s.elevations = ar["elevations"]
			partial_strokes.append(as_s)
	var asym_graph := RoadGraph.new()
	asym_graph.build(partial_strokes)
	if not _assert(asym_graph.get_missing_connections(lvl).is_empty(), "Asymmetric flow connections should satisfy Level 1 without 0% pairs"):
		return false

	# Test 7: Intersection-to-intersection eraser
	var horiz_res := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(200.0, 500.0), Vector2(600.0, 500.0)]),
		PackedFloat32Array([0.0, 0.0]),
		lvl
	)
	var v1_res := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(320.0, 440.0), Vector2(320.0, 560.0)]),
		PackedFloat32Array([0.0, 0.0]),
		lvl
	)
	var v2_res := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(480.0, 440.0), Vector2(480.0, 560.0)]),
		PackedFloat32Array([0.0, 0.0]),
		lvl
	)
	var sh := RoadStroke.new()
	sh.id = 500
	sh.points = horiz_res["points"]
	sh.elevations = horiz_res["elevations"]
	var sv1 := RoadStroke.new()
	sv1.id = 501
	sv1.points = v1_res["points"]
	sv1.elevations = v1_res["elevations"]
	var sv2 := RoadStroke.new()
	sv2.id = 502
	sv2.points = v2_res["points"]
	sv2.elevations = v2_res["elevations"]
	var span_strokes: Array = [sh, sv1, sv2]
	var found_span := PathRouter.find_erase_span(Vector2(400.0, 500.0), span_strokes)
	if not _assert(bool(found_span.get("found", false)), "Span eraser should find middle span"):
		return false
	if not _assert(int(found_span["start_idx"]) > 0 and int(found_span["end_idx"]) < sh.points.size() - 1, "Span bounds should match interior intersections"):
		return false
	var after_erase := PathRouter.erase_span_from_strokes(span_strokes, found_span, 600)
	var kept_strokes: Array = after_erase["strokes"]
	if not _assert(kept_strokes.size() == 4, "Erasing middle span of 1 horizontal + 2 vertical strokes should yield 4 strokes (2 verticals + prefix + suffix), got %d" % kept_strokes.size()):
		return false

	# Test 8: Geometric validation (hairpin turn, steep ramp, backwards terminal, valid wide curve)
	var hairpin := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(300.0, 420.0), Vector2(380.0, 420.0), Vector2(305.0, 434.0)]),
		PackedFloat32Array([0.0, 0.0, 0.0]),
		lvl
	)
	if not _assert(not bool(hairpin["valid"]) and (hairpin["invalid_points"] as PackedVector2Array).size() > 0, "Hairpin turn should be rejected with invalid_points"):
		return false

	var steep_ramp := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(300.0, 480.0), Vector2(328.0, 480.0)]),
		PackedFloat32Array([0.0, 1.0]),
		lvl
	)
	if not _assert(not bool(steep_ramp["valid"]), "Steep < 38px ramp should be rejected"):
		return false

	var backwards_term := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(612.0, 132.0), Vector2(612.0, 80.0)]),
		PackedFloat32Array([0.0, 0.0]),
		lvl,
		Vector2(0.0, 1.0)
	)
	if not _assert(not bool(backwards_term["valid"]), "Backwards terminal launch should be rejected"):
		return false

	var wide_curve := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(200.0, 500.0), Vector2(260.0, 440.0), Vector2(340.0, 440.0)]),
		PackedFloat32Array([0.0, 0.0, 0.0]),
		lvl
	)
	if not _assert(bool(wide_curve["valid"]), "Smooth wide curve should be valid: " + str(wide_curve["reason"])):
		return false

	# Test 9: Bridge Ramp Geometry (compact ramps + pure ground exit)
	var bridge_snap := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(1168.0, 328.0), Vector2(980.0, 328.0), Vector2(540.0, 330.0)]),
		PackedFloat32Array([0.0, 1.0, 0.0]),
		lvl
	)
	if not _assert(bool(bridge_snap["valid"]), "3-point river bridge should be valid: " + str(bridge_snap["reason"])):
		return false
	var bs_pts: PackedVector2Array = bridge_snap["points"]
	var bs_elevs: PackedFloat32Array = bridge_snap["elevations"]
	if not _assert(bs_elevs[0] <= 0.02 and bs_elevs[-1] <= 0.02, "Bridge snap start & end must be pure ground"):
		return false
	var ramp_count := 0
	for k in range(bs_pts.size()):
		var p := bs_pts[k]
		var e := bs_elevs[k]
		if lvl.is_point_in_water(p, 6.0):
			if not _assert(e >= 0.95, "Bridge over water must be at full elevation >= 0.95, got %.2f" % e):
				return false
		if p.x < 740.0:
			if not _assert(e <= 0.02, "Long ground exit (x < 740) after river bridge must be pure ground <= 0.02, got %.2f at x=%.1f" % [e, p.x]):
				return false
		if e > 0.08 and e < 0.92:
			ramp_count += 1
	if not _assert(ramp_count >= 2 and ramp_count <= 14, "Bridge should have compact ramp sections (2..14 pts), got %d" % ramp_count):
		return false

	var fh_ramp_pts := PackedVector2Array([
		Vector2(200.0, 500.0), Vector2(260.0, 500.0), Vector2(320.0, 500.0),
		Vector2(380.0, 500.0), Vector2(440.0, 500.0), Vector2(520.0, 500.0),
	])
	var fh_ramp_e := PackedFloat32Array([1.0, 1.0, 1.0, 0.0, 0.0, 0.0])
	var fh_ramp_res := PathRouter.build_freehand_stroke(fh_ramp_pts, fh_ramp_e, lvl)
	if not _assert(bool(fh_ramp_res["valid"]), "Freehand 1->0 ramp should be valid: " + str(fh_ramp_res["reason"])):
		return false
	var fhr_elevs: PackedFloat32Array = fh_ramp_res["elevations"]
	if not _assert(fhr_elevs[0] >= 0.98 and fhr_elevs[-1] <= 0.02, "Freehand 1->0 should start at 1.0 and settle at 0.0"):
		return false

	# Test 10: Multi-tier transitions (0->1->2->1->0, direct 0->2), cross-tier snapping, and 3-level bridge stack
	var multi_tier := PathRouter.build_snap_stroke(
		PackedVector2Array([
			Vector2(180.0, 420.0), Vector2(280.0, 420.0), Vector2(380.0, 420.0),
			Vector2(480.0, 420.0), Vector2(580.0, 420.0),
		]),
		PackedFloat32Array([0.0, 1.0, 2.0, 1.0, 0.0]),
		lvl
	)
	if not _assert(bool(multi_tier["valid"]), "0->1->2->1->0 transition should be valid: " + str(multi_tier["reason"])):
		return false
	var direct_0_2 := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(200.0, 520.0), Vector2(360.0, 520.0)]),
		PackedFloat32Array([0.0, 2.0]),
		lvl
	)
	if not _assert(bool(direct_0_2["valid"]), "Direct 0->2 transition >= 76px should be valid: " + str(direct_0_2["reason"])):
		return false

	var sol_stroke := RoadStroke.new()
	sol_stroke.id = 700
	sol_stroke.points = PackedVector2Array([Vector2(250.0, 460.0), Vector2(550.0, 460.0)])
	sol_stroke.elevations = PackedFloat32Array([0.0, 0.0])
	var cross_snap := PathRouter.find_snap_target(Vector2(400.0, 465.0), [sol_stroke], 1.0)
	if not _assert(bool(cross_snap["snapped"]) and bool(cross_snap.get("cross_tier", false)) and absf(float(cross_snap["elevation"])) < 0.05, "Cross-tier snap should attach to Sol road when target_elev=1"):
		return false

	var p1_stroke := RoadStroke.new()
	p1_stroke.id = 701
	p1_stroke.points = PackedVector2Array([Vector2(400.0, 360.0), Vector2(400.0, 560.0)])
	p1_stroke.elevations = PackedFloat32Array([1.0, 1.0])
	var p2_stroke := RoadStroke.new()
	p2_stroke.id = 702
	p2_stroke.points = PackedVector2Array([Vector2(300.0, 410.0), Vector2(500.0, 510.0)])
	p2_stroke.elevations = PackedFloat32Array([2.0, 2.0])
	var stack_graph := RoadGraph.new()
	stack_graph.build([sol_stroke, p1_stroke, p2_stroke])
	if not _assert(stack_graph.conflict_zones.is_empty(), "3-level Sol/Pont1/Pont2 stack should have 0 conflict zones"):
		return false

	# Test 11: Curvature auto-relaxation & freehand valid-prefix recovery
	var mild_corner := PathRouter.build_snap_stroke(
		PackedVector2Array([Vector2(220.0, 450.0), Vector2(300.0, 450.0), Vector2(300.0, 530.0)]),
		PackedFloat32Array([0.0, 0.0, 0.0]),
		lvl
	)
	if not _assert(bool(mild_corner["valid"]), "Moderate 90-deg corner should auto-relax into a valid curve: " + str(mild_corner["reason"])):
		return false

	var prefix_test_pts := PackedVector2Array([
		Vector2(200.0, 560.0), Vector2(260.0, 560.0), Vector2(320.0, 560.0),
		Vector2(380.0, 560.0), Vector2(440.0, 560.0), Vector2(385.0, 570.0),
	])
	var prefix_test_e := PackedFloat32Array([0.0, 0.0, 0.0, 0.0, 0.0, 0.0])
	var fh_fail_with_prefix := PathRouter.build_freehand_stroke(prefix_test_pts, prefix_test_e, lvl)
	if not _assert(not bool(fh_fail_with_prefix["valid"]), "Freehand ending in hairpin should still fail validation"):
		return false
	var recovered_pts: PackedVector2Array = fh_fail_with_prefix.get("valid_prefix_points", PackedVector2Array())
	if not _assert(recovered_pts.size() >= 4, "Freehand ending in hairpin should recover a valid prefix instead of discarding everything"):
		return false

	return true
