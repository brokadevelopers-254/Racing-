class_name VehicleArt
extends RefCounted

## Shared runtime access to the Gate 2.5 GLB vehicle art.
##
## The gameplay car, the garage showroom and the main menu all instantiate the
## exact same models through this helper, so what the player admires in the
## garage is literally the mesh that races. If an asset is missing or fails to
## load, callers fall back to the procedural shell in StylizedVehicle instead of
## spawning an empty car.

const MANIFEST_PATH := "res://data/vehicle_art.json"

static var _manifest: Dictionary = {}
## Imported GLB scenes, keyed by path. Every LOD switch reuses the parsed
## resource instead of hitting the filesystem again.
static var _packed_cache: Dictionary = {}
## Incremented only on a real disk/ResourceLoader hit; the LOD regression suite
## asserts it stops growing once a model is cached.
static var scene_load_count: int = 0


static func manifest() -> Dictionary:
	if _manifest.is_empty():
		_manifest = _read_manifest()
	return _manifest


static func _read_manifest() -> Dictionary:
	if not FileAccess.file_exists(MANIFEST_PATH):
		push_warning("vehicle_art.json missing; falling back to procedural vehicles.")
		return {"vehicles": []}
	var file := FileAccess.open(MANIFEST_PATH, FileAccess.READ)
	if file == null:
		return {"vehicles": []}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	if not parsed is Dictionary or not (parsed as Dictionary).get("vehicles", []) is Array:
		push_warning("vehicle_art.json is malformed; falling back to procedural vehicles.")
		return {"vehicles": []}
	return parsed


static func entry(vehicle_id: String) -> Dictionary:
	for item: Variant in manifest().get("vehicles", []):
		var record: Dictionary = item
		if str(record.get("id", "")) == vehicle_id:
			return record
	return {}


## Palette entry `index` for a vehicle, or a transparent colour when the index
## is out of range / the asset manifest has no palette (factory paint).
static func paint_color(vehicle_id: String, index: int) -> Color:
	var paints: Array = entry(vehicle_id).get("paints", [])
	if index <= 0 or index >= paints.size():
		return Color(0, 0, 0, 0)
	var paint: Dictionary = paints[index]
	return Color.html(str(paint.get("hex", "#ffffff")))


static func paint_name(vehicle_id: String, index: int) -> String:
	var paints: Array = entry(vehicle_id).get("paints", [])
	if index < 0 or index >= paints.size():
		return ""
	var paint: Dictionary = paints[index]
	return str(paint.get("name", ""))


static func model_path(vehicle_id: String, lod: int = 0) -> String:
	var record := entry(vehicle_id)
	for item: Variant in record.get("models", []):
		var model: Dictionary = item
		if int(model.get("lod", -1)) == lod:
			return str(model.get("path", ""))
	return ""


## Every LOD the vehicle ships, ascending. Empty when the manifest is missing.
static func available_lods(vehicle_id: String) -> Array[int]:
	var lods: Array[int] = []
	for item: Variant in entry(vehicle_id).get("models", []):
		var model: Dictionary = item
		lods.append(int(model.get("lod", 0)))
	lods.sort()
	return lods


static func cached_scene(path: String) -> PackedScene:
	if _packed_cache.has(path):
		return _packed_cache[path]
	if not ResourceLoader.exists(path):
		push_warning("Vehicle art %s is referenced but not imported." % path)
		return null
	var packed := load(path) as PackedScene
	if packed == null:
		push_warning("Vehicle art %s failed to load." % path)
		return null
	scene_load_count += 1
	_packed_cache[path] = packed
	return packed


## Instantiates a specific LOD (default 0) for a vehicle. Returns null when the
## asset is absent or unreadable, which every caller treats as "use the fallback".
static func instantiate(vehicle_id: String, lod: int = 0) -> Node3D:
	var path := model_path(vehicle_id, lod)
	if path.is_empty():
		return null
	var packed := cached_scene(path)
	if packed == null:
		return null
	var scene: Node = packed.instantiate()
	var root := scene as Node3D
	if root == null:
		if scene != null:
			scene.queue_free()
		return null
	return root


## Scene-graph name of the four wheel nodes emitted by the asset pipeline.
static func wheel_nodes(root: Node3D) -> Array[Node3D]:
	var wheels: Array[Node3D] = []
	for name: String in ["wheel_FL", "wheel_FR", "wheel_RL", "wheel_RR"]:
		var node := root.find_child(name, true, false) as Node3D
		if node != null:
			wheels.append(node)
	return wheels


static func marker(root: Node3D, base_name: String) -> Array[Vector3]:
	var points: Array[Vector3] = []
	for child: Node in root.find_children(base_name + "*", "", true, false):
		var node := child as Node3D
		if node != null:
			points.append(node.position)
	points.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x)
	return points


## Collects mesh surfaces whose material is named `paint...` so paint selection
## can re-tint an imported car without re-authoring the asset.
static func paint_surfaces(root: Node3D, include_accents: bool = false) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for child: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if material == null:
				continue
			var material_name := material.resource_name
			if material_name == "paint" or (include_accents and material_name == "paint_accent"):
				found.append({
					"instance": instance,
					"surface": surface,
					"material": material,
					"name": material_name,
				})
	return found


static func surface_material(instance: MeshInstance3D, surface: int) -> StandardMaterial3D:
	var override := instance.get_surface_override_material(surface) as StandardMaterial3D
	if override != null:
		return override
	if instance.mesh == null:
		return null
	return instance.mesh.surface_get_material(surface) as StandardMaterial3D


## Every imported surface whose material name starts with `prefix` (lamp_tail,
## lamp_lens, glass ...). Used for brake lights and window tinting.
static func surfaces_named(root: Node3D, prefix: String) -> Array[Dictionary]:
	var found: Array[Dictionary] = []
	for child: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		for surface in instance.mesh.get_surface_count():
			var material := instance.mesh.surface_get_material(surface) as StandardMaterial3D
			if material != null and material.resource_name.begins_with(prefix):
				found.append({"instance": instance, "surface": surface, "material": material})
	return found


static func triangle_count(root: Node) -> int:
	var total := 0
	for child: Node in root.find_children("*", "MeshInstance3D", true, false):
		var instance := child as MeshInstance3D
		if instance == null or instance.mesh == null:
			continue
		for surface in instance.mesh.get_surface_count():
			var arrays := instance.mesh.surface_get_arrays(surface)
			var indices: Variant = arrays[Mesh.ARRAY_INDEX]
			if indices is PackedInt32Array and (indices as PackedInt32Array).size() > 0:
				total += (indices as PackedInt32Array).size() / 3
			else:
				var vertices: Variant = arrays[Mesh.ARRAY_VERTEX]
				if vertices is PackedVector3Array:
					total += (vertices as PackedVector3Array).size() / 3
	return total
