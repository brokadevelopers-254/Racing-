extends MigrationTestCase

## Gate 2.5 vehicle art suite: the GLB pipeline manifests, LOD budgets, wheel
## node contract, palette data and the "missing asset" fallback path.

const EXPECTED_IDS: Array[String] = ["rally", "nganya", "safari"]
const LOD_BUDGET := {0: 20000, 1: 10000, 2: 5000}


func suite_name() -> String:
	return "gate 2.5 vehicle art"


func run() -> void:
	var data := TrackDataLoader._read_json(VehicleArt.MANIFEST_PATH)
	check(not data.is_empty(), "data/vehicle_art.json is readable")
	check_equal(int(data.get("schema_version", 0)), 1, "art manifest schema version is 1")
	check(str(data.get("units", "")) == "metres", "art manifest declares metre units")
	check(str(data.get("licence", "")).length() > 20, "art manifest records a licence")
	var vehicles: Array = data.get("vehicles", [])
	check_equal(vehicles.size(), 3, "manifest lists three vehicles")

	var total_bytes := 0
	var seen := PackedStringArray()
	for item: Variant in vehicles:
		var record: Dictionary = item
		var id := str(record.get("id", ""))
		seen.append(id)
		check(id in EXPECTED_IDS, "known vehicle id '%s'" % id)
		check(str(record.get("class_label", "")).length() > 0, "%s has a showroom class label" % id)
		check(str(record.get("description", "")).length() > 40, "%s has a showroom description" % id)
		var paints: Array = record.get("paints", [])
		check(paints.size() >= 2, "%s offers at least two paints" % id)
		for paint: Variant in paints:
			var hex := str((paint as Dictionary).get("hex", ""))
			check(hex.begins_with("#") and hex.length() == 7, "%s palette entry '%s' is a #rrggbb colour" % [id, hex])
		check_float(float(record.get("wheel_radius", 0.0)), 0.36, 0.06, "%s wheel radius is plausible" % id)
		check(float(record.get("body_half_width", 0.0)) > 0.8, "%s records an authored half width" % id)
		var nodes: Array = record.get("wheel_nodes", [])
		check_equal(nodes.size(), 4, "%s declares four wheel nodes" % id)
		for node: Variant in ["wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
			check(node in nodes, "%s declares node %s" % [id, node])

		var models: Array = record.get("models", [])
		check_equal(models.size(), 3, "%s ships three LODs" % id)
		var lods := PackedInt32Array()
		for model: Variant in models:
			var entry: Dictionary = model
			var lod := int(entry.get("lod", -1))
			lods.append(lod)
			var path := str(entry.get("path", ""))
			check(path.begins_with("res://assets/vehicles/"), "%s LOD%d path is inside the asset folder" % [id, lod])
			check(ResourceLoader.exists(path), "%s LOD%d is imported (%s)" % [id, lod, path])
			var triangles := int(entry.get("triangles", 0))
			check(triangles > 500, "%s LOD%d has real geometry (%d tris)" % [id, lod, triangles])
			check(triangles <= int(LOD_BUDGET.get(lod, 0)), "%s LOD%d stays inside the mobile budget" % [id, lod])
			check(int(entry.get("bytes", 0)) > 1024, "%s LOD%d file is non-trivial" % [id, lod])
			total_bytes += int(entry.get("bytes", 0))
		for lod in [0, 1, 2]:
			check(lod in lods, "%s declares LOD%d" % [id, lod])

	check_equal(seen.size(), 3, "no duplicate vehicle ids")
	check(total_bytes < 4 * 1024 * 1024, "vehicle art stays under 4 MiB (%d bytes)" % total_bytes)

	# LOD detail must actually decrease; a mobile LOD chain that is flat is a bug.
	for id: String in EXPECTED_IDS:
		var lowest := 0
		var highest := 0
		for model: Variant in VehicleArt.entry(id).get("models", []):
			var entry: Dictionary = model
			if int(entry.get("lod", -1)) == 0:
				lowest = int(entry.get("triangles", 0))
			elif int(entry.get("lod", -1)) == 2:
				highest = int(entry.get("triangles", 0))
		check(lowest > highest, "%s LOD2 is lighter than LOD0" % id)

	# Palette helpers.
	check_equal(VehicleArt.paint_color("rally", 0).a, 0.0, "paint index 0 means 'factory paint'")
	check(VehicleArt.paint_color("rally", 1).a > 0.99, "paint index 1 resolves to an opaque colour")
	check_equal(VehicleArt.paint_color("rally", 99).a, 0.0, "out-of-range paint falls back to factory")
	check(VehicleArt.paint_name("rally", 1).length() > 0, "paint index 1 has a display name")
	check_equal(VehicleArt.paint_name("nope", 1), "", "unknown vehicle has no paint name")

	# Missing-asset detection must degrade, never crash.
	check(VehicleArt.entry("missing-vehicle").is_empty(), "unknown vehicle returns an empty entry")
	check_equal(VehicleArt.model_path("missing-vehicle"), "", "unknown vehicle has no model path")
	check(VehicleArt.instantiate("missing-vehicle") == null, "unknown vehicle instantiates to null")
	check_equal(VehicleArt.model_path("rally", 7), "", "missing LOD returns no path")
