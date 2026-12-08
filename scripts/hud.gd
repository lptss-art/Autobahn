class_name GameHUD
extends CanvasLayer

signal tool_selected(tool_name: String)
signal elevation_selected(elev: int)
signal undo_pressed()
signal redo_pressed()
signal clear_pressed()
signal play_toggle_pressed()
signal pause_toggle_pressed()
signal speed_selected(speed_mult: float)
signal flows_toggled(show_flows: bool)
signal restart_sim_pressed()
signal back_to_edit_pressed()
signal world_map_pressed()
signal mute_toggled()

var _title_label: Label
var _best_score_label: Label
var _concrete_label: Label
var _status_label: Label
var _btn_mute: Button
var _hint_panel: PanelContainer
var _hint_label: Label
var _hint_timer: float = 0.0

var _btn_draw: Button
var _btn_elev0: Button
var _btn_elev1: Button
var _btn_elev2: Button
var _btn_erase: Button
var _btn_flows: Button
var _btn_undo: Button
var _btn_redo: Button
var _btn_clear: Button

var _btn_play: Button
var _btn_pause: Button
var _btn_spd1: Button
var _btn_spd2: Button
var _btn_spd4: Button

var _result_overlay: CenterContainer
var _result_title: Label
var _result_subtitle: Label
var _result_stats: Label


func _ready() -> void:
	_build_ui()


func _process(delta: float) -> void:
	if _hint_timer > 0.0:
		_hint_timer -= delta
		if _hint_timer <= 0.0 and is_instance_valid(_hint_panel):
			_hint_panel.visible = false


func _build_ui() -> void:
	var root := Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	# Top bar
	var top_panel := PanelContainer.new()
	top_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	top_panel.set_anchors_preset(Control.PRESET_TOP_WIDE)
	top_panel.offset_left = 18.0
	top_panel.offset_top = 8.0
	top_panel.offset_right = -18.0
	top_panel.offset_bottom = 48.0
	top_panel.add_theme_stylebox_override("panel", _make_panel_style(Color("#FFFDF7"), Color("#2B2E35"), 10))
	root.add_child(top_panel)

	var top_box := HBoxContainer.new()
	top_box.add_theme_constant_override("separation", 14)
	top_panel.add_child(top_box)

	var btn_maps := _make_btn("🗺 Cartes", false, Color("#0284C7"))
	btn_maps.custom_minimum_size = Vector2(92.0, 28.0)
	btn_maps.pressed.connect(func(): world_map_pressed.emit())
	top_box.add_child(btn_maps)

	_title_label = Label.new()
	_title_label.text = "Autobahn — Carte 1"
	_title_label.add_theme_color_override("font_color", Color("#1E293B"))
	_title_label.add_theme_font_size_override("font_size", 15)
	top_box.add_child(_title_label)

	var spacer1 := Control.new()
	spacer1.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	top_box.add_child(spacer1)

	_best_score_label = Label.new()
	_best_score_label.text = "Record : —"
	_best_score_label.add_theme_color_override("font_color", Color("#B45309"))
	_best_score_label.add_theme_font_size_override("font_size", 14)
	top_box.add_child(_best_score_label)

	top_box.add_child(VSeparator.new())

	_concrete_label = Label.new()
	_concrete_label.text = "Béton : 0 t"
	_concrete_label.add_theme_color_override("font_color", Color("#334155"))
	_concrete_label.add_theme_font_size_override("font_size", 15)
	top_box.add_child(_concrete_label)

	var sep_top := VSeparator.new()
	top_box.add_child(sep_top)

	_status_label = Label.new()
	_status_label.text = "Dessin : Glisser = libre | Clic = point courbe | Molette = pont"
	_status_label.add_theme_color_override("font_color", Color("#0F766E"))
	_status_label.add_theme_font_size_override("font_size", 14)
	top_box.add_child(_status_label)

	top_box.add_child(VSeparator.new())

	_btn_mute = _make_btn("🔊 Son", true, Color("#475569"))
	_btn_mute.custom_minimum_size = Vector2(76.0, 28.0)
	_btn_mute.pressed.connect(func(): mute_toggled.emit())
	top_box.add_child(_btn_mute)

	# Hint toast
	_hint_panel = PanelContainer.new()
	_hint_panel.visible = false
	_hint_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hint_panel.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_hint_panel.offset_left = -260.0
	_hint_panel.offset_top = 56.0
	_hint_panel.offset_right = 260.0
	_hint_panel.offset_bottom = 90.0
	_hint_panel.add_theme_stylebox_override("panel", _make_panel_style(Color("#FEF2F2"), Color("#DC2626"), 8))
	root.add_child(_hint_panel)

	_hint_label = Label.new()
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_hint_label.add_theme_color_override("font_color", Color("#B91C1C"))
	_hint_label.add_theme_font_size_override("font_size", 14)
	_hint_panel.add_child(_hint_label)

	# Bottom toolbar
	var bot_panel := PanelContainer.new()
	bot_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	bot_panel.set_anchors_preset(Control.PRESET_BOTTOM_WIDE)
	bot_panel.offset_left = 18.0
	bot_panel.offset_top = -62.0
	bot_panel.offset_right = -18.0
	bot_panel.offset_bottom = -8.0
	bot_panel.add_theme_stylebox_override("panel", _make_panel_style(Color("#FFFDF7"), Color("#2B2E35"), 10))
	root.add_child(bot_panel)

	var bot_box := HBoxContainer.new()
	bot_box.add_theme_constant_override("separation", 8)
	bot_panel.add_child(bot_box)

	_btn_draw = _make_btn("Tracer", true)
	_btn_draw.pressed.connect(func(): tool_selected.emit("draw"))
	bot_box.add_child(_btn_draw)

	_btn_elev0 = _make_btn("Sol (1)", true, Color("#334155"))
	_btn_elev0.pressed.connect(func(): elevation_selected.emit(0))
	bot_box.add_child(_btn_elev0)

	_btn_elev1 = _make_btn("Pont 1 (2)", true, Color("#0284C7"))
	_btn_elev1.pressed.connect(func(): elevation_selected.emit(1))
	bot_box.add_child(_btn_elev1)

	_btn_elev2 = _make_btn("Pont 2 (3)", true, Color("#7C3AED"))
	_btn_elev2.pressed.connect(func(): elevation_selected.emit(2))
	bot_box.add_child(_btn_elev2)

	_btn_erase = _make_btn("Gomme (E)", true)
	_btn_erase.pressed.connect(func(): tool_selected.emit("erase"))
	bot_box.add_child(_btn_erase)

	_btn_flows = _make_btn("Flux (F)", true, Color("#0284C7"))
	_btn_flows.pressed.connect(func(): flows_toggled.emit(_btn_flows.button_pressed))
	bot_box.add_child(_btn_flows)

	bot_box.add_child(VSeparator.new())

	_btn_undo = _make_btn("Annuler", false)
	_btn_undo.pressed.connect(func(): undo_pressed.emit())
	bot_box.add_child(_btn_undo)

	_btn_redo = _make_btn("Rétablir", false)
	_btn_redo.pressed.connect(func(): redo_pressed.emit())
	bot_box.add_child(_btn_redo)

	_btn_clear = _make_btn("Tout effacer", false)
	_btn_clear.pressed.connect(func(): clear_pressed.emit())
	bot_box.add_child(_btn_clear)

	var spacer2 := Control.new()
	spacer2.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bot_box.add_child(spacer2)

	_btn_play = _make_btn("▶ Lancer", false, Color("#16A34A"))
	_btn_play.pressed.connect(func(): play_toggle_pressed.emit())
	bot_box.add_child(_btn_play)

	_btn_pause = _make_btn("⏸ Pause", true)
	_btn_pause.pressed.connect(func(): pause_toggle_pressed.emit())
	bot_box.add_child(_btn_pause)

	_btn_spd1 = _make_btn("×1", true)
	_btn_spd1.pressed.connect(func(): speed_selected.emit(1.0))
	bot_box.add_child(_btn_spd1)

	_btn_spd2 = _make_btn("×2", true)
	_btn_spd2.pressed.connect(func(): speed_selected.emit(2.0))
	bot_box.add_child(_btn_spd2)

	_btn_spd4 = _make_btn("×4", true)
	_btn_spd4.pressed.connect(func(): speed_selected.emit(4.0))
	bot_box.add_child(_btn_spd4)

	# Result modal
	_result_overlay = CenterContainer.new()
	_result_overlay.visible = false
	_result_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_result_overlay.mouse_filter = Control.MOUSE_FILTER_STOP
	root.add_child(_result_overlay)

	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(430.0, 260.0)
	card.add_theme_stylebox_override("panel", _make_panel_style(Color("#FFFDF7"), Color("#2B2E35"), 14))
	_result_overlay.add_child(card)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 12)
	card.add_child(vbox)

	_result_title = Label.new()
	_result_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_title.add_theme_font_size_override("font_size", 24)
	vbox.add_child(_result_title)

	_result_subtitle = Label.new()
	_result_subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_result_subtitle.add_theme_color_override("font_color", Color("#475569"))
	_result_subtitle.add_theme_font_size_override("font_size", 15)
	vbox.add_child(_result_subtitle)

	_result_stats = Label.new()
	_result_stats.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_result_stats.add_theme_color_override("font_color", Color("#1E293B"))
	_result_stats.add_theme_font_size_override("font_size", 16)
	vbox.add_child(_result_stats)

	var btn_row := HBoxContainer.new()
	btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
	btn_row.add_theme_constant_override("separation", 14)
	vbox.add_child(btn_row)

	var btn_edit := _make_btn("✎ Modifier le tracé", false, Color("#0284C7"))
	btn_edit.pressed.connect(func(): back_to_edit_pressed.emit())
	btn_row.add_child(btn_edit)

	var btn_retry := _make_btn("↻ Relancer", false, Color("#16A34A"))
	btn_retry.pressed.connect(func(): restart_sim_pressed.emit())
	btn_row.add_child(btn_retry)

	var btn_result_maps := _make_btn("🗺 Cartes", false, Color("#475569"))
	btn_result_maps.pressed.connect(func(): world_map_pressed.emit())
	btn_row.add_child(btn_result_maps)


func set_title(level_name: String, diff_label: String = "") -> void:
	if is_instance_valid(_title_label):
		if diff_label.is_empty():
			_title_label.text = level_name
		else:
			_title_label.text = "%s [%s]" % [level_name, diff_label]


func set_best_score(best_score: int, best_stars: int) -> void:
	if not is_instance_valid(_best_score_label):
		return
	if best_score <= 0:
		_best_score_label.text = "Record : —"
	else:
		var stars_txt := "★".repeat(best_stars)
		_best_score_label.text = "Record : %d %s" % [best_score, stars_txt]


func set_tool_state(tool_name: String, elev: int, can_undo: bool, can_redo: bool, editing: bool) -> void:
	_btn_draw.set_pressed_no_signal(tool_name == "draw")
	_btn_erase.set_pressed_no_signal(tool_name == "erase")
	_btn_elev0.set_pressed_no_signal(elev == 0)
	_btn_elev1.set_pressed_no_signal(elev == 1)
	_btn_elev2.set_pressed_no_signal(elev == 2)

	_btn_draw.disabled = not editing
	_btn_erase.disabled = not editing
	_btn_flows.disabled = not editing
	_btn_elev0.disabled = not editing
	_btn_elev1.disabled = not editing
	_btn_elev2.disabled = not editing
	_btn_undo.disabled = (not editing) or (not can_undo)
	_btn_redo.disabled = (not editing) or (not can_redo)
	_btn_clear.disabled = not editing


func set_flows_visible(show_flows: bool) -> void:
	if is_instance_valid(_btn_flows):
		_btn_flows.set_pressed_no_signal(show_flows)


func set_muted(is_muted: bool) -> void:
	if is_instance_valid(_btn_mute):
		_btn_mute.text = "🔇 Muet" if is_muted else "🔊 Son"
		_btn_mute.set_pressed_no_signal(is_muted)


func set_sim_state(sim: TrafficSim, is_paused: bool, speed_mult: float, concrete_tons: float, missing_summary: String = "") -> void:
	_concrete_label.text = "Béton : %.0f t" % concrete_tons

	var editing := (sim.state == TrafficSim.State.IDLE)
	_btn_play.text = "▶ Lancer" if editing else "✎ Éditer"
	_btn_pause.disabled = editing
	_btn_pause.set_pressed_no_signal(is_paused and not editing)
	_btn_spd1.set_pressed_no_signal(is_equal_approx(speed_mult, 1.0))
	_btn_spd2.set_pressed_no_signal(is_equal_approx(speed_mult, 2.0))
	_btn_spd4.set_pressed_no_signal(is_equal_approx(speed_mult, 4.0))

	if editing:
		if not missing_summary.is_empty():
			_status_label.text = "⚠ Non relié : %s" % missing_summary
			_status_label.add_theme_color_override("font_color", Color("#B45309"))
		elif concrete_tons > 0.1:
			_status_label.text = "✓ Tous les flux reliés — Prêt à lancer"
			_status_label.add_theme_color_override("font_color", Color("#15803D"))
		else:
			_status_label.text = "Glisser = libre | Clic = point | Molette = pont"
			_status_label.add_theme_color_override("font_color", Color("#0F766E"))
	elif sim.state == TrafficSim.State.RUNNING:
		var dur := sim.level.sim_duration if sim.level != null else 22.0
		_status_label.text = "Trafic : %.1f/%.0fs | %d voitures | %.0f km/h" % [
			sim.sim_time, dur, sim.cars_delivered, sim.get_live_avg_speed_kmh()
		]
		_status_label.add_theme_color_override("font_color", Color("#1D4ED8"))
	elif sim.state == TrafficSim.State.JAMMED:
		if sim.fail_kind == "unconnected":
			_status_label.text = "Connexions manquantes !"
			_status_label.add_theme_color_override("font_color", Color("#D97706"))
		else:
			_status_label.text = "Bouchon ! (Jammed!)"
			_status_label.add_theme_color_override("font_color", Color("#DC2626"))
	elif sim.state == TrafficSim.State.COMPLETED:
		_status_label.text = "Échangeur validé — Score %d" % sim.get_score_int()
		_status_label.add_theme_color_override("font_color", Color("#15803D"))


func show_hint(msg: String) -> void:
	if msg.is_empty():
		return
	_hint_label.text = msg
	_hint_panel.visible = true
	_hint_timer = 3.2


func show_result(sim: TrafficSim, concrete_tons: float, best_score: int = 0, is_new_record: bool = false) -> void:
	_result_overlay.visible = true
	if sim.state == TrafficSim.State.JAMMED:
		if sim.fail_kind == "unconnected":
			_result_title.text = "Connexions manquantes !"
			_result_title.add_theme_color_override("font_color", Color("#D97706"))
			_result_subtitle.text = sim.fail_reason + "\n(Voir les flèches pointillées sur la carte)"
		else:
			_result_title.text = "Bouchon ! (Jammed!)"
			_result_title.add_theme_color_override("font_color", Color("#DC2626"))
			_result_subtitle.text = sim.fail_reason + "\n(Zone indiquée en rouge sur la carte)"
		_result_stats.text = "Voitures arrivées : %d\nBéton utilisé : %.0f t" % [sim.cars_delivered, concrete_tons]
	else:
		var stars := sim.get_star_rating()
		var score_val := sim.get_score_int()
		var star_str := "★".repeat(stars) + "☆".repeat(3 - stars)
		_result_title.text = "Échangeur validé !  " + star_str
		_result_title.add_theme_color_override("font_color", Color("#15803D"))
		_result_subtitle.text = "★ Nouveau record sur cette carte !" if is_new_record else "Le trafic s'est écoulé sans blocage."
		var record_line := "Record carte : %d" % maxi(best_score, score_val)
		_result_stats.text = "Score : %d\n%s\nVitesse moyenne : %.0f km/h\nVoitures arrivées : %d  |  Béton : %.0f t" % [
			score_val, record_line, sim.avg_speed_kmh, sim.cars_delivered, concrete_tons
		]


func hide_result() -> void:
	_result_overlay.visible = false


func _make_btn(label: String, toggle: bool, accent: Color = Color("#334155")) -> Button:
	var b := Button.new()
	b.text = label
	b.toggle_mode = toggle
	b.focus_mode = Control.FOCUS_NONE
	b.custom_minimum_size = Vector2(72.0, 34.0)
	b.add_theme_font_size_override("font_size", 13)
	b.add_theme_stylebox_override("normal", _make_panel_style(Color("#F1EDE2"), Color("#475569"), 7))
	b.add_theme_stylebox_override("hover", _make_panel_style(Color("#E5DFD0"), Color("#1E293B"), 7))
	b.add_theme_stylebox_override("pressed", _make_panel_style(accent, Color("#0F172A"), 7))
	b.add_theme_color_override("font_color", Color("#1E293B"))
	b.add_theme_color_override("font_pressed_color", Color.WHITE)
	b.add_theme_color_override("font_hover_color", Color("#0F172A"))
	return b


func _make_panel_style(bg: Color, border: Color, radius: int) -> StyleBoxFlat:
	var st := StyleBoxFlat.new()
	st.bg_color = bg
	st.border_color = border
	st.set_border_width_all(2)
	st.set_corner_radius_all(radius)
	st.content_margin_left = 10.0
	st.content_margin_right = 10.0
	st.content_margin_top = 4.0
	st.content_margin_bottom = 4.0
	return st
