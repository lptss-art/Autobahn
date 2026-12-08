class_name RoadStroke
extends RefCounted

const CONCRETE_TONS_PER_PX := 0.05

var id: int = 0
var points: PackedVector2Array = PackedVector2Array()
var elevations: PackedFloat32Array = PackedFloat32Array()
var is_fixed: bool = false
var terminal_id: String = ""
var terminal_type: String = "" # "in", "out", or ""
var color_id: String = ""
var concrete_cost: float = 0.0


static func create_from_terminal(stroke_id: int, term: Dictionary) -> RoadStroke:
	var s := RoadStroke.new()
	s.id = stroke_id
	var pts: PackedVector2Array = term["points"]
	# Subdivide stub slightly for clean snapping and visuals
	var p0 := pts[0]
	var p1 := pts[1]
	s.points = PackedVector2Array([p0, p0.lerp(p1, 0.5), p1])
	s.elevations = PackedFloat32Array([0.0, 0.0, 0.0])
	s.is_fixed = true
	s.terminal_id = str(term["id"])
	s.terminal_type = str(term["type"])
	s.color_id = str(term["color_id"])
	s.concrete_cost = 0.0
	return s


func recompute_concrete() -> float:
	if is_fixed or points.size() < 2:
		concrete_cost = 0.0
		return 0.0
	var total := 0.0
	for i in range(points.size() - 1):
		var seg_len := points[i].distance_to(points[i + 1])
		var e0 := elevations[i] if i < elevations.size() else 0.0
		var e1 := elevations[i + 1] if (i + 1) < elevations.size() else e0
		var avg_elev := 0.5 * (e0 + e1)
		var weight := 1.0 + avg_elev
		total += seg_len * CONCRETE_TONS_PER_PX * weight
	concrete_cost = total
	return total


func clone() -> RoadStroke:
	var copy := RoadStroke.new()
	copy.id = id
	copy.points = points.duplicate()
	copy.elevations = elevations.duplicate()
	copy.is_fixed = is_fixed
	copy.terminal_id = terminal_id
	copy.terminal_type = terminal_type
	copy.color_id = color_id
	copy.concrete_cost = concrete_cost
	return copy


func get_total_length() -> float:
	var total := 0.0
	for i in range(points.size() - 1):
		total += points[i].distance_to(points[i + 1])
	return total


func distance_to_point(p: Vector2) -> float:
	return float(closest_point_info(p)["distance"])


func closest_point_info(p: Vector2) -> Dictionary:
	var best_dist := INF
	var best_pt := Vector2.ZERO
	var best_idx := 0
	var best_elev := 0.0

	if points.is_empty():
		return {"point": best_pt, "index": 0, "distance": best_dist, "elevation": 0.0}
	if points.size() == 1:
		return {
			"point": points[0],
			"index": 0,
			"distance": p.distance_to(points[0]),
			"elevation": elevations[0] if elevations.size() > 0 else 0.0,
		}

	for i in range(points.size() - 1):
		var a := points[i]
		var b := points[i + 1]
		var ab := b - a
		var len_sq := ab.length_squared()
		var t := 0.0
		if len_sq > 0.0001:
			t = clampf((p - a).dot(ab) / len_sq, 0.0, 1.0)
		var proj := a + ab * t
		var d := p.distance_to(proj)
		if d < best_dist:
			best_dist = d
			best_pt = proj
			best_idx = i if t < 0.5 else i + 1
			var e0 := elevations[i] if i < elevations.size() else 0.0
			var e1 := elevations[i + 1] if (i + 1) < elevations.size() else e0
			best_elev = lerpf(e0, e1, t)

	return {
		"point": best_pt,
		"index": best_idx,
		"distance": best_dist,
		"elevation": best_elev,
	}
