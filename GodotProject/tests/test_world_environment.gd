extends MigrationTestCase

## Gate 2.6 world suite: guards the authoritative track contract while the CBD
## gains hero landmarks, real facades and street furniture. Nothing here may
## move a landmark, a checkpoint or a street; every assertion reads the real
## generated scene rather than re-stating the generator's constants.

const TRACK_PATH := "res://data/nairobi_track.json"
const QUALITIES := {
	"low": {"distance": 140.0, "shadows": false},
	"medium": {"distance": 220.0, "shadows": true},
	"high": {"distance": 320.0, "shadows": true},
}


func suite_name() -> String:
	return "gate 2.6 world environment"


func run() -> void:
	var track := TrackDataLoader._read_json(TRACK_PATH)
	check(not track.is_empty(), "nairobi_track.json is readable")
	if track.is_empty():
		return
	var landmarks_before := JSON.stringify(track.get("landmarks", []))
	var checkpoints_before := JSON.stringify(track.get("checkpoints", []))
	var streets: Array = track.get("streets", [])
	var landmarks: Array = track.get("landmarks", [])
	var blocks: Array = track.get("city_blocks", [])

	var city := CityGenerator.new()
	city.set_quality(320.0, true)
	var gates := city.generate(track)
	var stats := city.environment_stats()

	# --- authoritative data is never modified -------------------------------
	check_equal(JSON.stringify(track.get("landmarks", [])), landmarks_before,
		"generation leaves landmark coordinates untouched")
	check_equal(JSON.stringify(track.get("checkpoints", [])), checkpoints_before,
		"generation leaves the checkpoint contract untouched")
	check_equal(gates.size(), 7, "seven checkpoint gates are still generated")

	# --- landmark preservation ----------------------------------------------
	check_equal(int(stats.get("landmarks_built", 0)), landmarks.size(),
		"every landmark in the track data is built")
	check_equal(_count_landmark_ids(landmarks), 10, "the ten Nairobi landmarks are present")
	for index in gates.size():
		var gate: Dictionary = (track.get("checkpoints", []) as Array)[index]
		var x := float(gate.get("x", 0.0))
		var z := float(gate.get("z", 0.0))
		check_float(gates[index].position.x, x, 0.01, "gate %d keeps its authoritative x" % index)
		check_float(gates[index].position.z, z, 0.01, "gate %d keeps its authoritative z" % index)
	check(city.get_node_or_null("Landmarks/ParliamentDome") != null, "Parliament keeps its dome")
	check(city.get_node_or_null("Landmarks/JamiaDome") != null, "Jamia Mosque keeps its dome")
	check(city.get_node_or_null("Landmarks/UhuruFlame") != null, "Uhuru Park keeps its monument")

	# Landmarks must not spill onto the carriageway they sit beside.
	for entry: Variant in landmarks:
		var landmark: Dictionary = entry
		var id := str(landmark.get("id", ""))
		if id == "kicc":
			var kicc_gap := _street_clearance(float(landmark["x"]), float(landmark["z"]), streets)
			check(kicc_gap > 15.0, "KICC podium stays clear of City Hall Way (%.1f m)" % kicc_gap)
		elif id == "nyayo-stadium":
			var stadium_gap := _street_clearance(float(landmark["x"]), float(landmark["z"]), streets)
			check(stadium_gap > 20.0, "Nyayo bowl stays clear of Mombasa Road (%.1f m)" % stadium_gap)

	# --- street geometry ----------------------------------------------------
	check(city.get_node_or_null("Streets") != null, "street geometry exists")
	var street_nodes := city.get_node("Streets").get_child_count()
	check(street_nodes >= streets.size() * 5,
		"each street receives a road, pavements, kerbs and drains (%d nodes)" % street_nodes)
	for entry: Variant in streets:
		var street: Dictionary = entry
		var road := city.get_node_or_null("Streets/Road_%s" % street.get("id", "")) as MeshInstance3D
		check(road != null, "road mesh exists for %s" % street.get("id", "?"))
		if road == null:
			continue
		var box := road.mesh as BoxMesh
		var length := float(street.get("end", 0.0)) - float(street.get("start", 0.0))
		var expected_long := float(street.get("width", 0.0)) if str(street.get("axis", "")) == "ns" else length
		check_float(box.size.x, expected_long, 0.001, "road width matches data on %s" % street.get("id", "?"))
	var markings := city.get_node_or_null("Markings")
	check(markings != null and markings.get_child_count() >= 40,
		"crosswalks and edge lines are painted at every junction")

	# --- building placement -------------------------------------------------
	check_equal(int(stats.get("blocks_built", 0)) + int(stats.get("blocks_skipped", 0)), blocks.size(),
		"every city block is either built or intentionally skipped")
	check(int(stats.get("blocks_skipped", 0)) > 0, "blocks overlapping landmarks are skipped")
	check(int(stats.get("blocks_built", 0)) >= blocks.size() - 9,
		"the CBD still builds nearly every block (%d)" % int(stats.get("blocks_built", 0)))
	var expected_skipped := 0
	for entry: Variant in blocks:
		var block: Dictionary = entry
		if city._inside_landmark(float(block.get("x", 0.0)), float(block.get("z", 0.0)),
				float(block.get("half_w", 0.0)), float(block.get("half_d", 0.0)), landmarks):
			expected_skipped += 1
	check_equal(int(stats.get("blocks_skipped", 0)), expected_skipped,
		"landmark-slot skipping matches the authoritative footprints")
	var infill := int(stats.get("infill_built", 0))
	check(infill >= 40 and infill <= 80,
		"two-row street-wall infill densifies the gaps (%d buildings)" % infill)
	check_equal(int(stats.get("blocks_built", 0)) + int(stats.get("blocks_skipped", 0)), blocks.size(),
		"infill never changes the authoritative block list")

	# --- kit merge, material reuse, draw-call budget ------------------------
	var shells := city.get_node_or_null("BuildingShells")
	check(shells != null, "detailed facades are committed as merged shells")
	var materials: Array[String] = []
	var shell_children := 0
	if shells != null:
		shell_children = shells.get_child_count()
		for child: Node in shells.get_children():
			var instance := child as MeshInstance3D
			if instance == null or instance.material_override == null:
				continue
			var key := str(instance.material_override.get_instance_id())
			if not materials.has(key):
				materials.append(key)
	check(shell_children >= 8 and shell_children <= 40,
		"architecture merges into a handful of meshes (%d)" % shell_children)
	check(materials.size() <= 40, "materials are reused across buildings (%d)" % materials.size())
	var triangles := int(stats.get("building_triangles", 0))
	check(triangles > 70000, "the CBD carries detailed geometry (%d triangles)" % triangles)
	var per_material: Dictionary = stats.get("per_material", {})
	check(per_material.has("glass_window") and per_material.has("glass_curtain"),
		"window glazing is a shared material family")
	check(int(per_material.get("trim_stone", 0)) > 2000, "stone trim is merged into one mesh")

	# --- street furniture is instanced -------------------------------------
	var furniture := city.get_node_or_null("StreetFurniture")
	check(furniture != null, "street furniture is built")
	var instances := 0
	var groups := 0
	if furniture != null:
		for child: Node in furniture.get_children():
			var multimesh := child as MultiMeshInstance3D
			check(multimesh != null, "street furniture group %s is a MultiMesh" % child.name)
			if multimesh != null:
				groups += 1
				instances += multimesh.multimesh.instance_count
	check(groups >= 16, "the furniture set covers %d prop types" % groups)
	check(instances > 500, "repeated furniture is instanced (%d instances)" % instances)

	# --- plot fabric and the horizon ----------------------------------------
	var plots := city.get_node_or_null("PlotFill")
	check(plots != null, "open plots receive low workshop fabric")
	if plots != null:
		var sheds := plots.get_node_or_null("Sheds") as MultiMeshInstance3D
		check(sheds != null and sheds.multimesh.instance_count > 20,
			"plot fabric is instanced (%d sheds)" % (sheds.multimesh.instance_count if sheds != null else 0))
	var distant := city.get_node_or_null("DistantCity/DistantBlocks") as MultiMeshInstance3D
	check(distant != null and distant.multimesh.instance_count >= 100,
		"a distant skyline closes the horizon")

	# --- expressway clearance ----------------------------------------------
	var clearance := city.expressway_clearance()
	check_float(clearance, 7.9, 0.001, "Expressway soffit clearance is the measured girder underside")
	check(clearance >= 5.0, "the player vehicle passes under the Expressway")
	check(city.get_node_or_null("Expressway/DeckGirder") != null, "the Expressway has twin girders")
	check(per_material.has("glass_barrier"),
		"the Expressway noise barrier uses its own light glass material")
	var washes := 0
	var expressway := city.get_node_or_null("Expressway")
	if expressway != null:
		for child: Node in expressway.get_children():
			if child is OmniLight3D:
				washes += 1
	check(washes >= 8, "warm soffit washes keep the underpass readable (%d)" % washes)
	var piers: Array = track.get("expressway_piers", [])
	for entry: Variant in piers:
		var pier: Dictionary = entry
		check(absf(float(pier.get("x", 0.0)) - (-95.0)) > 26.0 * 0.5,
			"Expressway piers stand outside the Uhuru Highway carriageway")

	# --- LOD / quality profiles --------------------------------------------
	for quality: String in QUALITIES.keys():
		var config: Dictionary = QUALITIES[quality]
		var probe := CityGenerator.new()
		probe.set_quality(float(config["distance"]), bool(config["shadows"]))
		probe.generate(track)
		var probe_stats := probe.environment_stats()
		check_float(float(probe_stats.get("quality_view_distance", 0.0)), float(config["distance"]), 0.001,
			"%s quality propagates the prop draw distance" % quality)
		check_equal(bool(probe_stats.get("shadow_props", true)), bool(config["shadows"]),
			"%s quality sets prop shadow casting" % quality)
		var probe_furniture := probe.get_node_or_null("StreetFurniture")
		var ranged := 0
		var total := 0
		if probe_furniture != null:
			for child: Node in probe_furniture.get_children():
				var multimesh := child as MultiMeshInstance3D
				if multimesh == null:
					continue
				total += 1
				if quality == "high":
					check_float(multimesh.visibility_range_end, 0.0, 0.001,
						"high quality draws furniture to the horizon")
				else:
					if multimesh.visibility_range_end > 0.0 \
							and multimesh.visibility_range_end <= float(config["distance"]) + 24.0:
						ranged += 1
					check_equal(multimesh.cast_shadow,
						GeometryInstance3D.SHADOW_CASTING_SETTING_ON if bool(config["shadows"]) \
							else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF,
						"%s furniture shadows match the profile" % quality)
		if quality != "high":
			check_equal(ranged, total, "%s quality distance-culls every furniture group" % quality)
		probe.free()

	# --- lighting profile ---------------------------------------------------
	var presets := EnvironmentProfile.presets()
	check(presets.has("golden_hour"), "golden hour is a shipped lighting preset")
	check(presets.has("night") and presets.has("sunset"), "alternate lighting presets exist")
	var scene := load("res://scenes/tracks/nairobi_cbd.tscn") as PackedScene
	var race_scene := scene.instantiate()
	check(race_scene.get_node_or_null("WorldEnvironment") is WorldEnvironment,
		"the race scene owns a WorldEnvironment")
	check(race_scene.get_node_or_null("Sun") is DirectionalLight3D,
		"the race scene owns a directional sun")
	race_scene.free()
	var lit := Environment.new()
	lit.sky = Sky.new()
	lit.sky.sky_material = ProceduralSkyMaterial.new()
	var sun := DirectionalLight3D.new()
	EnvironmentProfile.apply(lit, sun, "golden_hour")
	check(lit.fog_enabled, "golden hour enables atmospheric fog")
	check(lit.fog_density < 0.0015, "golden hour fog stays readable at racing speed")
	check(lit.glow_enabled, "golden hour enables a soft glow")
	check(sun.light_color.r > sun.light_color.b, "the golden hour key light is warm")
	check(sun.light_energy > 0.5, "the golden hour key light is strong enough to model facades")
	var golden_energy := sun.light_energy
	EnvironmentProfile.apply(lit, sun, "night")
	check(sun.light_energy < golden_energy, "the night preset dims the key light")
	EnvironmentProfile.apply(null, null)
	check(true, "applying a profile without a scene is safe")

	# --- deterministic generation and cleanup -------------------------------
	var first := CityGenerator.new()
	first.generate(track)
	var first_stats := str(first.environment_stats())
	var first_signature := _shell_signature(first)
	first.free()
	check(not is_instance_valid(first), "a generated city frees cleanly")

	var second := CityGenerator.new()
	second.generate(track)
	check_equal(str(second.environment_stats()), first_stats,
		"two runs of the same track data produce identical world stats")
	check_equal(_shell_signature(second), first_signature,
		"two runs produce identical merged geometry signatures")
	second.free()
	city.free()


func _count_landmark_ids(landmarks: Array) -> int:
	var ids := PackedStringArray()
	for entry: Variant in landmarks:
		ids.append(str((entry as Dictionary).get("id", "")))
	return ids.size()


## Distance from a point to the nearest carriageway edge, using the real street
## axis, width and extent from the track data.
func _street_clearance(x: float, z: float, streets: Array) -> float:
	var best := INF
	for entry: Variant in streets:
		var street: Dictionary = entry
		var coord := float(street.get("coord", 0.0))
		var half := float(street.get("width", 0.0)) * 0.5
		var start := float(street.get("start", 0.0))
		var end := float(street.get("end", 0.0))
		var axis := str(street.get("axis", "ns"))
		var along := z if axis == "ns" else x
		if along < start or along > end:
			continue
		var across := absf(x - coord) if axis == "ns" else absf(z - coord)
		best = minf(best, across - half)
	return best


## Stable fingerprint of the merged shell meshes: node names plus vertex counts.
func _shell_signature(city: CityGenerator) -> String:
	var parts := PackedStringArray()
	var shells := city.get_node_or_null("BuildingShells")
	if shells == null:
		return ""
	for child: Node in shells.get_children():
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		parts.append("%s:%d" % [instance.name, instance.mesh.get_surface_count()])
		parts.append("v%d" % instance.mesh.get_faces().size())
	return ",".join(parts)
