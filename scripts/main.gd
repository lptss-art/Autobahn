extends Node2D

enum DrawPhase { NONE, PENDING_PRESS, FREEHAND, SNAP_CHAIN }
enum AppScreen { WORLD_MAP, LEVEL_EDITOR }

const DRAG_THRESHOLD := 12.0

@onready var renderer: WorldRenderer = $WorldRenderer
@onready var hud: GameHUD = $HUD

var screen: int = AppScreen.WORLD_MAP
var world_maps: Array[LevelData] = []
var current_map_idx: int = 0
var save_manager: SaveManager = null
var sound_manager: SoundManager = null
var world_map_view: WorldMapView = null

var level: LevelData
var strokes: Array = []
var undo_stack: Array = []
var redo_stack: Array = []
var next_stroke_id: int = 100

var graph: RoadGraph = RoadGraph.new()
var sim: TrafficSim = TrafficSim.new()

var tool_mode: String = "draw" # "draw" or "erase"
var target_elevation: int = 0
var is_paused: bool = false
var sim_speed: float = 1.0
var _result_shown: bool = false

var draw_phase: int = DrawPhase.NONE
var press_pos: Vector2 = Vector2.ZERO
var raw_pts: PackedVector2Array = PackedVector2Array()
var raw_elevs: PackedFloat32Array = PackedFloat32Array()
var snap_waypoints: PackedVector2Array = PackedVector2Array()
var snap_elevs: PackedFloat32Array = PackedFloat32Array()
var snap_target: Dictionary = {}
var preview: Dictionary = {}
var hover_erase_id: int = -1
var hover_erase_span: Dictionary = {}
var hovered_terminal_id: String = ""
var show_all_flows: bool = false
var start_term_dir: Vector2 = Vector2.ZERO
var mouse_pos: Vector2 = Vector2(640.0, 360.0)
var _cached_missing_summary: String = ""
var _cached_missing_pairs: Array[Dictionary] = []


func _ready() -> void:
	world_maps = LevelData.create_world_maps()
	save_manager = SaveManager.new()
	save_manager.load_data()

	sound_manager = SoundManager.new()
	add_child(sound_manager)
	sound_manager.set_muted(save_manager.is_muted())

	world_map_view = WorldMapView.new()
	add_child(world_map_view)
	world_map_view.map_selected.connect(_open_map)
	world_map_view.mute_toggled.connect(_on_mute_toggled)

	_connect_hud()
	hud.set_muted(save_manager.is_muted())
	_open_world_map()


func _open_world_map() -> void:
	var from_editor := (screen == AppScreen.LEVEL_EDITOR and level != null)
	if from_editor and save_manager != null:
		save_manager.save_map_strokes(level.map_id, strokes)
	_cancel_drawing()
	is_paused = false
	_result_shown = false
	sim.reset()
	hud.hide_result()
	renderer.visible = false
	hud.visible = false
	screen = AppScreen.WORLD_MAP
	world_map_view.refresh(world_maps, save_manager)
	world_map_view.visible = true
	if from_editor and sound_manager != null:
		sound_manager.play_ui_click()


func _open_map(idx: int) -> void:
	if idx < 0 or idx >= world_maps.size():
		return
	if sound_manager != null:
		sound_manager.play_ui_click()
	current_map_idx = idx
	level = world_maps[idx]
	screen = AppScreen.LEVEL_EDITOR
	world_map_view.visible = false
	renderer.visible = true
	hud.visible = true
	hud.hide_result()
	_result_shown = false
	is_paused = false
	sim.reset()
	_cancel_drawing()
	_init_fixed_strokes()

	if save_manager != null:
		var loaded := save_manager.load_map_strokes(level.map_id, 100)
		var loaded_strokes: Array = loaded["strokes"]
		for ls in loaded_strokes:
			strokes.append(ls)
		next_stroke_id = maxi(100, int(loaded["next_id"]))
		var rec := save_manager.get_map_record(level.map_id)
		hud.set_best_score(int(rec.get("best_score", 0)), int(rec.get("best_stars", 0)))
	else:
		next_stroke_id = 100
		hud.set_best_score(0, 0)

	hud.set_title(level.level_name, level.get_difficulty_label())
	_refresh_network_diagnostics()
	_sync_views()


func _process(delta: float) -> void:
	if screen != AppScreen.LEVEL_EDITOR:
		return
	if sim.state == TrafficSim.State.RUNNING and not is_paused:
		var prev_delivered := sim.cars_delivered
		var scaled_dt := minf(delta, 0.05) * sim_speed
		var substeps := maxi(1, int(ceil(sim_speed)))
		var sub_dt := scaled_dt / float(substeps)
		for _s in range(substeps):
			sim.step(sub_dt)
			if sim.state != TrafficSim.State.RUNNING:
				break
		if sim.cars_delivered > prev_delivered and sound_manager != null:
			sound_manager.play_car_delivered()
		_sync_views()
		if (sim.state == TrafficSim.State.JAMMED or sim.state == TrafficSim.State.COMPLETED) and not _result_shown:
			_result_shown = true
			var concrete := _total_concrete()
			var best_score := 0
			var is_new_record := false
			if sim.state == TrafficSim.State.COMPLETED:
				if sound_manager != null:
					sound_manager.play_success(sim.get_star_rating())
				if save_manager != null:
					save_manager.save_map_strokes(level.map_id, strokes)
					is_new_record = save_manager.record_map_completion(
						level.map_id, sim.get_score_int(), sim.get_star_rating(), concrete, sim.avg_speed_kmh
					)
					var rec := save_manager.get_map_record(level.map_id)
					best_score = int(rec.get("best_score", 0))
					hud.set_best_score(best_score, int(rec.get("best_stars", 0)))
			elif sim.state == TrafficSim.State.JAMMED and sound_manager != null:
				sound_manager.play_jam(sim.fail_kind == "unconnected")
			hud.show_result(sim, concrete, best_score, is_new_record)


func _unhandled_input(event: InputEvent) -> void:
	if screen != AppScreen.LEVEL_EDITOR:
		return
	if event is InputEventKey and event.pressed and not event.echo:
		_handle_key(event)
		return

	if event is InputEventMouseMotion:
		mouse_pos = get_canvas_transform().affine_inverse() * event.position
		_handle_mouse_motion()
		return

	if event is InputEventMouseButton:
		mouse_pos = get_canvas_transform().affine_inverse() * event.position
		_handle_mouse_button(event)


func _handle_key(event: InputEventKey) -> void:
	var ctrl := event.ctrl_pressed or event.meta_pressed
	if ctrl and event.keycode == KEY_Z:
		if event.shift_pressed:
			_on_redo()
		elif draw_phase == DrawPhase.SNAP_CHAIN:
			_pop_snap_waypoint()
		else:
			_on_undo()
		return
	if ctrl and event.keycode == KEY_Y:
		_on_redo()
		return

	match event.keycode:
		KEY_1:
			_on_elevation_selected(0)
		KEY_2:
			_on_elevation_selected(1)
		KEY_3:
			_on_elevation_selected(2)
		KEY_E:
			_on_tool_selected("erase" if tool_mode != "erase" else "draw")
		KEY_F:
			_on_flows_toggled(not show_all_flows)
		KEY_M:
			if sim.state == TrafficSim.State.IDLE and draw_phase == DrawPhase.NONE:
				_open_world_map()
		KEY_SPACE:
			if sim.state == TrafficSim.State.IDLE:
				_on_play_toggle()
			else:
				_on_pause_toggle()
		KEY_BACKSPACE:
			if draw_phase == DrawPhase.SNAP_CHAIN:
				_pop_snap_waypoint()
		KEY_ENTER, KEY_KP_ENTER:
			if draw_phase == DrawPhase.SNAP_CHAIN:
				_commit_snap_chain()
		KEY_ESCAPE:
			if draw_phase != DrawPhase.NONE:
				_cancel_drawing()
			elif sim.state != TrafficSim.State.IDLE:
				_on_back_to_edit()


func _handle_mouse_motion() -> void:
	var editing := (sim.state == TrafficSim.State.IDLE)
	if not editing:
		return

	var hovered_term := level.find_terminal_at(mouse_pos)
	hovered_terminal_id = str(hovered_term.get("id", ""))

	if tool_mode == "erase":
		hover_erase_span = PathRouter.find_erase_span(mouse_pos, strokes)
		hover_erase_id = int(hover_erase_span.get("stroke_id", -1))
		snap_target = {}
		_sync_views()
		return

	hover_erase_id = -1
	hover_erase_span = {}
	snap_target = PathRouter.find_snap_target(mouse_pos, strokes, float(target_elevation))
	var end_dir := Vector2.ZERO
	if bool(snap_target.get("snapped", false)) and str(snap_target.get("terminal_type", "")) == "out":
		end_dir = snap_target.get("terminal_dir", Vector2.ZERO)

	if draw_phase == DrawPhase.PENDING_PRESS:
		if mouse_pos.distance_to(press_pos) > DRAG_THRESHOLD:
			draw_phase = DrawPhase.FREEHAND
			raw_pts.append(mouse_pos)
			raw_elevs.append(float(target_elevation))
			preview = PathRouter.build_freehand_stroke(raw_pts, raw_elevs, level, start_term_dir, end_dir)
	elif draw_phase == DrawPhase.FREEHAND:
		if raw_pts.is_empty() or mouse_pos.distance_to(raw_pts[-1]) >= 6.0:
			raw_pts.append(mouse_pos)
			raw_elevs.append(float(target_elevation))
			preview = PathRouter.build_freehand_stroke(raw_pts, raw_elevs, level, start_term_dir, end_dir)
	elif draw_phase == DrawPhase.SNAP_CHAIN:
		var preview_pts := snap_waypoints.duplicate()
		var preview_elevs := snap_elevs.duplicate()
		var is_snapped := bool(snap_target.get("snapped", false))
		var end_pos: Vector2 = snap_target["pos"] if is_snapped else mouse_pos
		var end_elev := float(target_elevation)
		if is_snapped:
			if str(snap_target.get("terminal_type", "")) == "out":
				end_elev = 0.0
			elif str(snap_target.get("terminal_type", "")) == "":
				end_elev = float(snap_target["elevation"])
		if preview_pts.is_empty() or end_pos.distance_to(preview_pts[-1]) >= 8.0:
			preview_pts.append(end_pos)
			preview_elevs.append(end_elev)
			preview = PathRouter.build_snap_stroke(preview_pts, preview_elevs, level, start_term_dir, end_dir)
		elif snap_waypoints.size() >= 2:
			preview = PathRouter.build_snap_stroke(snap_waypoints, snap_elevs, level, start_term_dir, Vector2.ZERO)
		else:
			preview = {}

	_sync_views()


func _handle_mouse_button(event: InputEventMouseButton) -> void:
	if sim.state != TrafficSim.State.IDLE:
		return

	# Mouse wheel switches elevation
	if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_UP:
		_on_elevation_selected(mini(2, target_elevation + 1))
		return
	if event.pressed and event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
		_on_elevation_selected(maxi(0, target_elevation - 1))
		return

	# Right click commits snap chain, cancels active drag, or erases hovered span
	if event.pressed and event.button_index == MOUSE_BUTTON_RIGHT:
		if draw_phase == DrawPhase.SNAP_CHAIN:
			_commit_snap_chain()
		elif draw_phase != DrawPhase.NONE:
			_cancel_drawing()
		else:
			var span := PathRouter.find_erase_span(mouse_pos, strokes)
			if bool(span.get("found", false)):
				_erase_span(span)
		return

	if event.button_index != MOUSE_BUTTON_LEFT:
		return

	if tool_mode == "erase":
		if event.pressed:
			var span := PathRouter.find_erase_span(mouse_pos, strokes)
			if bool(span.get("found", false)):
				_erase_span(span)
		return

	# Draw mode (Hybrid: Hold = Freehand, Click = Snap point)
	if event.pressed:
		if event.double_click and draw_phase == DrawPhase.SNAP_CHAIN and snap_waypoints.size() >= 2:
			_commit_snap_chain()
			return

		press_pos = mouse_pos
		snap_target = PathRouter.find_snap_target(mouse_pos, strokes, float(target_elevation))
		var start_snapped := bool(snap_target.get("snapped", false))
		var start_pos: Vector2 = snap_target["pos"] if start_snapped else mouse_pos
		var start_elev := float(target_elevation)
		if start_snapped:
			if str(snap_target.get("terminal_type", "")) == "in":
				start_elev = 0.0
			elif str(snap_target.get("terminal_type", "")) == "":
				start_elev = float(snap_target["elevation"])

		if draw_phase != DrawPhase.SNAP_CHAIN:
			start_term_dir = snap_target.get("terminal_dir", Vector2.ZERO) if (start_snapped and str(snap_target.get("terminal_type", "")) == "in") else Vector2.ZERO
			draw_phase = DrawPhase.PENDING_PRESS
			raw_pts = PackedVector2Array([start_pos])
			raw_elevs = PackedFloat32Array([start_elev])
			preview = {}
	else:
		if draw_phase == DrawPhase.FREEHAND:
			var end_snap := PathRouter.find_snap_target(mouse_pos, strokes, float(target_elevation))
			var end_snapped := bool(end_snap.get("snapped", false))
			var end_pos: Vector2 = end_snap["pos"] if end_snapped else mouse_pos
			var end_elev := float(target_elevation)
			var end_dir := Vector2.ZERO
			if end_snapped:
				if str(end_snap.get("terminal_type", "")) == "out":
					end_elev = 0.0
					end_dir = end_snap.get("terminal_dir", Vector2.ZERO)
				elif str(end_snap.get("terminal_type", "")) == "":
					end_elev = float(end_snap["elevation"])
			raw_pts.append(end_pos)
			raw_elevs.append(end_elev)

			var res := PathRouter.build_freehand_stroke(raw_pts, raw_elevs, level, start_term_dir, end_dir)
			if bool(res["valid"]):
				_commit_new_stroke(res["points"], res["elevations"])
			else:
				var p_pts: PackedVector2Array = res.get("valid_prefix_points", PackedVector2Array())
				var p_elevs: PackedFloat32Array = res.get("valid_prefix_elevations", PackedFloat32Array())
				if p_pts.size() >= 2:
					_commit_new_stroke(p_pts, p_elevs)
					hud.show_hint("Tracé posé jusqu'au point bloquant (%s) — continue ou Ctrl+Z" % str(res["reason"]))
				else:
					if sound_manager != null:
						sound_manager.play_invalid()
					hud.show_hint(str(res["reason"]))
			_cancel_drawing()
		elif draw_phase == DrawPhase.PENDING_PRESS:
			# Short click -> start snap-point chain
			var pt: Vector2 = raw_pts[0] if raw_pts.size() > 0 else mouse_pos
			var elev: float = raw_elevs[0] if raw_elevs.size() > 0 else float(target_elevation)
			draw_phase = DrawPhase.SNAP_CHAIN
			snap_waypoints = PackedVector2Array([pt])
			snap_elevs = PackedFloat32Array([elev])
			preview = {}
			if sound_manager != null:
				sound_manager.play_pencil_tick()
		elif draw_phase == DrawPhase.SNAP_CHAIN:
			# Subsequent short click in snap-point chain (non-destructive if invalid!)
			var click_snap := PathRouter.find_snap_target(mouse_pos, strokes, float(target_elevation))
			var snapped_to_target := bool(click_snap.get("snapped", false))
			var pt: Vector2 = click_snap["pos"] if snapped_to_target else mouse_pos
			var elev := float(target_elevation)
			var end_dir := Vector2.ZERO
			if snapped_to_target:
				if str(click_snap.get("terminal_type", "")) == "out":
					elev = 0.0
					end_dir = click_snap.get("terminal_dir", Vector2.ZERO)
				elif str(click_snap.get("terminal_type", "")) == "":
					elev = float(click_snap["elevation"])

			if snap_waypoints.is_empty() or pt.distance_to(snap_waypoints[-1]) >= 8.0:
				var cand_pts := snap_waypoints.duplicate()
				var cand_elevs := snap_elevs.duplicate()
				cand_pts.append(pt)
				cand_elevs.append(elev)
				var test_res := PathRouter.build_snap_stroke(cand_pts, cand_elevs, level, start_term_dir, end_dir)
				if not bool(test_res["valid"]):
					preview = test_res
					if sound_manager != null:
						sound_manager.play_invalid()
					hud.show_hint(str(test_res["reason"]))
					_sync_views()
					return

				if snapped_to_target and str(click_snap.get("terminal_type", "")) != "in" and cand_pts.size() >= 2:
					_commit_new_stroke(test_res["points"], test_res["elevations"])
					_cancel_drawing()
					return
				snap_waypoints = cand_pts
				snap_elevs = cand_elevs
				preview = test_res
				if sound_manager != null:
					sound_manager.play_pencil_tick()

	_sync_views()


func _commit_snap_chain(end_dir: Vector2 = Vector2.ZERO) -> void:
	if snap_waypoints.size() >= 2:
		var res := PathRouter.build_snap_stroke(snap_waypoints, snap_elevs, level, start_term_dir, end_dir)
		if bool(res["valid"]):
			_commit_new_stroke(res["points"], res["elevations"])
			_cancel_drawing()
		else:
			preview = res
			if sound_manager != null:
				sound_manager.play_invalid()
			hud.show_hint(str(res["reason"]))
			_sync_views()
	else:
		_cancel_drawing()


func _pop_snap_waypoint() -> void:
	if sound_manager != null:
		sound_manager.play_undo()
	if snap_waypoints.size() <= 1:
		_cancel_drawing()
		return
	snap_waypoints.resize(snap_waypoints.size() - 1)
	snap_elevs.resize(snap_elevs.size() - 1)
	if snap_waypoints.size() >= 2:
		preview = PathRouter.build_snap_stroke(snap_waypoints, snap_elevs, level, start_term_dir)
	else:
		preview = {}
	_sync_views()


func _cancel_drawing() -> void:
	draw_phase = DrawPhase.NONE
	start_term_dir = Vector2.ZERO
	raw_pts = PackedVector2Array()
	raw_elevs = PackedFloat32Array()
	snap_waypoints = PackedVector2Array()
	snap_elevs = PackedFloat32Array()
	preview = {}
	_sync_views()


func _commit_new_stroke(pts: PackedVector2Array, elevs: PackedFloat32Array) -> void:
	if pts.size() < 2:
		return
	_push_undo()
	var s := RoadStroke.new()
	s.id = next_stroke_id
	next_stroke_id += 1
	s.points = pts
	s.elevations = elevs
	s.recompute_concrete()
	strokes.append(s)
	if save_manager != null and level != null:
		save_manager.save_map_strokes(level.map_id, strokes)
	if sound_manager != null:
		var has_bridge := false
		for e in elevs:
			if e > 0.35:
				has_bridge = true
				break
		sound_manager.play_road_commit(has_bridge)
	_refresh_network_diagnostics()
	_sync_views()


func _erase_span(span: Dictionary) -> void:
	if not bool(span.get("found", false)):
		return
	_push_undo()
	var res := PathRouter.erase_span_from_strokes(strokes, span, next_stroke_id)
	strokes = res["strokes"]
	next_stroke_id = int(res["next_id"])
	hover_erase_id = -1
	hover_erase_span = {}
	if sound_manager != null:
		sound_manager.play_erase()
	_refresh_network_diagnostics()
	_sync_views()


func _init_fixed_strokes() -> void:
	strokes.clear()
	undo_stack.clear()
	redo_stack.clear()
	var sid := 1
	for term in level.terminals:
		strokes.append(RoadStroke.create_from_terminal(sid, term))
		sid += 1


func _snapshot_player_strokes() -> Array:
	var snap: Array = []
	for s_var in strokes:
		var s: RoadStroke = s_var
		if not s.is_fixed:
			snap.append(s.clone())
	return snap


func _restore_player_strokes(snap: Array) -> void:
	var kept: Array = []
	for s_var in strokes:
		var s: RoadStroke = s_var
		if s.is_fixed:
			kept.append(s)
	for p_var in snap:
		kept.append((p_var as RoadStroke).clone())
	strokes = kept


func _push_undo() -> void:
	undo_stack.append(_snapshot_player_strokes())
	if undo_stack.size() > 60:
		undo_stack.remove_at(0)
	redo_stack.clear()


func _on_undo() -> void:
	if sim.state != TrafficSim.State.IDLE or undo_stack.is_empty():
		return
	_cancel_drawing()
	redo_stack.append(_snapshot_player_strokes())
	var prev: Array = undo_stack.pop_back()
	_restore_player_strokes(prev)
	if sound_manager != null:
		sound_manager.play_undo()
	_refresh_network_diagnostics()
	_sync_views()


func _on_redo() -> void:
	if sim.state != TrafficSim.State.IDLE or redo_stack.is_empty():
		return
	_cancel_drawing()
	undo_stack.append(_snapshot_player_strokes())
	var next_snap: Array = redo_stack.pop_back()
	_restore_player_strokes(next_snap)
	if sound_manager != null:
		sound_manager.play_redo()
	_refresh_network_diagnostics()
	_sync_views()


func _on_clear() -> void:
	if sim.state != TrafficSim.State.IDLE:
		return
	_cancel_drawing()
	var has_player := false
	for s_var in strokes:
		if not (s_var as RoadStroke).is_fixed:
			has_player = true
			break
	if not has_player:
		return
	_push_undo()
	_restore_player_strokes([])
	if sound_manager != null:
		sound_manager.play_erase()
	_refresh_network_diagnostics()
	_sync_views()


func _on_tool_selected(new_tool: String) -> void:
	_cancel_drawing()
	if tool_mode != new_tool and sound_manager != null:
		sound_manager.play_ui_click()
	tool_mode = new_tool
	hover_erase_id = -1
	hover_erase_span = {}
	_sync_views()


func _on_flows_toggled(show_flows: bool) -> void:
	show_all_flows = show_flows
	if sound_manager != null:
		sound_manager.play_ui_click()
	_sync_views()


func _on_elevation_selected(elev: int) -> void:
	var new_elev := clampi(elev, 0, 2)
	var changed := (new_elev != target_elevation)
	target_elevation = new_elev
	if tool_mode == "erase":
		tool_mode = "draw"
	if changed and sound_manager != null:
		sound_manager.play_elevation(target_elevation)
	if draw_phase == DrawPhase.SNAP_CHAIN and snap_waypoints.size() >= 1:
		_handle_mouse_motion()
	elif draw_phase == DrawPhase.FREEHAND and not raw_elevs.is_empty():
		raw_elevs[raw_elevs.size() - 1] = float(target_elevation)
		var end_dir := Vector2.ZERO
		if bool(snap_target.get("snapped", false)) and str(snap_target.get("terminal_type", "")) == "out":
			end_dir = snap_target.get("terminal_dir", Vector2.ZERO)
		preview = PathRouter.build_freehand_stroke(raw_pts, raw_elevs, level, start_term_dir, end_dir)
		_sync_views()
	else:
		_sync_views()


func _on_play_toggle() -> void:
	if sim.state == TrafficSim.State.IDLE:
		_start_simulation()
	else:
		_on_back_to_edit()


func _on_pause_toggle() -> void:
	if sim.state == TrafficSim.State.RUNNING:
		is_paused = not is_paused
		if sound_manager != null:
			sound_manager.play_ui_click()
		_sync_views()


func _on_speed_selected(speed_mult: float) -> void:
	sim_speed = speed_mult
	if sound_manager != null:
		sound_manager.play_ui_click()
	_sync_views()


func _start_simulation() -> void:
	_cancel_drawing()
	hud.hide_result()
	_result_shown = false
	is_paused = false
	graph.build(strokes)
	var concrete := _total_concrete()
	sim.start(level, graph, concrete)
	if sound_manager != null:
		sound_manager.play_sim_start()
	_sync_views()


func _on_back_to_edit() -> void:
	hud.hide_result()
	_result_shown = false
	is_paused = false
	sim.reset()
	if sound_manager != null:
		sound_manager.play_ui_click()
	_sync_views()


func _on_mute_toggled() -> void:
	var next_muted := not save_manager.is_muted() if save_manager != null else not sound_manager.muted
	if save_manager != null:
		save_manager.set_muted(next_muted)
	if sound_manager != null:
		sound_manager.set_muted(next_muted)
		if not next_muted:
			sound_manager.play_ui_click()
	hud.set_muted(next_muted)
	if is_instance_valid(world_map_view):
		world_map_view.queue_redraw()


func _total_concrete() -> float:
	var total := 0.0
	for s_var in strokes:
		var s: RoadStroke = s_var
		total += s.concrete_cost
	return total


func _refresh_network_diagnostics() -> void:
	if level == null:
		_cached_missing_summary = ""
		_cached_missing_pairs.clear()
		return
	graph.build(strokes)
	_cached_missing_pairs = TrafficSim.collect_missing_pairs(level, graph)
	if _cached_missing_pairs.is_empty():
		_cached_missing_summary = ""
		return
	var tags: Array[String] = []
	for p in _cached_missing_pairs:
		tags.append("%s→%s" % [str(p["from_label"]), str(p["to_label"])])
	if tags.size() > 4:
		_cached_missing_summary = ", ".join(tags.slice(0, 4)) + "…"
	else:
		_cached_missing_summary = ", ".join(tags)


func _sync_views() -> void:
	var editing := (sim.state == TrafficSim.State.IDLE)
	renderer.level = level
	renderer.strokes = strokes
	renderer.sim = sim
	renderer.preview = preview
	renderer.snap_waypoints = snap_waypoints
	renderer.snap_target = snap_target
	renderer.hover_erase_id = hover_erase_id
	renderer.hover_erase_span = hover_erase_span
	renderer.hovered_terminal_id = hovered_terminal_id
	renderer.show_all_flows = show_all_flows
	renderer.tool_mode = tool_mode
	renderer.target_elevation = target_elevation
	renderer.mouse_pos = mouse_pos
	renderer.is_editing = editing
	renderer.missing_pairs = _cached_missing_pairs
	renderer.queue_redraw()

	hud.set_tool_state(tool_mode, target_elevation, not undo_stack.is_empty(), not redo_stack.is_empty(), editing)
	hud.set_flows_visible(show_all_flows)
	hud.set_sim_state(sim, is_paused, sim_speed, _total_concrete(), _cached_missing_summary)


func _connect_hud() -> void:
	hud.tool_selected.connect(_on_tool_selected)
	hud.flows_toggled.connect(_on_flows_toggled)
	hud.elevation_selected.connect(_on_elevation_selected)
	hud.undo_pressed.connect(_on_undo)
	hud.redo_pressed.connect(_on_redo)
	hud.clear_pressed.connect(_on_clear)
	hud.play_toggle_pressed.connect(_on_play_toggle)
	hud.pause_toggle_pressed.connect(_on_pause_toggle)
	hud.speed_selected.connect(_on_speed_selected)
	hud.restart_sim_pressed.connect(_start_simulation)
	hud.back_to_edit_pressed.connect(_on_back_to_edit)
	hud.world_map_pressed.connect(_open_world_map)
	hud.mute_toggled.connect(_on_mute_toggled)
