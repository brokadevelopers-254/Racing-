extends MigrationTestCase

## Guards the release-blocker data contract: coordinate convention, spawn,
## circuit length, checkpoint order, bounds, left-hand lanes and manifest hashes.

const EXPECTED_ORDER: Array[String] = [
	"kicc", "archives", "afya-centre", "times-tower", "nyayo-stadium", "uhuru-park", "finish-line",
]


func suite_name() -> String:
	return "track data"


func run() -> void:
	var data := TrackDataLoader._read_json(TrackDataLoader.TRACK_PATH)
	check(not data.is_empty(), "nairobi_track.json is readable")
	if data.is_empty():
		return
	var vehicles := TrackDataLoader._read_json(TrackDataLoader.VEHICLE_PATH)
	var manifest := TrackDataLoader._read_json("res://data/data_manifest.json")

	var problems := TrackDataLoader.validate_track(data)
	for problem: String in problems:
		check(false, "validator: %s" % problem)
	check(problems.is_empty(), "generated track data passes validation")

	var spawn: Dictionary = data.get("spawn", {})
	check_float(float(spawn.get("x", 0.0)), -168.0, 0.0001, "spawn x is -168 m")
	check_float(float(spawn.get("z", 0.0)), -50.5, 0.0001, "spawn z is -50.5 m")
	check_float(float(spawn.get("heading_rad", 0.0)), PI / 2.0, 0.000001, "spawn faces east (PI/2)")

	check_float(TrackDataLoader.circuit_length(data), 1326.3, 0.2, "closed circuit length is 1326.3 m")
	check_equal((data.get("racing_line", []) as Array).size(), 23, "racing line has 23 points")
	check_equal((data.get("checkpoints", []) as Array).size(), 7, "seven ordered gates")

	var gate_ids := PackedStringArray()
	var finish_count := 0
	for gate: Variant in data.get("checkpoints", []):
		gate_ids.append(str((gate as Dictionary).get("id", "")))
		if bool((gate as Dictionary).get("is_finish_line", false)):
			finish_count += 1
	check_equal(",".join(gate_ids), ",".join(EXPECTED_ORDER), "checkpoint order is KICC..Uhuru Park..finish")
	check_equal(finish_count, 1, "exactly one finish gate")
	check_equal(str((data.get("checkpoints", []) as Array)[6].get("id", "")), "finish-line", "finish gate is last")

	var bounds: Dictionary = data.get("world_bounds", {})
	var min_x := float(bounds.get("min_x", 0.0))
	var max_x := float(bounds.get("max_x", 0.0))
	var min_z := float(bounds.get("min_z", 0.0))
	var max_z := float(bounds.get("max_z", 0.0))
	var within := true
	var finite := true
	for point: Variant in data.get("racing_line", []):
		var entry: Dictionary = point
		var x := float(entry.get("x", NAN))
		var z := float(entry.get("z", NAN))
		finite = finite and is_finite(x) and is_finite(z)
		within = within and x >= min_x and x <= max_x and z >= min_z and z <= max_z
	check(finite, "racing-line coordinates are finite")
	check(within, "racing line stays inside world bounds")
	for collection: String in ["landmarks", "city_blocks", "expressway_piers"]:
		var all_finite := true
		for entry: Variant in data.get(collection, []):
			var point: Dictionary = entry
			all_finite = all_finite and is_finite(float(point.get("x", NAN))) and is_finite(float(point.get("z", NAN)))
		check(all_finite, "%s coordinates are finite" % collection)

	check_equal((data.get("landmarks", []) as Array).size(), 10, "ten landmarks")
	check_equal((data.get("roundabouts", []) as Array).size(), 5, "five roundabouts")
	check_equal((data.get("city_blocks", []) as Array).size(), 20, "twenty city blocks")
	check_equal((data.get("streets", []) as Array).size(), 8, "eight streets")

	var uhuru := _find_by_id(data.get("streets", []), "uhuru-hwy")
	var moi := _find_by_id(data.get("streets", []), "moi-ave")
	check_equal(bool(uhuru.get("has_median", false)), true, "Uhuru Highway keeps its median")
	check_equal(bool(moi.get("has_median", false)), false, "Moi Avenue stays median-free")
	check_equal(str(uhuru.get("axis", "")), "ns", "Uhuru Highway is north-south")
	check_equal(str(_find_by_id(data.get("streets", []), "kenyatta-ave").get("axis", "")), "ew", "Kenyatta Avenue is east-west")

	# Left-hand traffic must not be mirrored: northbound keeps west of the
	# centreline and eastbound keeps north of it.
	var northbound := TrackDataLoader.left_lane_offset("ns", -1)
	var southbound := TrackDataLoader.left_lane_offset("ns", 1)
	var eastbound := TrackDataLoader.left_lane_offset("ew", 1)
	var westbound := TrackDataLoader.left_lane_offset("ew", -1)
	check(northbound.x < 0.0 and is_zero_approx(northbound.y), "northbound lane is west of the centreline")
	check(southbound.x > 0.0 and is_zero_approx(southbound.y), "southbound lane is east of the centreline")
	check(eastbound.y < 0.0 and is_zero_approx(eastbound.x), "eastbound lane is north of the centreline")
	check(westbound.y > 0.0 and is_zero_approx(westbound.x), "westbound lane is south of the centreline")

	# Generated vehicle data.
	var vehicle_problems := TrackDataLoader.validate_vehicles(vehicles)
	for problem: String in vehicle_problems:
		check(false, "vehicle validator: %s" % problem)
	check(vehicle_problems.is_empty(), "generated vehicle data passes validation")
	var vehicle_list: Array = vehicles.get("vehicles", [])
	check_equal(vehicle_list.size(), 3, "three vehicle presets")
	if vehicle_list.size() == 3:
		var rally := VehicleConfig.from_dictionary(vehicle_list[0])
		var nganya := VehicleConfig.from_dictionary(vehicle_list[1])
		var safari := VehicleConfig.from_dictionary(vehicle_list[2])
		check_equal(str(rally.display_name), "Safari Rally GT", "preset 1 is the Safari Rally GT")
		check_equal(str(nganya.display_name), "Nganya 111 Turbo", "preset 2 is the Nganya 111 Turbo")
		check_equal(str(safari.display_name), "Savannah V8 Cruiser", "preset 3 is the Savannah V8 Cruiser")
		check(rally.mass_kg < nganya.mass_kg and nganya.mass_kg < safari.mass_kg, "masses increase rally < nganya < safari")
		check(rally.max_steer_rate_rad > safari.max_steer_rate_rad, "Rally GT has the tightest steering")
		check_float(rally.nitro_duration_seconds, 3.5, 0.0001, "nitro burst is 3.5 s")
		check_float(rally.nitro_recharge_seconds, 6.0, 0.0001, "nitro recharge is 6.0 s")
		check_float(rally.nitro_multiplier, 1.42, 0.0001, "nitro multiplier is 1.42x")

	# Manifest integrity.
	check(not manifest.is_empty(), "data_manifest.json is readable")
	var files: Dictionary = manifest.get("files", {})
	for name: String in files.keys():
		var expected: Dictionary = files[name]
		var path := "res://data/%s" % name
		check_equal(FileAccess.get_sha256(path), str(expected.get("sha256", "")), "%s matches manifest hash" % name)
	check_equal(int(manifest.get("counts", {}).get("checkpoints", 0)), 7, "manifest checkpoint count is 7")
	check_float(float(manifest.get("circuit_length_metres", 0.0)), 1326.3, 0.2, "manifest circuit length is 1326.3 m")

	# The validator must actually reject broken data, not just return empty.
	var broken: Dictionary = data.duplicate(true)
	(broken.get("checkpoints", []) as Array)[0]["id"] = "archives"
	check(not TrackDataLoader.validate_track(broken).is_empty(), "validator rejects reordered checkpoints")

	broken = data.duplicate(true)
	broken["spawn"]["x"] = 0.0
	check(not TrackDataLoader.validate_track(broken).is_empty(), "validator rejects a moved spawn")

	broken = data.duplicate(true)
	(broken.get("racing_line", []) as Array)[3]["x"] = INF
	check(not TrackDataLoader.validate_track(broken).is_empty(), "validator rejects non-finite coordinates")

	broken = data.duplicate(true)
	(broken.get("racing_line", []) as Array).pop_back()
	check(not TrackDataLoader.validate_track(broken).is_empty(), "validator rejects a shortened racing line")

	broken = data.duplicate(true)
	(broken.get("streets", []) as Array)[0]["axis"] = "diagonal"
	check(not TrackDataLoader.validate_track(broken).is_empty(), "validator rejects an invalid street axis")


func _find_by_id(entries: Array, target: String) -> Dictionary:
	for entry: Variant in entries:
		if str((entry as Dictionary).get("id", "")) == target:
			return entry
	return {}
