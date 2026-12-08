class_name SaveManager
extends RefCounted

const DEFAULT_SAVE_PATH := "user://autobahn_save.json"

var save_path: String = DEFAULT_SAVE_PATH
var data: Dictionary = {"version": 1, "muted": false, "maps": {}}


func _init(p_save_path: String = DEFAULT_SAVE_PATH) -> void:
	save_path = p_save_path


func load_data() -> void:
	data = {"version": 1, "muted": false, "maps": {}}
	if not FileAccess.file_exists(save_path):
		return
	var file := FileAccess.open(save_path, FileAccess.READ)
	if file == null:
		return
	var text := file.get_as_text()
	file.close()
	if text.is_empty():
		return
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		var dict: Dictionary = parsed
		data["muted"] = bool(dict.get("muted", false))
		if dict.has("maps") and dict["maps"] is Dictionary:
			data["maps"] = dict["maps"]


func save_data() -> void:
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		return
	file.store_string(JSON.stringify(data, "\t"))
	file.close()


func clear_all() -> void:
	data = {"version": 1, "muted": false, "maps": {}}
	save_data()


func is_muted() -> bool:
	return bool(data.get("muted", false))


func set_muted(val: bool) -> void:
	data["muted"] = val
	save_data()


func get_map_record(map_id: String) -> Dictionary:
	var maps: Dictionary = data.get("maps", {})
	if maps.has(map_id) and maps[map_id] is Dictionary:
		return maps[map_id]
	return {
		"best_score": 0,
		"best_stars": 0,
		"best_concrete": 0.0,
		"best_speed_kmh": 0.0,
		"completed": false,
		"strokes": [],
	}


func _ensure_map_entry(map_id: String) -> Dictionary:
	if not data.has("maps") or not (data["maps"] is Dictionary):
		data["maps"] = {}
	var maps: Dictionary = data["maps"]
	if not maps.has(map_id) or not (maps[map_id] is Dictionary):
		maps[map_id] = {
			"best_score": 0,
			"best_stars": 0,
			"best_concrete": 0.0,
			"best_speed_kmh": 0.0,
			"completed": false,
			"strokes": [],
		}
	return maps[map_id]


func save_map_strokes(map_id: String, strokes: Array) -> void:
	var entry := _ensure_map_entry(map_id)
	var serialized: Array = []
	for s_var in strokes:
		var s: RoadStroke = s_var
		if s == null or s.is_fixed or s.points.size() < 2:
			continue
		var pts_arr: Array = []
		var elevs_arr: Array = []
		for i in range(s.points.size()):
			var p := s.points[i]
			pts_arr.append([snappedf(p.x, 0.1), snappedf(p.y, 0.1)])
			var e := s.elevations[i] if i < s.elevations.size() else 0.0
			elevs_arr.append(snappedf(e, 0.01))
		serialized.append({
			"points": pts_arr,
			"elevations": elevs_arr,
		})
	entry["strokes"] = serialized
	save_data()


func load_map_strokes(map_id: String, start_stroke_id: int = 100) -> Dictionary:
	var rec := get_map_record(map_id)
	var raw_strokes: Array = rec.get("strokes", [])
	var out: Array[RoadStroke] = []
	var cur_id := start_stroke_id

	for item_var in raw_strokes:
		if not (item_var is Dictionary):
			continue
		var item: Dictionary = item_var
		var raw_pts: Array = item.get("points", [])
		var raw_elevs: Array = item.get("elevations", [])
		if raw_pts.size() < 2:
			continue
		var pts := PackedVector2Array()
		var elevs := PackedFloat32Array()
		pts.resize(raw_pts.size())
		elevs.resize(raw_pts.size())
		for i in range(raw_pts.size()):
			var xy: Array = raw_pts[i]
			pts[i] = Vector2(float(xy[0]), float(xy[1]))
			elevs[i] = float(raw_elevs[i]) if i < raw_elevs.size() else 0.0
		var stroke := RoadStroke.new()
		stroke.id = cur_id
		cur_id += 1
		stroke.points = pts
		stroke.elevations = elevs
		stroke.recompute_concrete()
		out.append(stroke)

	return {"strokes": out, "next_id": cur_id}


func record_map_completion(map_id: String, score: int, stars: int, concrete: float, speed_kmh: float) -> bool:
	var entry := _ensure_map_entry(map_id)
	entry["completed"] = true
	var prev_best := int(entry.get("best_score", 0))
	var is_new_record := score > prev_best
	if is_new_record:
		entry["best_score"] = score
		entry["best_stars"] = stars
		entry["best_concrete"] = snappedf(concrete, 0.1)
		entry["best_speed_kmh"] = snappedf(speed_kmh, 0.1)
	else:
		entry["best_stars"] = maxi(int(entry.get("best_stars", 0)), stars)
	save_data()
	return is_new_record


func get_total_score() -> int:
	var total := 0
	var maps: Dictionary = data.get("maps", {})
	for k in maps.keys():
		if maps[k] is Dictionary:
			total += int((maps[k] as Dictionary).get("best_score", 0))
	return total


func get_completed_count() -> int:
	var count := 0
	var maps: Dictionary = data.get("maps", {})
	for k in maps.keys():
		if maps[k] is Dictionary and bool((maps[k] as Dictionary).get("completed", false)):
			count += 1
	return count
