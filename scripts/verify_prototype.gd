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

	# Test 4: RoadGraph bridge isolation + 3-tier separated Autobahn interchange TrafficSim COMPLETED
	var strokes: Array = []
	var sid := 1
	for term in lvl.terminals:
		strokes.append(RoadStroke.create_from_terminal(sid, term))
		sid += 1

	var connectors := [
		[PackedVector2Array([Vector2(612.0, 132.0), Vector2(612.0, 568.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(668.0, 568.0), Vector2(668.0, 132.0)]), PackedFloat32Array([0.0, 0.0])],
		[PackedVector2Array([Vector2(1168.0, 328.0), Vector2(960.0, 328.0), Vector2(520.0, 328.0), Vector2(112.0, 328.0)]), PackedFloat32Array([0.0, 1.0, 1.0, 0.0])],
		[PackedVector2Array([Vector2(112.0, 384.0), Vector2(520.0, 384.0), Vector2(960.0, 384.0), Vector2(1168.0, 384.0)]), PackedFloat32Array([0.0, 1.0, 1.0, 0.0])],
		[PackedVector2Array([Vector2(112.0, 384.0), Vector2(360.0, 500.0), Vector2(612.0, 568.0)]), PackedFloat32Array([0.0, 0.0, 0.0])],
		[PackedVector2Array([Vector2(612.0, 132.0), Vector2(760.0, 260.0), Vector2(960.0, 384.0), Vector2(1168.0, 384.0)]), PackedFloat32Array([0.0, 2.0, 2.0, 0.0])],
		[PackedVector2Array([Vector2(1168.0, 328.0), Vector2(960.0, 210.0), Vector2(760.0, 180.0), Vector2(668.0, 132.0)]), PackedFloat32Array([0.0, 2.0, 1.0, 0.0])],
		[PackedVector2Array([Vector2(668.0, 568.0), Vector2(520.0, 440.0), Vector2(320.0, 360.0), Vector2(112.0, 328.0)]), PackedFloat32Array([0.0, 2.0, 1.0, 0.0])],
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
	if not _assert(missing.is_empty(), "All 8 required flow pairs should be reachable, missing: " + str(missing)):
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
	if not _assert(sim.state == TrafficSim.State.COMPLETED, "Valid separated interchange should complete, got state=%d reason=%s delivered=%d active=%d time=%.2f" % [sim.state, sim.fail_reason, sim.cars_delivered, sim.cars.size(), sim.sim_time]):
		return false
	if not _assert(sim.cars_delivered >= 75, "Cars delivered should be >= 75 with dense traffic, got %d" % sim.cars_delivered):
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

	# Test 12: Zero cross-elevation & parallel-lane phantom car slowdowns
	var g_sol := RoadStroke.new()
	g_sol.id = 801
	g_sol.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(200.0, 500.0), Vector2(600.0, 500.0)]), 12.0)
	g_sol.elevations = PackedFloat32Array()
	g_sol.elevations.resize(g_sol.points.size())
	g_sol.elevations.fill(0.0)

	var g_merge := RoadStroke.new()
	g_merge.id = 802
	g_merge.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(350.0, 440.0), Vector2(400.0, 500.0)]), 12.0)
	g_merge.elevations = PackedFloat32Array()
	g_merge.elevations.resize(g_merge.points.size())
	g_merge.elevations.fill(0.0)

	var b_pont1 := RoadStroke.new()
	b_pont1.id = 803
	b_pont1.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(200.0, 500.0), Vector2(600.0, 500.0)]), 12.0)
	b_pont1.elevations = PackedFloat32Array()
	b_pont1.elevations.resize(b_pont1.points.size())
	b_pont1.elevations.fill(1.0)

	var r_ramp := RoadStroke.new()
	r_ramp.id = 804
	r_ramp.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(400.0, 440.0), Vector2(400.0, 560.0)]), 12.0)
	r_ramp.elevations = PackedFloat32Array()
	r_ramp.elevations.resize(r_ramp.points.size())
	r_ramp.elevations.fill(0.40)

	var g_parallel := RoadStroke.new()
	g_parallel.id = 805
	g_parallel.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(200.0, 531.0), Vector2(600.0, 531.0)]), 12.0)
	g_parallel.elevations = PackedFloat32Array()
	g_parallel.elevations.resize(g_parallel.points.size())
	g_parallel.elevations.fill(0.0)

	var iso_graph := RoadGraph.new()
	iso_graph.build([g_sol, g_merge, b_pont1, r_ramp, g_parallel])
	if not _assert(iso_graph.conflict_zones.size() == 1, "Only ground merge should create a conflict zone (no 0.40 ramp or Pont 1 crossings), got %d" % iso_graph.conflict_zones.size()):
		return false

	# Collect path edges along g_sol, b_pont1, r_ramp, g_parallel
	var sol_edges: Array[int] = []
	var pont1_edges: Array[int] = []
	var ramp_edges: Array[int] = []
	var par_edges: Array[int] = []
	for eid in range(iso_graph.edges.size()):
		var e: Dictionary = iso_graph.edges[eid]
		match int(e["stroke_id"]):
			801:
				sol_edges.append(eid)
			803:
				pont1_edges.append(eid)
			804:
				ramp_edges.append(eid)
			805:
				par_edges.append(eid)

	var iso_sim := TrafficSim.new()
	iso_sim.level = lvl
	iso_sim.graph = iso_graph
	var sol_idx := mini(14, sol_edges.size() - 1) # ~x=376, approaching cz at (400,500)
	var pont1_idx := mini(16, pont1_edges.size() - 1) # ~x=392, directly above
	var ramp_idx := mini(5, ramp_edges.size() - 1) # ~y=500, directly above at elev 0.40
	var par_idx := mini(16, par_edges.size() - 1) # ~x=392, 20px south on separate lane

	var sol_car := {
		"id": 1, "color_id": "red", "color": Color.RED,
		"path_edges": sol_edges, "path_idx": sol_idx, "edge_dist": 4.0,
		"pos": Vector2(376.0, 500.0), "angle": 0.0, "elevation": 0.0,
		"speed": 200.0, "braking": false, "wait_time": 0.0, "jammed": false, "alive_time": 1.0,
	}
	var pont1_car := {
		"id": 2, "color_id": "blue", "color": Color.BLUE,
		"path_edges": pont1_edges, "path_idx": pont1_idx, "edge_dist": 0.0,
		"pos": Vector2(392.0, 500.0), "angle": 0.0, "elevation": 1.0,
		"speed": 0.0, "braking": true, "wait_time": 3.0, "jammed": false, "alive_time": 1.0,
	}
	var ramp_car := {
		"id": 3, "color_id": "green", "color": Color.GREEN,
		"path_edges": ramp_edges, "path_idx": ramp_idx, "edge_dist": 0.0,
		"pos": Vector2(400.0, 500.0), "angle": PI * 0.5, "elevation": 0.40,
		"speed": 0.0, "braking": true, "wait_time": 3.0, "jammed": false, "alive_time": 1.0,
	}
	var par_car := {
		"id": 4, "color_id": "orange", "color": Color.ORANGE,
		"path_edges": par_edges, "path_idx": par_idx, "edge_dist": 0.0,
		"pos": Vector2(392.0, 531.0), "angle": 0.0, "elevation": 0.0,
		"speed": 0.0, "braking": true, "wait_time": 3.0, "jammed": false, "alive_time": 1.0,
	}
	iso_sim.cars = [sol_car, pont1_car, ramp_car, par_car]
	var expected_spd := float(iso_graph.edges[sol_edges[sol_idx]]["max_speed"])
	var actual_spd := iso_sim._compute_target_speed(sol_car)
	if not _assert(is_equal_approx(actual_spd, expected_spd), "Sol car must NOT slow down for Pont 1, 0.40 ramp, or parallel lane (expected %.1f, got %.1f)" % [expected_spd, actual_spd]):
		return false

	# Test 13: Regression tests from bug review
	# 13a. Freehand bridge landing ramp (single 0.0 final sample must still produce a smooth ramp, not a cliff)
	var fh_land_pts := PackedVector2Array([
		Vector2(200.0, 500.0), Vector2(250.0, 500.0), Vector2(300.0, 500.0),
		Vector2(350.0, 500.0), Vector2(400.0, 500.0), Vector2(440.0, 500.0),
	])
	var fh_land_e := PackedFloat32Array([1.0, 1.0, 1.0, 1.0, 1.0, 0.0])
	var fh_land_res := PathRouter.build_freehand_stroke(fh_land_pts, fh_land_e, lvl)
	if not _assert(bool(fh_land_res["valid"]), "Freehand bridge landing onto single 0.0 sample should produce valid ramp: " + str(fh_land_res["reason"])):
		return false
	var fhl_elevs: PackedFloat32Array = fh_land_res["elevations"]
	var fhl_ramp_pts := 0
	for re in fhl_elevs:
		if re > 0.08 and re < 0.92:
			fhl_ramp_pts += 1
	if not _assert(fhl_ramp_pts >= 2 and absf(fhl_elevs[-1]) <= 0.02, "Freehand landing must have smooth descending ramp (>=2 mid pts) ending at 0.0, got %d" % fhl_ramp_pts):
		return false

	# 13b. Exact-vertex crossing detection
	var vx_a := RoadStroke.new()
	vx_a.id = 850
	vx_a.points = PackedVector2Array([Vector2(300.0, 500.0), Vector2(400.0, 500.0), Vector2(500.0, 500.0)])
	vx_a.elevations = PackedFloat32Array([0.0, 0.0, 0.0])
	var vx_b := RoadStroke.new()
	vx_b.id = 851
	vx_b.points = PackedVector2Array([Vector2(400.0, 420.0), Vector2(400.0, 500.0), Vector2(400.0, 580.0)])
	vx_b.elevations = PackedFloat32Array([0.0, 0.0, 0.0])
	var vx_graph := RoadGraph.new()
	vx_graph.build([vx_a, vx_b])
	if not _assert(vx_graph.conflict_zones.size() == 1, "Exact-vertex ground crossing must produce exactly 1 conflict zone, got %d" % vx_graph.conflict_zones.size()):
		return false

	# 13c. Fixed terminal elevation isolation (Pont 1 stroke ending over north_out must NOT connect)
	var north_out_stroke := RoadStroke.create_from_terminal(860, lvl.terminals[1])
	var p1_over_term := RoadStroke.new()
	p1_over_term.id = 861
	p1_over_term.points = PackedVector2Array([Vector2(668.0, 260.0), Vector2(668.0, 132.0)])
	p1_over_term.elevations = PackedFloat32Array([1.0, 1.0])
	var term_iso_graph := RoadGraph.new()
	term_iso_graph.build([north_out_stroke, p1_over_term])
	var last_p1_nid := -1
	for nid in range(term_iso_graph.nodes.size()):
		if int(term_iso_graph.nodes[nid]["stroke_id"]) == 861 and int(term_iso_graph.nodes[nid]["point_idx"]) == 1:
			last_p1_nid = nid
	if not _assert(last_p1_nid >= 0 and (term_iso_graph.nodes[last_p1_nid]["out_edges"] as Array).is_empty(), "Pont 1 stroke ending over ground OUT stub must NOT snap vertically to OUT terminal"):
		return false

	# 13d. Parallel lanes 22px apart must not snap sideways
	var par_a := RoadStroke.new()
	par_a.id = 870
	par_a.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(200.0, 500.0), Vector2(500.0, 500.0)]), 12.0)
	par_a.elevations = PackedFloat32Array()
	par_a.elevations.resize(par_a.points.size())
	par_a.elevations.fill(0.0)
	var par_b := RoadStroke.new()
	par_b.id = 871
	par_b.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(200.0, 522.0), Vector2(500.0, 522.0)]), 12.0)
	par_b.elevations = PackedFloat32Array()
	par_b.elevations.resize(par_b.points.size())
	par_b.elevations.fill(0.0)
	var par_graph := RoadGraph.new()
	par_graph.build([par_a, par_b])
	if not _assert(par_graph.conflict_zones.is_empty(), "Parallel ground lanes 22px apart must NOT snap sideways"):
		return false

	# 13e. Arc-length car-following across 7 consecutive 4px edges (28px < CAR_STOP_GAP = 30px)
	var seg_pts := PackedVector2Array()
	var seg_elevs := PackedFloat32Array()
	for idx_s in range(10):
		seg_pts.append(Vector2(200.0 + float(idx_s) * 4.0, 500.0))
		seg_elevs.append(0.0)
	var short_stroke := RoadStroke.new()
	short_stroke.id = 880
	short_stroke.points = seg_pts
	short_stroke.elevations = seg_elevs
	var short_graph := RoadGraph.new()
	short_graph.build([short_stroke])
	var short_edges: Array[int] = []
	for eid in range(short_graph.edges.size()):
		short_edges.append(eid)
	var short_sim := TrafficSim.new()
	short_sim.level = lvl
	short_sim.graph = short_graph
	var trail_car := {
		"id": 10, "color_id": "red", "color": Color.RED,
		"path_edges": short_edges, "path_idx": 0, "edge_dist": 0.0,
		"pos": Vector2(200.0, 500.0), "angle": 0.0, "elevation": 0.0,
		"speed": 150.0, "braking": false, "wait_time": 0.0, "jammed": false, "alive_time": 1.0,
	}
	var lead_car := {
		"id": 11, "color_id": "red", "color": Color.RED,
		"path_edges": short_edges, "path_idx": 7, "edge_dist": 0.0,
		"pos": Vector2(228.0, 500.0), "angle": 0.0, "elevation": 0.0,
		"speed": 0.0, "braking": true, "wait_time": 1.0, "jammed": false, "alive_time": 1.0,
	}
	short_sim.cars = [trail_car, lead_car]
	var follow_spd := short_sim._compute_target_speed(trail_car)
	if not _assert(is_equal_approx(follow_spd, 0.0), "Car following across 7 short 4px edges (28px < CAR_STOP_GAP) must stop cleanly (got %.1f)" % follow_spd):
		return false

	# Test 14: Relaxed deadlock jam detection, 20 interconnected World Maps, & SaveManager persistence
	# 14a. Stop-and-go congestion (slow/brief waits < 8.5s followed by >= 14px progress) must NOT jam
	var sag_in := RoadStroke.create_from_terminal(910, lvl.terminals[0]) # north_in -> (612, 132)
	var sag_out := RoadStroke.create_from_terminal(911, lvl.terminals[5]) # south_out (green) -> (612, 568)
	var sag_conn := RoadStroke.new()
	sag_conn.id = 912
	sag_conn.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(612.0, 132.0), Vector2(612.0, 568.0)]), 12.0)
	sag_conn.elevations = PackedFloat32Array()
	sag_conn.elevations.resize(sag_conn.points.size())
	sag_conn.elevations.fill(0.0)
	var sag_out2 := RoadStroke.create_from_terminal(913, lvl.terminals[3]) # east_out (blue) -> (1168, 384)
	var sag_conn2 := RoadStroke.new()
	sag_conn2.id = 914
	sag_conn2.points = PathRouter._resample_polyline(PackedVector2Array([Vector2(612.0, 260.0), Vector2(1168.0, 384.0)]), 12.0)
	sag_conn2.elevations = PackedFloat32Array()
	sag_conn2.elevations.resize(sag_conn2.points.size())
	sag_conn2.elevations.fill(1.0)
	var sag_graph := RoadGraph.new()
	sag_graph.build([sag_in, sag_out, sag_conn, sag_out2, sag_conn2])

	var sag_lvl := LevelData.create_level_1()
	sag_lvl.sim_duration = 12.0
	sag_lvl.terminals = [lvl.terminals[0].duplicate(), lvl.terminals[3].duplicate(), lvl.terminals[5].duplicate()]
	var sag_sim := TrafficSim.new()
	sag_sim.start(sag_lvl, sag_graph, 40.0)
	# Put a lone green car moving slowly with periodic stops (< 8.5s) in a scripted check
	var test_car_edges := sag_graph.find_path(int(sag_graph.in_nodes["north_in"]), "green", RandomNumberGenerator.new())
	if not _assert(not test_car_edges.is_empty(), "Stop-and-go route must exist"):
		return false
	var slow_car := {
		"id": 99, "color_id": "green", "color": Color.GREEN,
		"path_edges": test_car_edges, "path_idx": 0, "edge_dist": 0.0,
		"pos": Vector2(612.0, 56.0), "angle": PI * 0.5, "elevation": 0.0,
		"speed": 0.0, "braking": false, "wait_time": 0.0, "stuck_time": 0.0,
		"last_progress_pos": Vector2(612.0, 56.0), "jammed": false, "alive_time": 0.0,
	}
	sag_sim._spawners.clear()
	sag_sim.cars = [slow_car]
	for step_i in range(210): # 7s < SINGLE_CAR_FREEZE_LIMIT (14s) and lone car < GRIDLOCK_MIN_CARS
		sag_sim.step(dt)
	if not _assert(sag_sim.state == TrafficSim.State.RUNNING, "Brief wait / lone slow car must NOT falsely trigger JAMMED (got state=%d)" % sag_sim.state):
		return false

	# 14b. Two cars deadlocked with zero progress for >= 9.5s MUST trigger JAMMED
	var grid_sim := TrafficSim.new()
	grid_sim.level = sag_lvl
	grid_sim.graph = sag_graph
	grid_sim.state = TrafficSim.State.RUNNING
	var dcar1 := {
		"id": 201, "color_id": "green", "color": Color.GREEN,
		"path_edges": test_car_edges, "path_idx": 0, "edge_dist": 0.0,
		"pos": Vector2(612.0, 56.0), "angle": PI * 0.5, "elevation": 0.0,
		"speed": 0.0, "braking": false, "wait_time": 9.6, "stuck_time": 9.6,
		"last_progress_pos": Vector2(612.0, 56.0), "jammed": false, "alive_time": 10.0,
	}
	var dcar2 := {
		"id": 202, "color_id": "green", "color": Color.GREEN,
		"path_edges": test_car_edges, "path_idx": 1, "edge_dist": 0.0,
		"pos": Vector2(612.0, 94.0), "angle": PI * 0.5, "elevation": 0.0,
		"speed": 0.0, "braking": false, "wait_time": 9.6, "stuck_time": 9.6,
		"last_progress_pos": Vector2(612.0, 94.0), "jammed": false, "alive_time": 10.0,
	}
	grid_sim.cars = [dcar1, dcar2]
	grid_sim.step(0.05)
	if not _assert(grid_sim.state == TrafficSim.State.JAMMED, "2 deadlocked cars >= 9.5s MUST trigger JAMMED"):
		return false

	# 14c. 20 Interconnected World Maps integrity
	var world_maps := LevelData.create_world_maps()
	if not _assert(world_maps.size() == 20, "World map must contain 20 levels, got %d" % world_maps.size()):
		return false

	var grid := {}
	var diff_counts := {1: 0, 2: 0, 3: 0, 4: 0}
	var maps_with_houses := 0
	var maps_with_offices := 0
	var max_interval := 0.0
	var min_interval := INF

	for m in world_maps:
		grid["%d,%d" % [m.grid_pos.x, m.grid_pos.y]] = m
		diff_counts[m.difficulty] = int(diff_counts.get(m.difficulty, 0)) + 1
		var border_hub_in := 0
		var out_colors: Array[String] = []
		var office_colors: Array[String] = []
		var has_house := false
		var has_office := false
		for t in m.terminals:
			var tkind := str(t.get("kind", "border"))
			if str(t["type"]) == "out":
				out_colors.append(str(t["color_id"]))
				if tkind == "office":
					has_office = true
					office_colors.append(str(t["color_id"]))
			else:
				if tkind == "border":
					border_hub_in += 1
				elif tkind == "house":
					has_house = true
				var iv := float(t.get("spawn_interval", 1.0))
				max_interval = maxf(max_interval, iv)
				min_interval = minf(min_interval, iv)
			var tpts: PackedVector2Array = t["points"]
			var tip := tpts[-1] if str(t["type"]) == "in" else tpts[0]
			if not _assert(not m.is_point_in_solid(tip, 10.0), "%s terminal %s tip blocked by solid obstacle" % [m.map_id, str(t["id"])]):
				return false
			if not _assert(not m.is_point_in_water(tip, 14.0), "%s terminal %s tip blocked by river" % [m.map_id, str(t["id"])]):
				return false
		if has_house:
			maps_with_houses += 1
		if has_office:
			maps_with_offices += 1
		if not _assert(border_hub_in >= 3 and border_hub_in <= 4, "%s should have 3 or 4 border entrance hubs, got %d" % [m.map_id, border_hub_in]):
			return false
		var requested_colors: Array[String] = []
		for t in m.terminals:
			if str(t["type"]) == "in":
				var fl: Dictionary = t.get("flows", {})
				if not _assert(not fl.is_empty(), "%s terminal %s must have flows" % [m.map_id, str(t["id"])]):
					return false
				for fc in fl.keys():
					var fc_str := str(fc)
					if not requested_colors.has(fc_str):
						requested_colors.append(fc_str)
					if not _assert(out_colors.has(fc_str), "%s terminal %s references missing OUT color %s" % [m.map_id, str(t["id"]), fc_str]):
						return false
		for oc in office_colors:
			if not _assert(requested_colors.has(oc), "%s has office color '%s' not requested by any IN flow" % [m.map_id, oc]):
				return false

	if not _assert(int(diff_counts[1]) >= 3 and int(diff_counts[2]) >= 4 and int(diff_counts[3]) >= 4 and int(diff_counts[4]) >= 3, "All 4 difficulty tiers should be well represented: %s" % str(diff_counts)):
		return false
	if not _assert(maps_with_houses >= 8 and maps_with_offices >= 8, "Expected >=8 maps with houses (%d) and >=8 with offices (%d)" % [maps_with_houses, maps_with_offices]):
		return false
	if not _assert(max_interval >= 1.15 and min_interval <= 0.55, "Traffic intervals must span calm (>=1.15s, got %.2f) to rush hour (<=0.55s, got %.2f)" % [max_interval, min_interval]):
		return false

	# Verify exact pixel alignment across East<->West and South<->North borders
	for r in range(LevelData.WORLD_ROWS):
		for c in range(LevelData.WORLD_COLS):
			var cur: LevelData = grid["%d,%d" % [c, r]]
			if c + 1 < LevelData.WORLD_COLS:
				var right_m: LevelData = grid["%d,%d" % [c + 1, r]]
				var cur_e := _find_term_outer(cur.terminals, "east_out")
				var r_w := _find_term_outer(right_m.terminals, "west_in")
				if not _assert((cur_e.x >= 0.0) == (r_w.x >= 0.0), "East/West seam mismatch between %s and %s" % [cur.map_id, right_m.map_id]):
					return false
				if cur_e.x >= 0.0 and not _assert(absf(cur_e.y - r_w.y) < 0.5, "East/West corridor Y mismatch between %s (%.1f) and %s (%.1f)" % [cur.map_id, cur_e.y, right_m.map_id, r_w.y]):
					return false
			if r + 1 < LevelData.WORLD_ROWS:
				var bot_m: LevelData = grid["%d,%d" % [c, r + 1]]
				var cur_s := _find_term_outer(cur.terminals, "south_out")
				var b_n := _find_term_outer(bot_m.terminals, "north_in")
				if not _assert((cur_s.x >= 0.0) == (b_n.x >= 0.0), "South/North seam mismatch between %s and %s" % [cur.map_id, bot_m.map_id]):
					return false
				if cur_s.x >= 0.0 and not _assert(absf(cur_s.x - b_n.x) < 0.5, "South/North corridor X mismatch between %s (%.1f) and %s (%.1f)" % [cur.map_id, cur_s.x, bot_m.map_id, b_n.x]):
					return false

	# 14d. SaveManager persistence per map + total score
	var test_save_path := "user://autobahn_test_save.json"
	var sm := SaveManager.new(test_save_path)
	sm.clear_all()
	sm.save_map_strokes("map_02", [fh_stroke])
	var new_rec1 := sm.record_map_completion("map_02", 680, 3, 55.0, 92.0)
	var new_rec_low := sm.record_map_completion("map_02", 500, 2, 70.0, 80.0)
	if not _assert(new_rec1 and not new_rec_low, "SaveManager should mark 680 as new record and ignore lower 500"):
		return false
	var sm2 := SaveManager.new(test_save_path)
	sm2.load_data()
	var loaded_res := sm2.load_map_strokes("map_02", 100)
	var loaded_strokes: Array = loaded_res["strokes"]
	if not _assert(sm2.get_total_score() == 680 and sm2.get_completed_count() == 1 and loaded_strokes.size() == 1, "SaveManager should persist scores and strokes across reloads"):
		return false
	var new_rec_high := sm2.record_map_completion("map_02", 820, 3, 45.0, 105.0)
	if not _assert(new_rec_high and sm2.get_total_score() == 820, "SaveManager should update best score when beaten"):
		return false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(test_save_path))

	# Test 15: Zero-length snap edge direction, zipper-merge fairness, & unconnected diagnostics
	# 15a. West-going stroke snapping cleanly onto another West-going stroke vertex must inherit (-1, 0) dir
	var west_host := RoadStroke.new()
	west_host.id = 950
	west_host.points = PackedVector2Array([Vector2(600.0, 300.0), Vector2(500.0, 300.0), Vector2(400.0, 300.0)])
	west_host.elevations = PackedFloat32Array([0.0, 0.0, 0.0])
	var west_join := RoadStroke.new()
	west_join.id = 951
	west_join.points = PackedVector2Array([Vector2(500.0, 300.0), Vector2(460.0, 360.0)])
	west_join.elevations = PackedFloat32Array([0.0, 0.0])
	var snap_dir_graph := RoadGraph.new()
	snap_dir_graph.build([west_host, west_join])
	var found_snap_dir := false
	for eid in range(snap_dir_graph.edges.size()):
		var e: Dictionary = snap_dir_graph.edges[eid]
		if int(e["stroke_id"]) == 951:
			var f_pos: Vector2 = snap_dir_graph.nodes[int(e["from"])]["pos"]
			var t_pos: Vector2 = snap_dir_graph.nodes[int(e["to"])]["pos"]
			if f_pos.distance_squared_to(t_pos) <= 0.001:
				found_snap_dir = true
				if not _assert(Vector2(e["dir"]).x < -0.2, "Zero-length start snap edge must inherit host/outgoing direction, not default RIGHT, got %s" % str(e["dir"])):
					return false
	if not _assert(found_snap_dir, "Test 15a should locate zero-length snap link"):
		return false

	# 15b. Zipper-merge fairness: side-branch car waiting 2.5s must not yield to non-waiting car outside core
	var zm_cz_id := 0
	var zm_sim := TrafficSim.new()
	zm_sim.level = lvl
	zm_sim.graph = iso_graph
	var zm_cz: Dictionary = iso_graph.conflict_zones[zm_cz_id]
	var czp: Vector2 = zm_cz["pos"]
	var zm_waiting := {
		"id": 301, "color_id": "red", "color": Color.RED,
		"path_edges": [sol_edges[sol_idx]], "path_idx": 0, "edge_dist": 0.0,
		"pos": czp + Vector2(-24.0, 0.0), "angle": 0.0, "elevation": 0.0,
		"speed": 0.0, "braking": true, "wait_time": 2.5, "stuck_time": 2.5,
		"last_progress_pos": czp + Vector2(-24.0, 0.0), "jammed": false, "alive_time": 3.0,
	}
	# Find edge index feeding merge node (400, 500) on merge stroke 802
	var merge_edges: Array[int] = []
	for eid in range(iso_graph.edges.size()):
		if int(iso_graph.edges[eid]["stroke_id"]) == 802:
			merge_edges.append(eid)
	var zm_incoming := {
		"id": 302, "color_id": "red", "color": Color.RED,
		"path_edges": merge_edges, "path_idx": merge_edges.size() - 1, "edge_dist": 0.0,
		"pos": czp + Vector2(-12.0, -14.0), "angle": PI * 0.25, "elevation": 0.0,
		"speed": 120.0, "braking": false, "wait_time": 0.0, "stuck_time": 0.0,
		"last_progress_pos": czp + Vector2(-12.0, -14.0), "jammed": false, "alive_time": 1.0,
	}
	zm_sim.cars = [zm_waiting, zm_incoming]
	var waiting_yields := zm_sim._should_yield_at_zone(zm_waiting, zm_cz_id, czp, float(zm_cz["radius"]), float(zm_cz["elevation"]))
	if not _assert(not waiting_yields, "Waiting side-branch car (stuck_time=2.5s) must get zipper priority over non-waiting car outside core"):
		return false

	# 15c. Unconnected network failure diagnostics
	if not _assert(bad_sim.fail_kind == "unconnected", "Disconnected sim must report fail_kind == 'unconnected', got '%s'" % bad_sim.fail_kind):
		return false
	if not _assert(bad_sim.fail_missing_pairs.size() > 0 and bad_sim.fail_reason.contains("→"), "Disconnected sim must list explicit missing terminal pairs in fail_reason: %s" % bad_sim.fail_reason):
		return false

	# Test 16: SoundManager procedural calm audio synthesis & mute persistence
	var snd := SoundManager.new()
	snd.init_sounds()
	if not _assert(snd.clips.size() >= 12, "SoundManager should synthesize >= 12 calm audio clips, got %d" % snd.clips.size()):
		return false
	for cname in snd.clips.keys():
		var wav: AudioStreamWAV = snd.clips[cname]
		if not _assert(wav != null and wav.data.size() > 100, "Audio clip '%s' should have valid PCM data" % str(cname)):
			return false
		var max_abs := 0.0
		@warning_ignore("integer_division")
		var sample_cnt := wav.data.size() / 2
		for si in range(0, sample_cnt, 16):
			var s_val := float(wav.data.decode_s16(si * 2)) / 32767.0
			max_abs = maxf(max_abs, absf(s_val))
		if not _assert(max_abs <= 0.90, "Audio clip '%s' peak amplitude must stay <= 0.90 (got %.2f)" % [str(cname), max_abs]):
			snd.free()
			return false
	snd.clips.clear()
	snd.free()

	var mute_save := "user://autobahn_mute_test.json"
	var msm := SaveManager.new(mute_save)
	msm.clear_all()
	msm.set_muted(true)
	var msm2 := SaveManager.new(mute_save)
	msm2.load_data()
	if not _assert(msm2.is_muted(), "SaveManager must persist muted preference across reloads"):
		return false
	DirAccess.remove_absolute(ProjectSettings.globalize_path(mute_save))

	# Test 17: Interior House -> Office & border simulation delivery (Map 2: House M1 + 3 border hubs)
	var m2: LevelData = world_maps[1]
	var m2_strokes: Array = []
	var m2_sid := 1
	for term in m2.terminals:
		m2_strokes.append(RoadStroke.create_from_terminal(m2_sid, term))
		m2_sid += 1
	# Connect House M1 (tip at (465, 287)) + 3 border hubs around hill (835, 410) r=48
	var m2_conns := [
		[Vector2(465.0, 287.0), Vector2(640.0, 310.0), Vector2(1168.0, 384.0)], # m1_in -> east_out
		[Vector2(465.0, 287.0), Vector2(540.0, 440.0), Vector2(612.0, 568.0)], # m1_in -> south_out
		[Vector2(112.0, 384.0), Vector2(520.0, 384.0), Vector2(1168.0, 384.0)], # west_in -> east_out
		[Vector2(112.0, 384.0), Vector2(360.0, 480.0), Vector2(612.0, 568.0)], # west_in -> south_out
		[Vector2(1168.0, 328.0), Vector2(760.0, 300.0), Vector2(112.0, 328.0)], # east_in -> west_out
		[Vector2(1168.0, 328.0), Vector2(720.0, 320.0), Vector2(612.0, 568.0)], # east_in -> south_out
		[Vector2(668.0, 568.0), Vector2(880.0, 520.0), Vector2(1168.0, 384.0)], # south_in -> east_out
		[Vector2(668.0, 568.0), Vector2(400.0, 410.0), Vector2(112.0, 328.0)], # south_in -> west_out
	]
	for mc in m2_conns:
		var me := PackedFloat32Array()
		me.resize(mc.size())
		me.fill(0.0)
		var mres := PathRouter.build_snap_stroke(PackedVector2Array(mc), me, m2)
		if not _assert(bool(mres["valid"]), "Map 2 connector should be valid: " + str(mres["reason"])):
			return false
		var ms := RoadStroke.new()
		ms.id = m2_sid
		m2_sid += 1
		ms.points = mres["points"]
		ms.elevations = mres["elevations"]
		ms.recompute_concrete()
		m2_strokes.append(ms)
	var m2_graph := RoadGraph.new()
	m2_graph.build(m2_strokes)
	var m2_missing := m2_graph.get_missing_connections(m2)
	if not _assert(m2_missing.is_empty(), "Map 2 with House M1 should have 0 missing connections, got: " + str(m2_missing)):
		return false
	var m2_sim := TrafficSim.new()
	m2_sim.start(m2, m2_graph, 80.0)
	for _st in range(360): # 12s simulation
		m2_sim.step(dt)
		if m2_sim.state == TrafficSim.State.JAMMED:
			break
	if not _assert(m2_sim.state == TrafficSim.State.RUNNING and m2_sim.cars_delivered >= 10, "Map 2 with interior House M1 should deliver >= 10 cars cleanly (state=%d delivered=%d)" % [m2_sim.state, m2_sim.cars_delivered]):
		return false

	return true


func _find_term_outer(terms: Array[Dictionary], tid: String) -> Vector2:
	for t in terms:
		if str(t["id"]) == tid:
			var pts: PackedVector2Array = t["points"]
			return pts[0] if str(t["type"]) == "in" else pts[-1]
	return Vector2(-1.0, -1.0)
