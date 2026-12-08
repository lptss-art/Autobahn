class_name LevelData
extends RefCounted

const WORLD_COLS := 5
const WORLD_ROWS := 4

var map_id: String = "map_01"
var map_index: int = 1
var grid_pos: Vector2i = Vector2i(0, 0)
var subtitle: String = "Le Village & La Rivière"

var difficulty: int = 2 # 1=Calme, 2=Modere, 3=Difficile, 4=Heure de pointe
var archetype_hint: String = "Échangeur classique"

var level_name: String = "Niveau 1 — Le Village & La Rivière"
var zone_complexity: float = 120.0
var play_rect: Rect2 = Rect2(36.0, 56.0, 1208.0, 588.0)
var terminals: Array[Dictionary] = []
var solid_obstacles: Array[Dictionary] = []
var rivers: Array[Dictionary] = []
var sim_duration: float = 22.0
var colors: Dictionary = {}


static func create_level_1() -> LevelData:
	var lvl := LevelData.new()
	lvl.map_id = "map_01"
	lvl.map_index = 1
	lvl.grid_pos = Vector2i(0, 0)
	lvl.subtitle = "Le Village & La Rivière"
	lvl.difficulty = 2
	lvl.archetype_hint = "Échangeur classique"
	lvl.level_name = "Carte 1 — Le Village & La Rivière"
	lvl.zone_complexity = 120.0
	lvl.play_rect = Rect2(36.0, 56.0, 1208.0, 588.0)
	lvl.sim_duration = 22.0

	lvl.colors = {
		"red": Color("#E04F4F"),
		"blue": Color("#3B82F6"),
		"green": Color("#2EA866"),
		"orange": Color("#F59E0B"),
		"purple": Color("#8B5CF6"),
		"teal": Color("#0D9488"),
		"pink": Color("#EC4899"),
		"house": Color("#D97757"),
	}

	lvl.terminals = [
		{
			"id": "north_in",
			"kind": "border",
			"type": "in",
			"color_id": "red",
			"label": "N",
			"spawn_interval": 0.62,
			"spawn_offset": 0.05,
			"flows": {"green": 0.65, "blue": 0.35},
			"points": PackedVector2Array([Vector2(612.0, 56.0), Vector2(612.0, 132.0)]),
		},
		{
			"id": "north_out",
			"type": "out",
			"color_id": "red",
			"label": "N",
			"points": PackedVector2Array([Vector2(668.0, 132.0), Vector2(668.0, 56.0)]),
		},
		{
			"id": "east_in",
			"type": "in",
			"color_id": "blue",
			"label": "E",
			"spawn_interval": 0.78,
			"spawn_offset": 0.22,
			"flows": {"orange": 0.70, "red": 0.30},
			"points": PackedVector2Array([Vector2(1244.0, 328.0), Vector2(1168.0, 328.0)]),
		},
		{
			"id": "east_out",
			"type": "out",
			"color_id": "blue",
			"label": "E",
			"points": PackedVector2Array([Vector2(1168.0, 384.0), Vector2(1244.0, 384.0)]),
		},
		{
			"id": "south_in",
			"type": "in",
			"color_id": "green",
			"label": "S",
			"spawn_interval": 0.68,
			"spawn_offset": 0.38,
			"flows": {"red": 0.60, "orange": 0.40},
			"points": PackedVector2Array([Vector2(668.0, 644.0), Vector2(668.0, 568.0)]),
		},
		{
			"id": "south_out",
			"type": "out",
			"color_id": "green",
			"label": "S",
			"points": PackedVector2Array([Vector2(612.0, 568.0), Vector2(612.0, 644.0)]),
		},
		{
			"id": "west_in",
			"type": "in",
			"color_id": "orange",
			"label": "O",
			"spawn_interval": 0.88,
			"spawn_offset": 0.55,
			"flows": {"blue": 0.55, "green": 0.45},
			"points": PackedVector2Array([Vector2(36.0, 384.0), Vector2(112.0, 384.0)]),
		},
		{
			"id": "west_out",
			"type": "out",
			"color_id": "orange",
			"label": "O",
			"points": PackedVector2Array([Vector2(112.0, 328.0), Vector2(36.0, 328.0)]),
		},
	]

	lvl.solid_obstacles = [
		{
			"kind": "solid",
			"name": "Petit Village",
			"center": Vector2(410.0, 245.0),
			"radius": 58.0,
		},
	]

	lvl.rivers = [
		{
			"kind": "water",
			"name": "Rivière",
			"points": PackedVector2Array([
				Vector2(875.0, 40.0),
				Vector2(905.0, 190.0),
				Vector2(865.0, 360.0),
				Vector2(915.0, 520.0),
				Vector2(885.0, 680.0),
			]),
			"half_width": 28.0,
		},
	]

	return lvl


static func create_world_maps() -> Array[LevelData]:
	# Shared horizontal corridor seams (5 rows x 5 cols): x_center along North border of (c, r) / South of (c, r-1)
	var h_seams := [
		[640.0, 0.0, 640.0, 890.0, 390.0],
		[640.0, 640.0, 640.0, 390.0, 640.0],
		[640.0, 390.0, 390.0, 640.0, 890.0],
		[390.0, 890.0, 390.0, 640.0, 890.0],
		[0.0, 890.0, 640.0, 390.0, 0.0],
	]
	# Shared vertical corridor seams (4 rows x 6 cols): y_center along West border of (c, r) / East of (c-1, r)
	var v_seams := [
		[356.0, 356.0, 356.0, 240.0, 356.0, 0.0],
		[356.0, 240.0, 356.0, 472.0, 472.0, 0.0],
		[0.0, 356.0, 356.0, 472.0, 356.0, 0.0],
		[356.0, 356.0, 356.0, 472.0, 240.0, 356.0],
	]

	var subtitles := [
		"Le Village & La Rivière", "La Trompette du Bocage", "Le Quartier des Lilas", "La Zone Industrielle", "Le Cap du Levant",
		"L'Échangeur en Diamant", "Le Pont en Diagonale", "La Cité Jardin", "Le Demi-Trèfle", "La Vallée des Usines",
		"Le Giratoire des Collines", "La Collectrice du Bac", "L'Échangeur en Trèfle", "Le Nœud de Bois", "La Corniche aux Bureaux",
		"Le Lotissement Ouest", "L'Estuaire & Le Port", "Le Double Viaduc", "La Grande Confluence", "L'Échangeur Turbine Final",
	]

	var difficulties := [
		2, 1, 2, 3, 1,
		2, 3, 2, 3, 2,
		1, 3, 4, 2, 3,
		1, 4, 3, 4, 4,
	]

	var archetypes := [
		"Échangeur classique", "Trompette (3 axes)", "Quartier résidentiel", "Usine & Poids lourds", "Sortie locale",
		"Diamant urbain", "Pont biais sur rivière", "Périphérique & Maisons", "Parclo (Demi-trèfle)", "Vallée industrielle",
		"Giratoire tranquille", "Voie collectrice", "Trèfle haute densité", "Nœud libre", "Corniche bidirectionnelle",
		"Lotissement & Bureau", "Port & Double pont", "Viaducs croisés", "Confluence fluviale", "Turbine multi-flux",
	]

	var complexities := [
		120.0, 112.0, 130.0, 140.0, 114.0,
		132.0, 142.0, 134.0, 146.0, 136.0,
		114.0, 144.0, 152.0, 130.0, 140.0,
		120.0, 156.0, 146.0, 160.0, 165.0,
	]

	# Spawn interval per difficulty tier: Calme / Modéré / Difficile / Heure de pointe
	var tier_intervals := {
		1: 1.24,
		2: 0.88,
		3: 0.64,
		4: 0.50,
	}

	var out_maps: Array[LevelData] = []
	for r in range(WORLD_ROWS):
		for c in range(WORLD_COLS):
			var idx := r * WORLD_COLS + c + 1
			if idx == 1:
				out_maps.append(create_level_1())
				continue

			var lvl := LevelData.new()
			lvl.map_id = "map_%02d" % idx
			lvl.map_index = idx
			lvl.grid_pos = Vector2i(c, r)
			lvl.subtitle = subtitles[idx - 1]
			lvl.difficulty = int(difficulties[idx - 1])
			lvl.archetype_hint = archetypes[idx - 1]
			lvl.level_name = "Carte %d — %s" % [idx, lvl.subtitle]
			lvl.zone_complexity = complexities[idx - 1]
			lvl.play_rect = Rect2(36.0, 56.0, 1208.0, 588.0)
			lvl.sim_duration = 22.0
			lvl.colors = {
				"red": Color("#E04F4F"),
				"blue": Color("#3B82F6"),
				"green": Color("#2EA866"),
				"orange": Color("#F59E0B"),
				"purple": Color("#8B5CF6"),
				"teal": Color("#0D9488"),
				"pink": Color("#EC4899"),
				"house": Color("#D97757"),
			}

			var nx := float(h_seams[r][c])
			var sx := float(h_seams[r + 1][c])
			var wy := float(v_seams[r][c])
			var ey := float(v_seams[r][c + 1])

			var active_sides: Array[String] = []
			if nx > 0.0:
				active_sides.append("north")
			if ey > 0.0:
				active_sides.append("east")
			if sx > 0.0:
				active_sides.append("south")
			if wy > 0.0:
				active_sides.append("west")

			var side_color := {"north": "red", "east": "blue", "south": "green", "west": "orange"}
			var border_colors: Array[String] = []
			for sname in active_sides:
				border_colors.append(side_color[sname])

			# Map-14 compatibility check: keep map_14 purely border-driven at its original pace
			var base_interval := float(tier_intervals.get(lvl.difficulty, 0.85))
			if idx == 14:
				base_interval = 0.72

			if nx > 0.0:
				var f_n := _build_asymmetric_flows("red", border_colors, idx * 3 + 1)
				lvl.terminals.append({
					"id": "north_in", "kind": "border", "type": "in", "color_id": "red", "label": "N",
					"spawn_interval": base_interval, "spawn_offset": 0.08, "flows": f_n,
					"points": PackedVector2Array([Vector2(nx - 28.0, 56.0), Vector2(nx - 28.0, 132.0)]),
				})
				lvl.terminals.append({
					"id": "north_out", "kind": "border", "type": "out", "color_id": "red", "label": "N",
					"points": PackedVector2Array([Vector2(nx + 28.0, 132.0), Vector2(nx + 28.0, 56.0)]),
				})

			if ey > 0.0:
				var f_e := _build_asymmetric_flows("blue", border_colors, idx * 3 + 2)
				lvl.terminals.append({
					"id": "east_in", "kind": "border", "type": "in", "color_id": "blue", "label": "E",
					"spawn_interval": base_interval + 0.08, "spawn_offset": 0.24, "flows": f_e,
					"points": PackedVector2Array([Vector2(1244.0, ey - 28.0), Vector2(1168.0, ey - 28.0)]),
				})
				lvl.terminals.append({
					"id": "east_out", "kind": "border", "type": "out", "color_id": "blue", "label": "E",
					"points": PackedVector2Array([Vector2(1168.0, ey + 28.0), Vector2(1244.0, ey + 28.0)]),
				})

			if sx > 0.0:
				var f_s := _build_asymmetric_flows("green", border_colors, idx * 3 + 3)
				lvl.terminals.append({
					"id": "south_in", "kind": "border", "type": "in", "color_id": "green", "label": "S",
					"spawn_interval": base_interval + 0.04, "spawn_offset": 0.40, "flows": f_s,
					"points": PackedVector2Array([Vector2(sx + 28.0, 644.0), Vector2(sx + 28.0, 568.0)]),
				})
				lvl.terminals.append({
					"id": "south_out", "kind": "border", "type": "out", "color_id": "green", "label": "S",
					"points": PackedVector2Array([Vector2(sx - 28.0, 568.0), Vector2(sx - 28.0, 644.0)]),
				})

			if wy > 0.0:
				var f_w := _build_asymmetric_flows("orange", border_colors, idx * 3 + 4)
				lvl.terminals.append({
					"id": "west_in", "kind": "border", "type": "in", "color_id": "orange", "label": "O",
					"spawn_interval": base_interval + 0.12, "spawn_offset": 0.56, "flows": f_w,
					"points": PackedVector2Array([Vector2(36.0, wy + 28.0), Vector2(112.0, wy + 28.0)]),
				})
				lvl.terminals.append({
					"id": "west_out", "kind": "border", "type": "out", "color_id": "orange", "label": "O",
					"points": PackedVector2Array([Vector2(112.0, wy - 28.0), Vector2(36.0, wy - 28.0)]),
				})

			lvl.rivers = _build_rivers_for_tile(c, r)
			var interior_obs := _populate_interior_pois(lvl, idx, base_interval, border_colors)
			lvl.solid_obstacles = _build_obstacles_for_tile(c, r, lvl.rivers, lvl.terminals)
			for io in interior_obs:
				lvl.solid_obstacles.append(io)
			out_maps.append(lvl)

	return out_maps


static func _populate_interior_pois(
	lvl: LevelData,
	idx: int,
	base_interval: float,
	border_colors: Array[String]
) -> Array[Dictionary]:
	var b_obs: Array[Dictionary] = []
	var b_colors := border_colors
	match idx:
		2:
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(465.0, 215.0), Vector2(0.0, 1.0), base_interval + 0.25, 0.35, {"blue": 0.55, "green": 0.45})
		3:
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(365.0, 200.0), Vector2(1.0, 0.0), base_interval + 0.20, 0.20, {"green": 0.60, "blue": 0.40})
			_add_house_poi(lvl, b_obs, "m2", "M2", Vector2(905.0, 465.0), Vector2(-1.0, 0.0), base_interval + 0.25, 0.55, {"red": 0.50, "orange": 0.50})
		4:
			_add_office_poi(lvl, b_obs, "u1", "U1", "purple", Vector2(930.0, 230.0), Vector2(-1.0, 0.3).normalized(), true, base_interval + 0.22, {"green": 0.55, "orange": 0.45})
			_inject_flow_target(lvl, ["north_in", "west_in"], "purple", 0.30)
		5:
			_add_office_poi(lvl, b_obs, "b1", "B1", "teal", Vector2(780.0, 440.0), Vector2(-0.8, -0.5).normalized(), false, 1.0, {})
			_inject_flow_target(lvl, ["north_in", "west_in"], "teal", 0.35)
		6:
			_add_office_poi(lvl, b_obs, "b1", "B1", "purple", Vector2(440.0, 455.0), Vector2(1.0, 0.0), false, 1.0, {})
			_inject_flow_target(lvl, ["north_in", "south_in", "east_in"], "purple", 0.28)
		7:
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(960.0, 195.0), Vector2(-0.7, 0.7).normalized(), base_interval + 0.18, 0.30, {"orange": 0.55, "green": 0.45})
		8:
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(345.0, 200.0), Vector2(0.8, 0.6).normalized(), base_interval + 0.20, 0.15, {"blue": 0.50, "green": 0.50})
			_add_house_poi(lvl, b_obs, "m2", "M2", Vector2(945.0, 210.0), Vector2(-0.8, 0.5).normalized(), base_interval + 0.22, 0.45, {"orange": 0.60, "red": 0.40})
			_add_house_poi(lvl, b_obs, "m3", "M3", Vector2(990.0, 470.0), Vector2(-1.0, 0.0), base_interval + 0.28, 0.70, {"red": 0.55, "orange": 0.45})
		9:
			_add_office_poi(lvl, b_obs, "b1", "B1", "purple", Vector2(945.0, 445.0), Vector2(-0.8, -0.4).normalized(), false, 1.0, {})
			_add_office_poi(lvl, b_obs, "b2", "B2", "teal", Vector2(325.0, 210.0), Vector2(0.8, 0.5).normalized(), false, 1.0, {})
			_inject_flow_target(lvl, ["north_in", "west_in"], "purple", 0.30)
			_inject_flow_target(lvl, ["east_in", "south_in"], "teal", 0.30)
		10:
			_add_office_poi(lvl, b_obs, "u1", "U1", "purple", Vector2(885.0, 240.0), Vector2(-0.8, 0.5).normalized(), true, base_interval + 0.25, {"red": 0.50, "orange": 0.50})
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(300.0, 215.0), Vector2(0.8, 0.6).normalized(), base_interval + 0.25, 0.30, {"purple": 0.60, "green": 0.40})
			_inject_flow_target(lvl, ["south_in", "west_in"], "purple", 0.30)
		11:
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(320.0, 220.0), Vector2(1.0, 0.3).normalized(), base_interval + 0.20, 0.25, {"blue": 0.55, "green": 0.45})
			_add_house_poi(lvl, b_obs, "m2", "M2", Vector2(880.0, 225.0), Vector2(-0.8, 0.6).normalized(), base_interval + 0.25, 0.65, {"red": 0.60, "green": 0.40})
		12:
			_add_office_poi(lvl, b_obs, "b1", "B1", "teal", Vector2(970.0, 220.0), Vector2(-0.7, 0.7).normalized(), false, 1.0, {})
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(280.0, 495.0), Vector2(1.0, -0.3).normalized(), base_interval + 0.15, 0.40, {"teal": 0.65, "red": 0.35})
			_inject_flow_target(lvl, ["north_in", "west_in", "south_in"], "teal", 0.28)
		15:
			_add_office_poi(lvl, b_obs, "b1", "B1", "purple", Vector2(915.0, 235.0), Vector2(-1.0, 0.2).normalized(), true, base_interval + 0.20, {"orange": 0.50, "green": 0.50})
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(250.0, 215.0), Vector2(0.8, 0.5).normalized(), base_interval + 0.22, 0.45, {"purple": 0.55, "red": 0.45})
			_inject_flow_target(lvl, ["north_in", "south_in"], "purple", 0.30)
		16:
			_add_office_poi(lvl, b_obs, "b1", "B1", "teal", Vector2(945.0, 225.0), Vector2(-0.8, 0.6).normalized(), false, 1.0, {})
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(260.0, 195.0), Vector2(0.8, 0.5).normalized(), base_interval + 0.15, 0.15, {"teal": 0.60, "blue": 0.40})
			_add_house_poi(lvl, b_obs, "m2", "M2", Vector2(315.0, 495.0), Vector2(0.9, -0.4).normalized(), base_interval + 0.20, 0.50, {"teal": 0.55, "red": 0.45})
			_add_house_poi(lvl, b_obs, "m3", "M3", Vector2(915.0, 490.0), Vector2(-0.7, -0.6).normalized(), base_interval + 0.25, 0.75, {"orange": 0.55, "red": 0.45})
			_inject_flow_target(lvl, ["west_in", "east_in"], "teal", 0.28)
		17:
			_add_office_poi(lvl, b_obs, "p1", "P1", "pink", Vector2(945.0, 485.0), Vector2(-0.8, -0.5).normalized(), true, base_interval + 0.14, {"red": 0.50, "orange": 0.50})
			_inject_flow_target(lvl, ["west_in", "north_in", "south_in"], "pink", 0.30)
		18:
			_add_office_poi(lvl, b_obs, "b1", "B1", "purple", Vector2(335.0, 210.0), Vector2(0.8, 0.6).normalized(), false, 1.0, {})
			_add_office_poi(lvl, b_obs, "b2", "B2", "teal", Vector2(955.0, 490.0), Vector2(-0.9, -0.4).normalized(), false, 1.0, {})
			_inject_flow_target(lvl, ["east_in", "south_in"], "purple", 0.30)
			_inject_flow_target(lvl, ["north_in", "west_in"], "teal", 0.30)
		19:
			_add_office_poi(lvl, b_obs, "p1", "P1", "pink", Vector2(455.0, 210.0), Vector2(0.8, 0.5).normalized(), true, base_interval + 0.16, {"blue": 0.50, "green": 0.50})
			_inject_flow_target(lvl, ["east_in", "south_in", "west_in"], "pink", 0.26)
		20:
			_add_office_poi(lvl, b_obs, "b1", "B1", "purple", Vector2(960.0, 195.0), Vector2(-0.8, 0.6).normalized(), false, 1.0, {})
			_add_office_poi(lvl, b_obs, "b2", "B2", "teal", Vector2(940.0, 495.0), Vector2(-0.8, -0.6).normalized(), false, 1.0, {})
			_add_house_poi(lvl, b_obs, "m1", "M1", Vector2(495.0, 490.0), Vector2(0.7, -0.7).normalized(), base_interval + 0.12, 0.20, {"purple": 0.55, "blue": 0.45})
			_add_house_poi(lvl, b_obs, "m2", "M2", Vector2(545.0, 200.0), Vector2(0.4, 0.9).normalized(), base_interval + 0.16, 0.55, {"teal": 0.55, "orange": 0.45})
			_inject_flow_target(lvl, ["north_in", "west_in"], "purple", 0.26)
			_inject_flow_target(lvl, ["east_in", "north_in"], "teal", 0.26)
	var _unused := b_colors.size()
	return b_obs


static func _add_house_poi(
	lvl: LevelData,
	obs_out: Array[Dictionary],
	id_prefix: String,
	label: String,
	building_pos: Vector2,
	exit_dir: Vector2,
	spawn_interval: float,
	spawn_offset: float,
	flows: Dictionary
) -> void:
	var dir := exit_dir.normalized()
	lvl.terminals.append({
		"id": "%s_in" % id_prefix,
		"kind": "house",
		"type": "in",
		"color_id": "house",
		"label": label,
		"building_pos": building_pos,
		"building_dir": dir,
		"spawn_interval": spawn_interval,
		"spawn_offset": spawn_offset,
		"flows": flows,
		"points": PackedVector2Array([building_pos + dir * 32.0, building_pos + dir * 72.0]),
	})
	obs_out.append({
		"kind": "building",
		"name": label,
		"center": building_pos,
		"radius": 18.0,
	})


static func _add_office_poi(
	lvl: LevelData,
	obs_out: Array[Dictionary],
	id_prefix: String,
	label: String,
	color_id: String,
	building_pos: Vector2,
	entry_dir: Vector2,
	bidirectional: bool,
	out_interval: float,
	out_flows: Dictionary
) -> void:
	var dir := entry_dir.normalized()
	var perp := Vector2(-dir.y, dir.x)
	var out_off := -perp * 22.0 if bidirectional else Vector2.ZERO
	lvl.terminals.append({
		"id": "%s_out" % id_prefix,
		"kind": "office",
		"type": "out",
		"color_id": color_id,
		"label": label,
		"building_pos": building_pos,
		"building_dir": dir,
		"points": PackedVector2Array([building_pos + out_off + dir * 72.0, building_pos + out_off + dir * 32.0]),
	})
	if bidirectional and not out_flows.is_empty():
		var in_off := perp * 22.0
		lvl.terminals.append({
			"id": "%s_in" % id_prefix,
			"kind": "office",
			"type": "in",
			"color_id": color_id,
			"label": label,
			"building_pos": building_pos,
			"building_dir": dir,
			"spawn_interval": out_interval,
			"spawn_offset": 0.35,
			"flows": out_flows,
			"points": PackedVector2Array([building_pos + in_off + dir * 32.0, building_pos + in_off + dir * 72.0]),
		})
	obs_out.append({
		"kind": "building",
		"name": label,
		"center": building_pos,
		"radius": 20.0,
	})


static func _inject_flow_target(lvl: LevelData, term_ids: Array[String], target_color: String, share: float) -> void:
	for term in lvl.terminals:
		if str(term["type"]) != "in":
			continue
		if not term_ids.has(str(term["id"])):
			continue
		var flows: Dictionary = term.get("flows", {})
		var scale := 1.0 - share
		for k in flows.keys():
			flows[k] = float(flows[k]) * scale
		flows[target_color] = float(flows.get(target_color, 0.0)) + share
		term["flows"] = flows


static func _build_asymmetric_flows(src_color: String, active_colors: Array[String], seed_idx: int) -> Dictionary:
	var targets: Array[String] = []
	for col in active_colors:
		if col != src_color:
			targets.append(col)
	if targets.is_empty():
		return {}
	var rot := seed_idx % targets.size()
	var primary := targets[rot]
	var secondary := targets[(rot + 1) % targets.size()]
	if targets.size() >= 3 and (seed_idx % 4 == 0):
		var third := targets[(rot + 2) % targets.size()]
		return {primary: 0.50, secondary: 0.30, third: 0.20}
	if primary == secondary:
		return {primary: 1.0}
	return {primary: 0.65, secondary: 0.35}


static func _build_rivers_for_tile(c: int, r: int) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	# Continuous River A: (0,0) -> (0,1) -> (1,1) -> (1,2) -> (1,3)
	if c == 0 and r == 1:
		out.append({"kind": "water", "name": "Rivière", "half_width": 28.0, "points": PackedVector2Array([
			Vector2(885.0, 40.0), Vector2(1010.0, 175.0), Vector2(1135.0, 340.0), Vector2(1260.0, 490.0),
		])})
	elif c == 1 and r == 1:
		out.append({"kind": "water", "name": "Rivière", "half_width": 30.0, "points": PackedVector2Array([
			Vector2(20.0, 490.0), Vector2(210.0, 465.0), Vector2(560.0, 455.0), Vector2(760.0, 680.0),
		])})
	elif c == 1 and r == 2:
		out.append({"kind": "water", "name": "Rivière", "half_width": 32.0, "points": PackedVector2Array([
			Vector2(760.0, 40.0), Vector2(680.0, 260.0), Vector2(585.0, 480.0), Vector2(520.0, 680.0),
		])})
	elif c == 1 and r == 3:
		out.append({"kind": "water", "name": "Estuaire", "half_width": 34.0, "points": PackedVector2Array([
			Vector2(520.0, 40.0), Vector2(485.0, 230.0), Vector2(550.0, 460.0), Vector2(540.0, 680.0),
		])})

	# Continuous River B: (3,0) -> (3,1) -> (4,1) -> (4,2) -> (4,3) -> (3,3)
	if c == 3 and r == 0:
		out.append({"kind": "water", "name": "Rivière Est", "half_width": 26.0, "points": PackedVector2Array([
			Vector2(520.0, 40.0), Vector2(575.0, 220.0), Vector2(685.0, 440.0), Vector2(740.0, 680.0),
		])})
	elif c == 3 and r == 1:
		out.append({"kind": "water", "name": "Rivière Est", "half_width": 28.0, "points": PackedVector2Array([
			Vector2(740.0, 40.0), Vector2(910.0, 155.0), Vector2(1095.0, 200.0), Vector2(1260.0, 240.0),
		])})
	elif c == 4 and r == 1:
		out.append({"kind": "water", "name": "Rivière Est", "half_width": 28.0, "points": PackedVector2Array([
			Vector2(20.0, 240.0), Vector2(265.0, 340.0), Vector2(410.0, 505.0), Vector2(480.0, 680.0),
		])})
	elif c == 4 and r == 2:
		out.append({"kind": "water", "name": "Rivière Est", "half_width": 30.0, "points": PackedVector2Array([
			Vector2(480.0, 40.0), Vector2(500.0, 240.0), Vector2(455.0, 465.0), Vector2(430.0, 680.0),
		])})
	elif c == 4 and r == 3:
		out.append({"kind": "water", "name": "Rivière Est", "half_width": 30.0, "points": PackedVector2Array([
			Vector2(430.0, 40.0), Vector2(320.0, 250.0), Vector2(190.0, 390.0), Vector2(20.0, 470.0),
		])})
	elif c == 3 and r == 3:
		out.append({"kind": "water", "name": "Rivière Est", "half_width": 32.0, "points": PackedVector2Array([
			Vector2(1260.0, 470.0), Vector2(1010.0, 520.0), Vector2(830.0, 585.0), Vector2(780.0, 680.0),
		])})

	# Continuous Canal C: (2,1) spring -> (2,2) -> (2,3) -> (3,3) confluence
	if c == 2 and r == 1:
		out.append({"kind": "water", "name": "Canal", "half_width": 24.0, "points": PackedVector2Array([
			Vector2(760.0, 330.0), Vector2(775.0, 505.0), Vector2(760.0, 680.0),
		])})
	elif c == 2 and r == 2:
		out.append({"kind": "water", "name": "Canal", "half_width": 24.0, "points": PackedVector2Array([
			Vector2(760.0, 40.0), Vector2(790.0, 260.0), Vector2(740.0, 480.0), Vector2(760.0, 680.0),
		])})
	elif c == 2 and r == 3:
		out.append({"kind": "water", "name": "Canal", "half_width": 26.0, "points": PackedVector2Array([
			Vector2(760.0, 40.0), Vector2(930.0, 145.0), Vector2(1110.0, 205.0), Vector2(1260.0, 240.0),
		])})
	elif c == 3 and r == 3:
		out.append({"kind": "water", "name": "Canal", "half_width": 26.0, "points": PackedVector2Array([
			Vector2(20.0, 240.0), Vector2(360.0, 310.0), Vector2(650.0, 425.0), Vector2(780.0, 530.0), Vector2(780.0, 680.0),
		])})

	return out


static func _build_obstacles_for_tile(c: int, r: int, tile_rivers: Array[Dictionary], tile_terminals: Array[Dictionary] = []) -> Array[Dictionary]:
	var specs := {
		"1,0": [[Vector2(450.0, 265.0), 54.0], [Vector2(835.0, 410.0), 48.0]],
		"2,0": [[Vector2(430.0, 455.0), 52.0], [Vector2(860.0, 245.0), 50.0]],
		"3,0": [[Vector2(300.0, 425.0), 48.0], [Vector2(980.0, 360.0), 52.0]],
		"4,0": [[Vector2(820.0, 270.0), 56.0], [Vector2(455.0, 430.0), 46.0]],
		"0,1": [[Vector2(375.0, 260.0), 54.0], [Vector2(620.0, 430.0), 44.0]],
		"1,1": [[Vector2(440.0, 250.0), 52.0], [Vector2(870.0, 255.0), 48.0]],
		"2,1": [[Vector2(420.0, 260.0), 50.0], [Vector2(450.0, 465.0), 44.0]],
		"3,1": [[Vector2(370.0, 285.0), 52.0], [Vector2(835.0, 435.0), 48.0]],
		"4,1": [[Vector2(845.0, 245.0), 56.0], [Vector2(810.0, 455.0), 46.0]],
		"0,2": [[Vector2(390.0, 250.0), 55.0], [Vector2(845.0, 445.0), 50.0]],
		"1,2": [[Vector2(335.0, 260.0), 48.0], [Vector2(940.0, 420.0), 50.0]],
		"2,2": [[Vector2(415.0, 455.0), 50.0], [Vector2(1010.0, 255.0), 46.0]],
		"3,2": [[Vector2(400.0, 255.0), 50.0], [Vector2(870.0, 445.0), 52.0]],
		"4,2": [[Vector2(860.0, 260.0), 54.0], [Vector2(845.0, 455.0), 46.0]],
		"0,3": [[Vector2(455.0, 255.0), 52.0], [Vector2(780.0, 445.0), 50.0]],
		"1,3": [[Vector2(275.0, 445.0), 46.0], [Vector2(890.0, 265.0), 54.0]],
		"2,3": [[Vector2(435.0, 255.0), 50.0], [Vector2(500.0, 465.0), 46.0]],
		"3,3": [[Vector2(290.0, 445.0), 46.0], [Vector2(980.0, 245.0), 50.0]],
		"4,3": [[Vector2(780.0, 255.0), 54.0], [Vector2(565.0, 455.0), 48.0]],
	}
	var key := "%d,%d" % [c, r]
	var list: Array = specs.get(key, [[Vector2(420.0, 260.0), 50.0]])
	var out: Array[Dictionary] = []
	for idx in range(list.size()):
		var entry: Array = list[idx]
		var center: Vector2 = entry[0]
		var rad := float(entry[1])
		# Skip if accidentally close to any river or interior POI building/driveway on this tile
		var blocked := false
		for riv in tile_rivers:
			var rpts: PackedVector2Array = riv["points"]
			var rhw := float(riv["half_width"])
			for k in range(rpts.size() - 1):
				if _dist_point_to_segment(center, rpts[k], rpts[k + 1]) < rad + rhw + 14.0:
					blocked = true
					break
		if not blocked:
			for term in tile_terminals:
				if term.has("building_pos"):
					var bp := Vector2(term["building_pos"])
					if center.distance_to(bp) < rad + 62.0:
						blocked = true
						break
				var tpts: PackedVector2Array = term.get("points", PackedVector2Array())
				if tpts.size() >= 2 and _dist_point_to_segment(center, tpts[0], tpts[1]) < rad + 30.0:
					blocked = true
					break
		if not blocked:
			out.append({
				"kind": "solid",
				"name": "Hameau %d" % (idx + 1),
				"center": center,
				"radius": rad,
			})
	return out


func get_difficulty_label() -> String:
	match difficulty:
		1:
			return "Calme"
		3:
			return "Difficile"
		4:
			return "Heure de pointe"
		_:
			return "Modéré"


func get_color(color_id: String) -> Color:
	return colors.get(color_id, Color.WHITE)


func get_other_color_ids(source_color_id: String) -> Array[String]:
	var out: Array[String] = []
	if not terminals.is_empty():
		for term in terminals:
			if str(term["type"]) == "out":
				var cid := str(term["color_id"])
				if cid != source_color_id and not out.has(cid):
					out.append(cid)
		if not out.is_empty():
			return out
	for key in ["red", "blue", "green", "orange"]:
		if key != source_color_id:
			out.append(key)
	return out


func get_terminal_flows(terminal_id: String) -> Dictionary:
	for term in terminals:
		if str(term["id"]) == terminal_id:
			return term.get("flows", {})
	return {}


func get_out_terminal_for_color(color_id: String) -> Dictionary:
	for term in terminals:
		if str(term["type"]) == "out" and str(term["color_id"]) == color_id:
			return term
	return {}


func find_terminal_at(pos: Vector2, radius: float = 46.0) -> Dictionary:
	var best_term: Dictionary = {}
	var best_dist := radius
	for term in terminals:
		if str(term["type"]) != "in":
			continue
		var pts: PackedVector2Array = term["points"]
		if pts.size() < 2:
			continue
		var d := _dist_point_to_segment(pos, pts[0], pts[1])
		if term.has("building_pos"):
			d = minf(d, pos.distance_to(Vector2(term["building_pos"])))
		if d < best_dist:
			best_dist = d
			best_term = term
	return best_term


func is_point_in_solid(p: Vector2, margin: float = 0.0) -> bool:
	for obs in solid_obstacles:
		var center: Vector2 = obs["center"]
		var radius: float = float(obs["radius"]) + margin
		if p.distance_squared_to(center) <= radius * radius:
			return true
	return false


func is_point_in_water(p: Vector2, margin: float = 0.0) -> bool:
	for river in rivers:
		var pts: PackedVector2Array = river["points"]
		var hw: float = float(river["half_width"]) + margin
		for i in range(pts.size() - 1):
			var dist := _dist_point_to_segment(p, pts[i], pts[i + 1])
			if dist <= hw:
				return true
	return false


func is_point_blocked(p: Vector2, elevation: float, margin: float = 14.0) -> bool:
	if not play_rect.grow(2.0).has_point(p):
		return true
	if is_point_in_solid(p, margin):
		return true
	if elevation < 0.65 and is_point_in_water(p, margin * 0.65):
		return true
	return false


func segment_hits_obstacle(a: Vector2, b: Vector2, elevation: float, margin: float = 14.0) -> bool:
	var dist := a.distance_to(b)
	var steps := maxi(1, int(ceil(dist / 8.0)))
	for s in range(steps + 1):
		var t := float(s) / float(steps)
		var p := a.lerp(b, t)
		if is_point_blocked(p, elevation, margin):
			return true
	return false


func get_block_reason(p: Vector2, elevation: float, margin: float = 14.0) -> String:
	if is_point_in_solid(p, margin):
		return "La route traverse le village ! Contourne-le."
	if elevation < 0.65 and is_point_in_water(p, margin * 0.65):
		return "Passe en mode Pont (Molette ou touche 2) pour franchir la rivière !"
	if not play_rect.grow(2.0).has_point(p):
		return "Reste dans la zone constructible !"
	return ""


static func _dist_point_to_segment(p: Vector2, a: Vector2, b: Vector2) -> float:
	var ab := b - a
	var len_sq := ab.length_squared()
	if len_sq <= 0.0001:
		return p.distance_to(a)
	var t := clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
	var proj := a + ab * t
	return p.distance_to(proj)
