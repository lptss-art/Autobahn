class_name LevelData
extends RefCounted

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
	lvl.level_name = "Niveau 1 — Le Village & La Rivière"
	lvl.zone_complexity = 120.0
	lvl.play_rect = Rect2(36.0, 56.0, 1208.0, 588.0)
	lvl.sim_duration = 22.0

	lvl.colors = {
		"red": Color("#E04F4F"),
		"blue": Color("#3B82F6"),
		"green": Color("#2EA866"),
		"orange": Color("#F59E0B"),
	}

	lvl.terminals = [
		{
			"id": "north_in",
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


func get_color(color_id: String) -> Color:
	return colors.get(color_id, Color.WHITE)


func get_other_color_ids(source_color_id: String) -> Array[String]:
	var out: Array[String] = []
	for key in colors.keys():
		if str(key) != source_color_id:
			out.append(str(key))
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
