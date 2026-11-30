class_name StylizedVehicle
extends Node3D

## Gate 2 vehicle presentation: a stylized low-poly car generated from the
## generated VehicleConfig, so all three cars share one code path but have
## distinct silhouettes, proportions and detailing.
##
## Geometry is lofted from a handful of cross-sections rather than assembled
## from boxes, which gives smooth shoulder lines for a few hundred triangles.
## Everything is procedural and cached in memory; no textures, no imported art,
## no extra render passes, Mobile renderer friendly (~35 draw calls per car).

const WHEEL_SEGMENTS := 16

var config: VehicleConfig
var body_root: Node3D
var brake_material: StandardMaterial3D
var headlights: Array[SpotLight3D] = []
var wheel_pivots: Array[Node3D] = []
var wheel_spins: Array[Node3D] = []
var wheel_mounts: Array[Vector3] = []
var wheel_radius: float = 0.35
var exhaust_points: Array[Vector3] = []
var paint_material: StandardMaterial3D
## True when the Gate 2.5 GLB art loaded; false means the procedural fallback
## shell below is in use (missing asset, unreadable import, or test harness).
var art_in_use: bool = false
var art_root: Node3D

var _spec: Dictionary = {}
var _wheel_steer: Array[Node3D] = []
var _body_pitch: float = 0.0
var _body_roll: float = 0.0
var _brake_targets: Array[Dictionary] = []
var _accent_targets: Array[Dictionary] = []


func build(vehicle_config: VehicleConfig) -> void:
	config = vehicle_config
	_spec = _spec_for(str(config.id))
	wheel_radius = float(_spec.get("wheel_radius", 0.35))
	body_root = Node3D.new()
	body_root.name = "BodyVisual"
	add_child(body_root)
	paint_material = _paint_material()
	if _load_art():
		_build_art_lights()
		_build_plates()
		return
	_build_body()
	_build_wheels()
	_build_lights()
	_build_plates()


# --- Production art (Gate 2.5 GLB models) ------------------------------------

## Loads the imported GLBs for this vehicle and rebuilds the same runtime
## contract the procedural shell exposes: four steer/spin wheel pivots at the
## art's own wheel centres, exhaust/headlight markers and a tintable paint
## material. Returns false so the caller can fall back to procedural geometry.
##
## All shipped LODs are wired into complete rigs (body + wheel pivots) but only
## the selected one is visible. LOD1/LOD2 are built on first use, never per
## frame, and the parsed GLB scenes are cached in VehicleArt, so switching back
## and forth costs no I/O.
func _load_art() -> bool:
	var art := VehicleArt.instantiate(str(config.id), 0)
	if art == null:
		return false
	var record := VehicleArt.entry(str(config.id))
	art_in_use = true
	art_root = art

	wheel_radius = float(record.get("wheel_radius", wheel_radius))
	_spec["wheel_radius"] = wheel_radius
	_spec["wheel_width"] = float(record.get("wheel_width", 0.3))
	_spec["track_half"] = float(record.get("track_half", 0.88))
	_spec["wheel_front_z"] = float(record.get("wheel_front_z", -1.4))
	_spec["wheel_rear_z"] = float(record.get("wheel_rear_z", 1.4))
	_spec["body_half_width"] = float(record.get("body_half_width", 0.95))
	_spec["length"] = float(record.get("length", 4.4))

	_rigs[0] = _attach_model(0, art)
	_activate_rig(0)
	for point: Variant in record.get("exhaust_points", []):
		var values: Array = point
		exhaust_points.append(Vector3(float(values[0]), float(values[1]), float(values[2])))
	return true


## Wraps one imported LOD in its own body holder and wheel-pivot group. The
## body lives under body_root so the pitch/roll attitude still applies, while
## the pivots stay children of the vehicle so the wheels never roll with it.
func _attach_model(lod: int, art: Node3D) -> Dictionary:
	var holder := Node3D.new()
	holder.name = "Lod%dBody" % lod
	body_root.add_child(holder)
	art.name = "ArtModel"
	holder.add_child(art)
	var brake := _style_model(art)

	var group := Node3D.new()
	group.name = "Lod%dWheels" % lod
	add_child(group)

	var rig := {
		"body": holder,
		"root": group,
		"pivots": [] as Array[Node3D],
		"steer": [] as Array[Node3D],
		"spins": [] as Array[Node3D],
		"mounts": [] as Array[Vector3],
		"triangles": VehicleArt.triangle_count(art),
		"brake": brake,
	}
	var wheels := VehicleArt.wheel_nodes(art)
	for index in wheels.size():
		var wheel: Node3D = wheels[index]
		var mount := _offset_within(art, wheel)
		var pivot := Node3D.new()
		pivot.name = "WheelPivot%d" % index
		pivot.position = mount
		group.add_child(pivot)
		var steer := Node3D.new()
		steer.name = "Steer"
		pivot.add_child(steer)
		var spin := Node3D.new()
		spin.name = "Spin"
		steer.add_child(spin)
		wheel.reparent(spin, false)
		wheel.transform = Transform3D.IDENTITY
		(rig["mounts"] as Array[Vector3]).append(mount)
		(rig["pivots"] as Array[Node3D]).append(pivot)
		(rig["steer"] as Array[Node3D]).append(steer)
		(rig["spins"] as Array[Node3D]).append(spin)
	return rig


## Applies the game's paint, accent and brake-lamp materials to one LOD and
## returns the duplicated tail-lamp material so the rig can pulse it.
func _style_model(art: Node3D) -> StandardMaterial3D:
	var brake_lamp: StandardMaterial3D = null
	# The GLB ships its own paint material; swap in the game's clearcoat paint so
	# garage paint selection and the Mobile-safe specular lobe stay consistent.
	for target: Dictionary in VehicleArt.paint_surfaces(art, false):
		var instance: MeshInstance3D = target["instance"]
		instance.set_surface_override_material(int(target["surface"]), paint_material)
	for target: Dictionary in VehicleArt.paint_surfaces(art, true):
		var instance: MeshInstance3D = target["instance"]
		var surface := int(target["surface"])
		if instance.get_surface_override_material(surface) == null:
			var accent := _flat(config.accent_color, 0.35, 0.3)
			instance.set_surface_override_material(surface, accent)
			_accent_targets.append(target)

	# Rear lamps: duplicate the imported material so brake lighting can pulse
	# emission without touching the shared asset.
	for target: Dictionary in VehicleArt.surfaces_named(art, "lamp_tail"):
		var instance: MeshInstance3D = target["instance"]
		var surface := int(target["surface"])
		var source: StandardMaterial3D = target["material"]
		var lamp := source.duplicate() as StandardMaterial3D
		lamp.emission_enabled = true
		lamp.emission = Color(0.95, 0.1, 0.06)
		lamp.emission_energy_multiplier = 1.1
		instance.set_surface_override_material(surface, lamp)
		_brake_targets.append({"material": lamp})
		if brake_lamp == null:
			brake_lamp = lamp
	return brake_lamp


func _offset_within(ancestor: Node3D, node: Node3D) -> Vector3:
	var offset := Vector3.ZERO
	var current: Node = node
	while current != null and current != ancestor:
		if current is Node3D:
			offset += (current as Node3D).position
		current = current.get_parent()
	return offset


# --- Visual LOD --------------------------------------------------------------

## Camera-distance thresholds for LOD1 and LOD2, in metres. LOD0 covers the
## garage orbit (5-8 m), the hero menu shot and the chase camera, so the player's
## own car is normally LOD0; the contract exists for traffic, rivals and guard
## rails of other cars seen far up Uhuru Highway. `lod_distance_override` lets
## tools and the probe drive the selector without a camera.
const LOD_DISTANCES: Array[float] = [26.0, 62.0]
const LOD_SCAN_INTERVAL := 0.2

var active_lod: int = 0
var lod_switches: int = 0
var lod_distance_override: float = -1.0
var lod_enabled: bool = true
var _rigs: Dictionary = {}
var _lod_scan: float = 0.0
var _steer_state: float = 0.0
var _spin_state: Array[float] = [0.0, 0.0, 0.0, 0.0]
var _susp_state: Array[float] = [0.0, 0.0, 0.0, 0.0]


func _process(delta: float) -> void:
	if not art_in_use or not lod_enabled:
		return
	_lod_scan += delta
	if _lod_scan < LOD_SCAN_INTERVAL:
		return
	_lod_scan = 0.0
	update_lod_for_camera()


func camera_distance() -> float:
	if lod_distance_override >= 0.0:
		return lod_distance_override
	var camera := get_viewport().get_camera_3d()
	if camera == null:
		return 0.0
	return camera.global_position.distance_to(global_position)


func update_lod_for_camera() -> void:
	set_lod(lod_for_distance(camera_distance()))


func available_lods() -> Array[int]:
	if config == null:
		return [] as Array[int]
	return VehicleArt.available_lods(str(config.id))


## Pure selector: nearest threshold wins, clamped to the LODs the car ships.
func lod_for_distance(distance: float) -> int:
	if not art_in_use or not lod_enabled:
		return 0
	var lods := available_lods()
	if lods.is_empty():
		return 0
	var lod := lods[0]
	for index in lods.size() - 1:
		if distance > LOD_DISTANCES[mini(index, LOD_DISTANCES.size() - 1)]:
			lod = lods[index + 1]
	return lod


## Shows exactly one LOD. Returns true when the visible model actually changed,
## so callers (and the probe) can tell a real switch from a no-op.
func set_lod(lod: int) -> bool:
	if not art_in_use or lod == active_lod:
		return false
	if not _ensure_rig(lod):
		return false
	var previous: Dictionary = _rigs[active_lod]
	(previous["body"] as Node3D).visible = false
	(previous["root"] as Node3D).visible = false
	active_lod = lod
	lod_switches += 1
	_activate_rig(lod)
	return true


func _ensure_rig(lod: int) -> bool:
	if _rigs.has(lod):
		return true
	var art := VehicleArt.instantiate(str(config.id), lod)
	if art == null:
		return false
	_rigs[lod] = _attach_model(lod, art)
	return true


func _activate_rig(lod: int) -> void:
	var rig: Dictionary = _rigs[lod]
	(rig["body"] as Node3D).visible = true
	(rig["root"] as Node3D).visible = true
	wheel_pivots.assign(rig["pivots"])
	wheel_spins.assign(rig["spins"])
	_wheel_steer.assign(rig["steer"])
	wheel_mounts.assign(rig["mounts"])
	brake_material = rig["brake"] as StandardMaterial3D
	for index in wheel_pivots.size():
		set_wheel_state(index, _steer_state, _spin_state[index], _susp_state[index])


## The body node of the LOD currently being rendered (null for the procedural
## fallback, which has no LODs).
func visible_model() -> Node3D:
	if _rigs.has(active_lod):
		return _rigs[active_lod]["body"] as Node3D
	return null


func visible_triangles() -> int:
	if _rigs.has(active_lod):
		return int(_rigs[active_lod]["triangles"])
	return VehicleArt.triangle_count(self)


func rig_count() -> int:
	return _rigs.size()


func _build_art_lights() -> void:
	var points: Array[Vector3] = []
	if art_root != null:
		points = VehicleArt.marker(art_root, "headlight_")
	if points.is_empty():
		points = [Vector3(-0.62, 0.66, -2.0), Vector3(0.62, 0.66, -2.0)]
	for point: Vector3 in points:
		var spot := SpotLight3D.new()
		spot.name = "HeadlightBeam"
		spot.position = point + Vector3(0.0, 0.04, 0.12)
		spot.rotation.x = -0.05
		spot.light_color = Color(1.0, 0.95, 0.85)
		spot.light_energy = 2.6
		spot.spot_range = 34.0
		spot.spot_angle = 32.0
		spot.shadow_enabled = false
		body_root.add_child(spot)
		headlights.append(spot)


## Re-tints the imported paint surfaces (garage paint selection).
func set_paint_color(color: Color) -> void:
	if paint_material != null:
		paint_material.albedo_color = color


## Recursive visual statistics used by the probe and the garage catalogue.
func visual_stats() -> Dictionary:
	var meshes := 0
	var materials: Dictionary = {}
	# Only the LOD that is actually rendered counts; hidden rigs are not part of
	# the frame budget. Hidden LOD bodies and wheel groups are skipped by walking
	# the tree ourselves (find_children cannot filter on visibility).
	var visible_meshes: Array[MeshInstance3D] = []
	_collect_visible_meshes(self, visible_meshes)
	for instance: MeshInstance3D in visible_meshes:
		if instance == null or instance.mesh == null:
			continue
		meshes += 1
		if instance.material_override != null:
			materials[instance.material_override.get_instance_id()] = true
		for surface in instance.mesh.get_surface_count():
			var material := instance.get_surface_override_material(surface)
			if material == null:
				material = instance.mesh.surface_get_material(surface)
			if material != null:
				materials[material.get_instance_id()] = true
	return {
		"meshes": meshes,
		"triangles": visible_triangles(),
		"materials": materials.size(),
		"art_in_use": art_in_use,
		"lod": active_lod,
	}


func _collect_visible_meshes(node: Node, out: Array[MeshInstance3D]) -> void:
	for child: Node in node.get_children():
		if child is Node3D and not (child as Node3D).visible:
			continue
		if child is MeshInstance3D:
			out.append(child as MeshInstance3D)
		_collect_visible_meshes(child, out)


# --- Materials ---------------------------------------------------------------

func _paint_material() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = config.primary_color
	material.metallic = 0.45
	material.roughness = 0.22
	# Mobile-safe clearcoat: a single extra specular lobe gives paint depth
	# without screen-space reflections.
	material.clearcoat_enabled = true
	material.clearcoat = 0.55
	material.clearcoat_roughness = 0.14
	material.rim_enabled = true
	material.rim = 0.35
	material.rim_tint = 0.6
	return material


func _flat(color: Color, metallic: float = 0.0, roughness: float = 0.4) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.metallic = metallic
	material.roughness = roughness
	return material


func _glass() -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	# Dark blue-grey tint with a low roughness so the sky reflection reads as a
	# windscreen. Near-black glass turned the whole cabin into a silhouette.
	material.albedo_color = Color(0.13, 0.18, 0.24, 0.9)
	material.metallic = 0.55
	material.roughness = 0.14
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return material


func _emissive(color: Color, energy: float) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.emission_enabled = true
	material.emission = color
	material.emission_energy_multiplier = energy
	material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	return material


# --- Body --------------------------------------------------------------------

func _build_body() -> void:
	var stations: Array = _spec.get("stations", [])
	if stations.size() < 2:
		return
	var body := _loft(stations, paint_material, true)
	body.name = "BodyShell"
	body_root.add_child(body)

	var cabin_stations: Array = _spec.get("cabin", [])
	if cabin_stations.size() >= 2:
		var greenhouse := _loft(cabin_stations, _glass(), true)
		greenhouse.name = "Greenhouse"
		body_root.add_child(greenhouse)
		var roof: Dictionary = _spec.get("roof_panel", {})
		if not roof.is_empty():
			_add_box(
				Vector3(float(roof.get("w", 1.2)), 0.06, float(roof.get("d", 1.0))),
				Vector3(0.0, float(roof.get("y", 1.42)), float(roof.get("z", -0.1))),
				paint_material, "RoofPanel",
			)

	# Bumpers, skirts and a hint of a diffuser.
	_add_box(Vector3(1.86, 0.22, 0.34), Vector3(0.0, 0.33, -2.02), _flat(Color(0.05, 0.05, 0.06), 0.2, 0.5), "FrontSplitter")
	_add_box(Vector3(1.74, 0.2, 0.3), Vector3(0.0, 0.36, 2.02), _flat(Color(0.05, 0.05, 0.06), 0.2, 0.5), "RearDiffuser")
	for side: float in [-1.0, 1.0]:
		_add_box(
			Vector3(0.1, 0.14, 2.15),
			Vector3(side * 0.9, 0.3, 0.0),
			_flat(Color(0.07, 0.07, 0.08), 0.1, 0.45),
			"SideSkirt",
		)
		# Dark wheel-well backing plus a subtle flare, placed at the track edge so
		# the tyre reads as sitting in an arch instead of being swallowed by the
		# body panel.
		var track_half: float = float(_spec.get("track_half", 0.92))
		var well_x: float = side * (track_half + 0.02)
		_add_box(
			Vector3(0.14, 0.52, 1.02),
			Vector3(well_x, 0.36, float(_spec.get("wheel_front_z", -1.4))),
			_flat(Color(0.02, 0.02, 0.025), 0.0, 0.9),
			"FrontArch",
		)
		_add_box(
			Vector3(0.14, 0.52, 1.02),
			Vector3(well_x, 0.36, float(_spec.get("wheel_rear_z", 1.4))),
			_flat(Color(0.02, 0.02, 0.025), 0.0, 0.9),
			"RearArch",
		)

	var accent := _flat(config.accent_color, 0.35, 0.3)
	_add_box(Vector3(1.5, 0.12, 0.02), Vector3(0.0, 0.32, -2.21), accent, "BumperAccent")
	_add_box(Vector3(1.5, 0.1, 0.02), Vector3(0.0, 0.42, 2.2), accent, "DiffuserAccent")

	_build_cabin_trim()

	match str(config.id):
		"rally":
			_build_wing()
			_build_stripes()
		"nganya":
			_build_roof_rack()
			_build_bull_bar()
			_build_side_graphics()
		"safari":
			_build_brush_guard()
			_build_roof_lightbar()

	# Mirrors
	for side: float in [-1.0, 1.0]:
		_add_box(
			Vector3(0.16, 0.09, 0.12),
			Vector3(side * 0.98, 1.02, -0.62),
			_flat(Color(0.12, 0.12, 0.13), 0.4, 0.3),
			"Mirror",
		)
	# Exhaust tips
	for side: float in [-1.0, 1.0]:
		var tip := MeshInstance3D.new()
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.07
		mesh.bottom_radius = 0.075
		mesh.height = 0.16
		mesh.radial_segments = 10
		tip.mesh = mesh
		tip.material_override = _flat(Color(0.6, 0.62, 0.64), 0.9, 0.25)
		tip.position = Vector3(side * 0.45, 0.28, 2.16)
		tip.rotation.x = PI * 0.5
		body_root.add_child(tip)
		exhaust_points.append(Vector3(side * 0.45, 0.3, 2.28))


## A chrome beltline plus painted pillars break the glass volume into separate
## windows. Six small boxes per car, no extra material and no extra pass.
func _build_cabin_trim() -> void:
	var cabin: Array = _spec.get("cabin", [])
	if cabin.size() < 2:
		return
	var z_first: float = float((cabin[0] as Dictionary).get("z", 0.0))
	var z_last: float = float((cabin[cabin.size() - 1] as Dictionary).get("z", 0.0))
	var span := z_last - z_first
	if absf(span) < 0.2:
		return
	var width := 0.0
	var base := INF
	for entry: Variant in cabin:
		var station: Dictionary = entry
		width = maxf(width, float(station.get("w", 0.8)))
		base = minf(base, float(station.get("y0", 0.9)))
	var sill := _flat(Color(0.82, 0.84, 0.88), 0.7, 0.22)
	for side: float in [-1.0, 1.0]:
		_add_box(
			Vector3(0.035, 0.038, absf(span) * 0.82),
			Vector3(side * width * 0.99, base + 0.035, (z_first + z_last) * 0.5),
			sill, "Beltline",
		)


func _build_wing() -> void:
	var dark := _flat(Color(0.06, 0.06, 0.07), 0.3, 0.35)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.07, 0.18, 0.12), Vector3(side * 0.58, 0.97, 1.86), dark, "WingStay")
	_add_box(Vector3(1.56, 0.06, 0.34), Vector3(0.0, 1.05, 1.9), paint_material, "WingBlade")
	_add_box(Vector3(1.58, 0.025, 0.04), Vector3(0.0, 1.03, 2.06), _flat(config.accent_color), "WingLip")
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.03, 0.14, 0.4), Vector3(side * 0.78, 1.05, 1.9), dark, "WingEndplate")


func _build_stripes() -> void:
	var accent := _flat(config.accent_color, 0.2, 0.35)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.16, 0.02, 1.15), Vector3(side * 0.28, 0.83, -1.38), accent, "HoodStripe")
	_add_box(Vector3(1.35, 0.02, 0.16), Vector3(0.0, 1.435, -0.2), accent, "RoofStripe")


func _build_roof_rack() -> void:
	var dark := _flat(Color(0.1, 0.1, 0.11), 0.4, 0.4)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.06, 0.07, 2.3), Vector3(side * 0.6, 1.89, 0.28), dark, "RackRail")
	for index in 3:
		_add_box(Vector3(1.38, 0.045, 0.06), Vector3(0.0, 1.92, -0.5 + float(index) * 0.75), dark, "RackBar")


func _build_bull_bar() -> void:
	var chrome := _flat(Color(0.55, 0.57, 0.6), 0.9, 0.22)
	_add_box(Vector3(1.9, 0.12, 0.12), Vector3(0.0, 0.62, -2.2), chrome, "BullBarTop")
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.1, 0.5, 0.12), Vector3(side * 0.6, 0.42, -2.2), chrome, "BullBarPost")


func _build_side_graphics() -> void:
	var accent := _flat(config.accent_color, 0.2, 0.4)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.02, 0.16, 2.2), Vector3(side * 0.97, 0.95, 0.1), accent, "SideStripe")
		_add_box(Vector3(0.02, 0.05, 2.2), Vector3(side * 0.97, 0.72, 0.1), _flat(Color(0.9, 0.9, 0.9)), "SidePinstripe")


func _build_brush_guard() -> void:
	var dark := _flat(Color(0.12, 0.13, 0.13), 0.5, 0.35)
	_add_box(Vector3(1.7, 0.08, 0.08), Vector3(0.0, 0.9, -2.18), dark, "BrushGuard")
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.06, 0.7, 0.06), Vector3(side * 0.55, 0.55, -2.18), dark, "BrushGuardPost")


func _build_roof_lightbar() -> void:
	var housing := _flat(Color(0.08, 0.08, 0.09), 0.4, 0.35)
	_add_box(Vector3(1.24, 0.1, 0.18), Vector3(0.0, 1.61, -0.3), housing, "LightBar")
	var lamp := _emissive(Color(1.0, 0.96, 0.82), 2.4)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.24, 0.08, 0.05), Vector3(side * 0.4, 1.61, -0.40), lamp, "LightBarLamp")


# --- Wheels ------------------------------------------------------------------

func _build_wheels() -> void:
	var front_z: float = float(_spec.get("wheel_front_z", -1.42))
	var rear_z: float = float(_spec.get("wheel_rear_z", 1.42))
	var half_track: float = float(_spec.get("track_half", 0.88))
	wheel_mounts = [
		Vector3(-half_track, wheel_radius, front_z),
		Vector3(half_track, wheel_radius, front_z),
		Vector3(-half_track, wheel_radius, rear_z),
		Vector3(half_track, wheel_radius, rear_z),
	]
	for index in wheel_mounts.size():
		var pivot := Node3D.new()
		pivot.name = "WheelPivot%d" % index
		pivot.position = wheel_mounts[index]
		add_child(pivot)
		var steer := Node3D.new()
		steer.name = "Steer"
		pivot.add_child(steer)
		var spin := Node3D.new()
		spin.name = "Spin"
		steer.add_child(spin)
		_build_wheel_mesh(spin)
		wheel_pivots.append(pivot)
		_wheel_steer.append(steer)
		wheel_spins.append(spin)


func _build_wheel_mesh(parent: Node3D) -> void:
	var width: float = float(_spec.get("wheel_width", 0.3))
	var tire := MeshInstance3D.new()
	var tire_mesh := CylinderMesh.new()
	tire_mesh.top_radius = wheel_radius
	tire_mesh.bottom_radius = wheel_radius
	tire_mesh.height = width
	tire_mesh.radial_segments = WHEEL_SEGMENTS
	tire_mesh.rings = 1
	tire.mesh = tire_mesh
	tire.material_override = _flat(Color(0.045, 0.045, 0.05), 0.0, 0.92)
	tire.rotation.z = PI * 0.5
	parent.add_child(tire)

	var rim := MeshInstance3D.new()
	var rim_mesh := CylinderMesh.new()
	rim_mesh.top_radius = wheel_radius * 0.63
	rim_mesh.bottom_radius = wheel_radius * 0.63
	rim_mesh.height = width + 0.02
	rim_mesh.radial_segments = WHEEL_SEGMENTS
	rim.mesh = rim_mesh
	var rim_material := _flat(config.accent_color.darkened(0.15), 0.85, 0.24)
	rim.material_override = rim_material
	rim.rotation.z = PI * 0.5
	parent.add_child(rim)

	# Five spokes make wheel rotation readable at speed.
	var spokes := 5
	for index in spokes:
		var angle := TAU * float(index) / float(spokes)
		var spoke := MeshInstance3D.new()
		var spoke_mesh := BoxMesh.new()
		spoke_mesh.size = Vector3(width + 0.03, wheel_radius * 0.52, 0.055)
		spoke.mesh = spoke_mesh
		spoke.material_override = rim_material
		spoke.position = Vector3(0.0, cos(angle) * wheel_radius * 0.3, sin(angle) * wheel_radius * 0.3)
		spoke.rotation.x = angle
		parent.add_child(spoke)

	var disc := MeshInstance3D.new()
	var disc_mesh := CylinderMesh.new()
	disc_mesh.top_radius = wheel_radius * 0.5
	disc_mesh.bottom_radius = wheel_radius * 0.5
	disc_mesh.height = width * 0.35
	disc_mesh.radial_segments = 10
	disc.mesh = disc_mesh
	disc.material_override = _flat(Color(0.3, 0.3, 0.32), 0.7, 0.5)
	disc.rotation.z = PI * 0.5
	parent.add_child(disc)


func set_wheel_state(index: int, steer_angle: float, spin_angle: float, suspension_offset: float) -> void:
	# Remembered so a LOD swap can immediately re-apply the current pose to the
	# newly visible wheels instead of snapping them to zero for a frame.
	_steer_state = steer_angle
	if index >= 0 and index < _spin_state.size():
		_spin_state[index] = spin_angle
		_susp_state[index] = suspension_offset
	if index < 0 or index >= wheel_pivots.size():
		return
	var pivot := wheel_pivots[index]
	pivot.position.y = wheel_mounts[index].y + suspension_offset
	if index < 2:
		_wheel_steer[index].rotation.y = -steer_angle
	wheel_spins[index].rotation.x = spin_angle


func rear_wheel_world(index: int) -> Vector3:
	var wheel_index := 2 + clampf(float(index), 0.0, 1.0)
	if wheel_index >= wheel_pivots.size():
		return global_position
	return wheel_pivots[wheel_index].global_position


# --- Lights ------------------------------------------------------------------

func _build_lights() -> void:
	var lens := _emissive(Color(1.0, 0.97, 0.86), 2.6)
	brake_material = _emissive(Color(0.9, 0.08, 0.05), 1.3)
	for side: float in [-1.0, 1.0]:
		_add_box(Vector3(0.34, 0.1, 0.06), Vector3(side * 0.56, 0.63, -2.16), lens, "Headlight")
		_add_box(Vector3(0.34, 0.09, 0.06), Vector3(side * 0.56, 0.66, 2.17), brake_material, "BrakeLight")
		var spot := SpotLight3D.new()
		spot.name = "HeadlightBeam"
		spot.position = Vector3(side * 0.56, 0.63, -2.1)
		spot.rotation.x = -0.05
		spot.light_color = Color(1.0, 0.95, 0.85)
		spot.light_energy = 2.2
		spot.spot_range = 30.0
		spot.spot_angle = 34.0
		spot.shadow_enabled = false
		body_root.add_child(spot)
		headlights.append(spot)
	# Grille
	_add_box(Vector3(1.05, 0.16, 0.04), Vector3(0.0, 0.5, -2.19), _flat(Color(0.03, 0.03, 0.04), 0.6, 0.35), "Grille")


func set_brake_lights(on: bool) -> void:
	if brake_material != null:
		brake_material.emission_energy_multiplier = 3.4 if on else 1.1
	for target: Dictionary in _brake_targets:
		var material: StandardMaterial3D = target["material"]
		if material != null:
			material.emission_energy_multiplier = 4.2 if on else 1.1


func _build_plates() -> void:
	var plate := Label3D.new()
	plate.name = "Plate"
	plate.text = config.plate
	plate.font_size = 40
	plate.pixel_size = 0.0032
	plate.modulate = Color(0.96, 0.96, 0.92)
	plate.outline_modulate = Color(0.1, 0.1, 0.1)
	plate.outline_size = 6
	var length := float(_spec.get("length", 4.4))
	plate.position = Vector3(0.0, 0.42, length * 0.5 - 0.01)
	plate.rotation.y = PI
	plate.shaded = false
	body_root.add_child(plate)


# --- Suspension / body attitude ----------------------------------------------

func set_body_attitude(pitch: float, roll: float, delta: float) -> void:
	if body_root == null:
		return
	_body_pitch = lerpf(_body_pitch, clampf(pitch, -0.11, 0.11), 1.0 - exp(-9.0 * delta))
	_body_roll = lerpf(_body_roll, clampf(roll, -0.13, 0.13), 1.0 - exp(-9.0 * delta))
	body_root.rotation.x = _body_pitch
	body_root.rotation.z = _body_roll


# --- Mesh building -----------------------------------------------------------

func _loft(stations: Array, material: Material, cap_ends: bool) -> MeshInstance3D:
	var tool := SurfaceTool.new()
	tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var sections: Array = []
	for entry: Variant in stations:
		var station: Dictionary = entry
		sections.append(_section_points(
			float(station.get("z", 0.0)),
			float(station.get("w", 0.9)),
			float(station.get("y0", 0.18)),
			float(station.get("y1", 0.9)),
		))
	for index in sections.size() - 1:
		var a: Array = sections[index]
		var b: Array = sections[index + 1]
		for point in a.size():
			var next := (point + 1) % a.size()
			_quad(tool, a[point], b[point], b[next], a[next])
	if cap_ends:
		for which in 2:
			var section: Array = sections[0] if which == 0 else sections[sections.size() - 1]
			var centre := Vector3.ZERO
			for point: Vector3 in section:
				centre += point
			centre /= float(section.size())
			for point in section.size():
				var next := (point + 1) % section.size()
				if which == 0:
					_tri(tool, centre, section[next], section[point])
				else:
					_tri(tool, centre, section[point], section[next])
	tool.generate_normals()
	var mesh := tool.commit()
	var instance := MeshInstance3D.new()
	instance.mesh = mesh
	var source := material as StandardMaterial3D
	var material_override := StandardMaterial3D.new()
	material_override.cull_mode = BaseMaterial3D.CULL_DISABLED
	if source != null:
		material_override.albedo_color = source.albedo_color
		material_override.metallic = source.metallic
		material_override.roughness = source.roughness
		material_override.clearcoat_enabled = source.clearcoat_enabled
		material_override.clearcoat = source.clearcoat
		material_override.clearcoat_roughness = source.clearcoat_roughness
		material_override.rim_enabled = source.rim_enabled
		material_override.rim = source.rim
		material_override.transparency = source.transparency
		material_override.emission_enabled = source.emission_enabled
		material_override.emission = source.emission
		material_override.emission_energy_multiplier = source.emission_energy_multiplier
		material_override.shading_mode = source.shading_mode
	instance.material_override = material_override
	return instance


func _section_points(z: float, w: float, y0: float, y1: float) -> Array:
	var height := maxf(y1 - y0, 0.02)
	return [
		Vector3(-w * 0.78, y1, z),
		Vector3(-w, y1 - height * 0.18, z),
		Vector3(-w, y0 + height * 0.22, z),
		Vector3(-w * 0.8, y0, z),
		Vector3(w * 0.8, y0, z),
		Vector3(w, y0 + height * 0.22, z),
		Vector3(w, y1 - height * 0.18, z),
		Vector3(w * 0.78, y1, z),
	]


func _quad(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	_tri(tool, a, b, c)
	_tri(tool, a, c, d)


func _tri(tool: SurfaceTool, a: Vector3, b: Vector3, c: Vector3) -> void:
	tool.add_vertex(a)
	tool.add_vertex(b)
	tool.add_vertex(c)


func _add_box(size: Vector3, position: Vector3, material: Material, node_name: String, parent: Node3D = null) -> MeshInstance3D:
	var mesh := BoxMesh.new()
	mesh.size = size
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = material
	instance.position = position
	(body_root if parent == null else parent).add_child(instance)
	return instance


# --- Variant specifications --------------------------------------------------

func _spec_for(id: String) -> Dictionary:
	match id:
		"nganya":
			return _nganya_spec()
		"safari":
			return _safari_spec()
		_:
			return _rally_spec()


func _rally_spec() -> Dictionary:
	return {
		"wheel_radius": 0.35,
		"wheel_width": 0.3,
		"track_half": 0.93,
		"wheel_front_z": -1.38,
		"wheel_rear_z": 1.42,
		"stations": [
			{"z": -2.12, "w": 0.62, "y0": 0.28, "y1": 0.62},
			{"z": -1.86, "w": 0.82, "y0": 0.24, "y1": 0.72},
			{"z": -1.2, "w": 0.96, "y0": 0.22, "y1": 0.8},
			{"z": -0.3, "w": 0.98, "y0": 0.22, "y1": 0.86},
			{"z": 0.7, "w": 0.99, "y0": 0.22, "y1": 0.9},
			{"z": 1.55, "w": 0.96, "y0": 0.24, "y1": 0.88},
			{"z": 2.02, "w": 0.82, "y0": 0.28, "y1": 0.78},
			{"z": 2.16, "w": 0.68, "y0": 0.3, "y1": 0.7},
		],
		"cabin": [
			{"z": -0.78, "w": 0.72, "y0": 0.86, "y1": 1.0},
			{"z": -0.28, "w": 0.8, "y0": 0.88, "y1": 1.36},
			{"z": 0.62, "w": 0.82, "y0": 0.9, "y1": 1.4},
			{"z": 1.15, "w": 0.74, "y0": 0.9, "y1": 1.28},
			{"z": 1.42, "w": 0.6, "y0": 0.9, "y1": 1.02},
		],
		"roof_panel": {"w": 1.3, "d": 1.4, "y": 1.4, "z": 0.18},
	}


func _nganya_spec() -> Dictionary:
	return {
		"wheel_radius": 0.39,
		"wheel_width": 0.34,
		"track_half": 1.0,
		"wheel_front_z": -1.6,
		"wheel_rear_z": 1.72,
		"stations": [
			{"z": -2.45, "w": 0.78, "y0": 0.3, "y1": 0.78},
			{"z": -2.2, "w": 0.95, "y0": 0.26, "y1": 0.9},
			{"z": -1.55, "w": 1.0, "y0": 0.24, "y1": 1.0},
			{"z": 0.0, "w": 1.02, "y0": 0.24, "y1": 1.12},
			{"z": 1.7, "w": 1.0, "y0": 0.24, "y1": 1.12},
			{"z": 2.3, "w": 0.94, "y0": 0.28, "y1": 1.02},
			{"z": 2.47, "w": 0.8, "y0": 0.3, "y1": 0.9},
		],
		"cabin": [
			{"z": -1.3, "w": 0.9, "y0": 1.08, "y1": 1.5},
			{"z": -0.4, "w": 0.94, "y0": 1.1, "y1": 1.82},
			{"z": 1.2, "w": 0.94, "y0": 1.1, "y1": 1.84},
			{"z": 2.05, "w": 0.88, "y0": 1.08, "y1": 1.6},
		],
		"roof_panel": {"w": 1.34, "d": 2.5, "y": 1.83, "z": 0.3},
	}


func _safari_spec() -> Dictionary:
	return {
		"wheel_radius": 0.38,
		"wheel_width": 0.32,
		"track_half": 0.98,
		"wheel_front_z": -1.5,
		"wheel_rear_z": 1.55,
		"stations": [
			{"z": -2.3, "w": 0.7, "y0": 0.3, "y1": 0.74},
			{"z": -2.05, "w": 0.9, "y0": 0.26, "y1": 0.84},
			{"z": -1.35, "w": 0.99, "y0": 0.24, "y1": 0.92},
			{"z": -0.2, "w": 1.01, "y0": 0.24, "y1": 0.98},
			{"z": 1.3, "w": 1.0, "y0": 0.24, "y1": 0.98},
			{"z": 2.15, "w": 0.9, "y0": 0.28, "y1": 0.88},
			{"z": 2.32, "w": 0.72, "y0": 0.32, "y1": 0.8},
		],
		"cabin": [
			{"z": -0.9, "w": 0.78, "y0": 0.96, "y1": 1.12},
			{"z": -0.35, "w": 0.86, "y0": 0.96, "y1": 1.5},
			{"z": 0.8, "w": 0.88, "y0": 0.98, "y1": 1.54},
			{"z": 1.45, "w": 0.8, "y0": 0.98, "y1": 1.32},
			{"z": 1.68, "w": 0.66, "y0": 0.98, "y1": 1.08},
		],
		"roof_panel": {"w": 1.32, "d": 1.8, "y": 1.55, "z": 0.35},
	}
