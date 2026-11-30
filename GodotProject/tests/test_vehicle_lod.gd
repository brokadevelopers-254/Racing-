extends MigrationTestCase

## Gate 2.5.1 LOD suite: proves the runtime really selects a different mesh by
## distance (not merely that three GLB files exist).
##
## The suite builds the same StylizedVehicle the game builds, then drives the
## selector directly. It verifies the visible triangle count against the art
## manifest, that exactly one LOD body is visible at a time, that wheel rigs are
## rebuilt per LOD, that a switch re-applies the current wheel pose, and that
## switching never reloads a GLB from disk.

const EXPECTED_IDS: Array[String] = ["rally", "nganya", "safari"]
const LOD_STEPS := [
	{"lod": 1, "distance": 30.0},
	{"lod": 2, "distance": 90.0},
]


func suite_name() -> String:
	return "gate 2.5.1 vehicle LOD"


func run() -> void:
	for id: String in EXPECTED_IDS:
		_test_manifest(id)
		_test_runtime(id)
	_test_fallback_vehicle()
	_test_loader_cache()


func _configs() -> Dictionary:
	var data := TrackDataLoader._read_json(TrackDataLoader.VEHICLE_PATH)
	var result: Dictionary = {}
	for entry: Variant in data.get("vehicles", []):
		var config := VehicleConfig.from_dictionary(entry)
		result[str(config.id)] = config
	return result


func _manifest_triangles(id: String, lod: int) -> int:
	for model: Variant in VehicleArt.entry(id).get("models", []):
		if int((model as Dictionary).get("lod", -1)) == lod:
			return int((model as Dictionary).get("triangles", 0))
	return -1


func _test_manifest(id: String) -> void:
	var lods := VehicleArt.available_lods(id)
	check_equal(lods, [0, 1, 2] as Array[int], "%s ships LOD 0/1/2" % id)
	var previous := 1 << 30
	for lod: int in lods:
		var path := VehicleArt.model_path(id, lod)
		check(ResourceLoader.exists(path), "%s LOD%d is imported (%s)" % [id, lod, path])
		var art := VehicleArt.instantiate(id, lod)
		check(art != null, "%s LOD%d instantiates" % [id, lod])
		if art == null:
			continue
		var triangles := VehicleArt.triangle_count(art)
		check_equal(triangles, _manifest_triangles(id, lod), "%s LOD%d triangle count matches the manifest" % [id, lod])
		check(triangles < previous or lod == 0, "%s LOD%d is lighter than the previous LOD" % [id, lod])
		previous = triangles
		check_equal(VehicleArt.wheel_nodes(art).size(), 4, "%s LOD%d keeps four wheel nodes" % [id, lod])
		art.free()


func _test_runtime(id: String) -> void:
	var config: VehicleConfig = _configs()[id]
	var vehicle := StylizedVehicle.new()
	vehicle.build(config)
	check(vehicle.art_in_use, "%s vehicle builds from production art" % id)
	check_equal(vehicle.active_lod, 0, "%s starts on LOD0" % id)
	check_equal(vehicle.rig_count(), 1, "%s only builds LOD0 up front" % id)
	check_equal(vehicle.wheel_pivots.size(), 4, "%s exposes four wheel pivots" % id)
	check_equal(vehicle.visible_triangles(), _manifest_triangles(id, 0), "%s renders LOD0 triangles" % id)
	check(vehicle.visible_model() != null, "%s has a visible LOD0 body" % id)

	# Distance selection: garage / chase range, then mid and far.
	check_equal(vehicle.lod_for_distance(6.0), 0, "%s garage distance stays on LOD0" % id)
	check_equal(vehicle.lod_for_distance(30.0), 1, "%s 30 m selects LOD1" % id)
	check_equal(vehicle.lod_for_distance(120.0), 2, "%s 120 m selects LOD2" % id)
	vehicle.lod_distance_override = 40.0
	vehicle.update_lod_for_camera()
	check_equal(vehicle.active_lod, 1, "%s override camera distance drives a real switch" % id)

	# Switching: the visible mesh is the LOD1 asset, and only one body shows.
	var lod1 := vehicle.visible_model()
	check(lod1 != null, "%s has a LOD1 body" % id)
	check_equal(vehicle.visible_triangles(), _manifest_triangles(id, 1), "%s renders LOD1 triangles" % id)
	check_equal(_visible_bodies(vehicle), 1, "%s shows exactly one LOD body at a time" % id)
	check_equal(vehicle.wheel_pivots.size(), 4, "%s keeps four wheel pivots on LOD1" % id)

	# Wheel pose is preserved across the swap.
	vehicle.set_wheel_state(0, 0.35, 4.2, 0.05)
	var spins_lod1 := vehicle.wheel_spins.duplicate()
	check_float(spins_lod1[0].rotation.x, 4.2, 0.001, "%s LOD1 front wheel follows the stored spin" % id)
	vehicle.set_lod(0)
	check_equal(vehicle.active_lod, 0, "%s returns to LOD0" % id)
	check(vehicle.wheel_spins[0] != spins_lod1[0], "%s swaps in the LOD0 wheel rig" % id)
	check_float(vehicle.wheel_spins[0].rotation.x, 4.2, 0.001, "%s re-applies the wheel spin after a swap" % id)
	check_float(vehicle.wheel_pivots[0].position.y, vehicle.wheel_mounts[0].y + 0.05, 0.001, "%s re-applies suspension travel" % id)

	# Repeated switching must not reload GLBs or stack rigs.
	var loads_before := VehicleArt.scene_load_count
	for _i in 4:
		vehicle.set_lod(1)
		vehicle.set_lod(0)
	check_equal(VehicleArt.scene_load_count, loads_before, "%s LOD switching never reloads a GLB" % id)
	check(vehicle.lod_switches >= 8, "%s records the switches it actually performed" % id)
	check_equal(vehicle.rig_count(), 2, "%s caches one rig per visited LOD" % id)
	check_equal(_visible_bodies(vehicle), 1, "%s never overlaps two LODs" % id)

	# Unknown LODs are refused instead of leaving a half-built rig.
	check_equal(vehicle.set_lod(7), false, "%s rejects an unavailable LOD" % id)
	check_equal(_visible_bodies(vehicle), 1, "%s is still showing exactly one body" % id)

	vehicle.free()


func _test_fallback_vehicle() -> void:
	var data := TrackDataLoader._read_json(TrackDataLoader.VEHICLE_PATH)
	var entry: Dictionary = (data.get("vehicles", []) as Array)[0]
	var raw: Dictionary = (entry as Dictionary).duplicate(true)
	raw["id"] = "not-authored"
	var config := VehicleConfig.from_dictionary(raw)
	var vehicle := StylizedVehicle.new()
	vehicle.build(config)
	check(not vehicle.art_in_use, "an unknown vehicle falls back to the procedural shell")
	check_equal(vehicle.active_lod, 0, "procedural shell reports LOD0")
	check_equal(vehicle.lod_for_distance(400.0), 0, "procedural shell has no LOD switching")
	check_equal(_visible_bodies(vehicle), 0, "procedural shell has no GLB LOD body")
	check(vehicle.visible_triangles() > 0, "procedural shell still has geometry")
	vehicle.lod_distance_override = 200.0
	vehicle.update_lod_for_camera()
	check_equal(vehicle.active_lod, 0, "procedural shell ignores camera distance")
	vehicle.free()


func _test_loader_cache() -> void:
	var path := VehicleArt.model_path("rally", 1)
	var before := VehicleArt.scene_load_count
	VehicleArt.cached_scene(path)
	VehicleArt.cached_scene(path)
	check_equal(VehicleArt.scene_load_count, before, "a cached GLB is not read twice")
	check(VehicleArt.cached_scene("res://assets/vehicles/nope.glb") == null, "missing GLB returns null instead of crashing")


## Counts visible LOD body holders under the vehicle (each rig's body is a direct
## child of BodyVisual).
func _visible_bodies(vehicle: StylizedVehicle) -> int:
	var count := 0
	for rig_lod: Variant in vehicle._rigs.keys():
		var rig: Dictionary = vehicle._rigs[rig_lod]
		var body := rig["body"] as Node3D
		if body != null and body.visible:
			count += 1
	return count
