class_name PedestrianManager
extends Node3D

## Pooled Nairobi CBD pedestrians walking along cabro pavements near KICC,
## Kenyatta Avenue, Parliament, Uhuru Park, Moi Avenue, and Afya Centre.

const CORRIDORS: Array[Dictionary] = [
	{"axis": "ew", "coord": -48.0, "min": -115.0, "max": 54.0},
	{"axis": "ns", "coord": -61.0, "min": -44.0, "max": 36.0},
	{"axis": "ns", "coord": 22.0, "min": -44.0, "max": 36.0},
	{"axis": "ew", "coord": 44.0, "min": -110.0, "max": 95.0},
	{"axis": "ns", "coord": 76.0, "min": -110.0, "max": 80.0},
	{"axis": "ns", "coord": -128.0, "min": -80.0, "max": 90.0},
	{"axis": "ew", "coord": 72.0, "min": 115.0, "max": 185.0},
]

const SHIRT_COLORS: Array[Color] = [
	Color(0.95, 0.54, 0.14),
	Color(0.14, 0.56, 0.82),
	Color(0.18, 0.65, 0.42),
	Color(0.84, 0.24, 0.24),
	Color(0.92, 0.86, 0.72),
	Color(0.58, 0.36, 0.78),
]

const MAX_PEDESTRIANS := 36
const CULL_DISTANCE := 150.0

var _agents: Array[Dictionary] = []
var _player: Node3D
var _tick: int = 0


func setup(player: Node3D) -> void:
	_player = player
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261202
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.15
	head_mesh.height = 0.30
	var torso_mesh := BoxMesh.new()
	torso_mesh.size = Vector3(0.42, 0.62, 0.24)
	var leg_mesh := BoxMesh.new()
	leg_mesh.size = Vector3(0.16, 0.68, 0.18)

	var skin_mat := StandardMaterial3D.new()
	skin_mat.albedo_color = Color(0.28, 0.17, 0.12)
	skin_mat.roughness = 0.8
	var pants_mat := StandardMaterial3D.new()
	pants_mat.albedo_color = Color(0.14, 0.16, 0.20)
	pants_mat.roughness = 0.85

	var shirt_mats: Array[StandardMaterial3D] = []
	for c: Color in SHIRT_COLORS:
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.75
		shirt_mats.append(m)

	for i in MAX_PEDESTRIANS:
		var cor: Dictionary = CORRIDORS[i % CORRIDORS.size()]
		var root := Node3D.new()
		root.name = "Ped_%02d" % i

		var head := MeshInstance3D.new()
		head.mesh = head_mesh
		head.material_override = skin_mat
		head.position = Vector3(0.0, 1.54, 0.0)
		root.add_child(head)

		var torso := MeshInstance3D.new()
		torso.mesh = torso_mesh
		torso.material_override = shirt_mats[i % shirt_mats.size()]
		torso.position = Vector3(0.0, 1.06, 0.0)
		root.add_child(torso)

		var leg_l := MeshInstance3D.new()
		leg_l.mesh = leg_mesh
		leg_l.material_override = pants_mat
		leg_l.position = Vector3(-0.11, 0.36, 0.0)
		root.add_child(leg_l)

		var leg_r := MeshInstance3D.new()
		leg_r.mesh = leg_mesh
		leg_r.material_override = pants_mat
		leg_r.position = Vector3(0.11, 0.36, 0.0)
		root.add_child(leg_r)

		add_child(root)
		var min_b := float(cor["min"])
		var max_b := float(cor["max"])
		var pos_along := rng.randf_range(min_b, max_b)
		var dir := 1.0 if i % 2 == 0 else -1.0
		var dodge := rng.randf_range(-1.4, 1.4)
		_agents.append({
			"node": root,
			"leg_l": leg_l,
			"leg_r": leg_r,
			"axis": str(cor["axis"]),
			"coord": float(cor["coord"]) + dodge,
			"min": min_b,
			"max": max_b,
			"along": pos_along,
			"dir": dir,
			"speed": rng.randf_range(1.3, 2.1),
			"phase": rng.randf_range(0.0, TAU),
		})


func _physics_process(delta: float) -> void:
	_tick += 1
	if _tick % 2 != 0:
		return
	var dt := delta * 2.0
	var p_pos := _player.global_position if _player != null else Vector3.ZERO
	for ag: Dictionary in _agents:
		var node: Node3D = ag["node"]
		var along := float(ag["along"]) + float(ag["speed"]) * float(ag["dir"]) * dt
		if along > float(ag["max"]):
			along = float(ag["max"])
			ag["dir"] = -1.0
		elif along < float(ag["min"]):
			along = float(ag["min"])
			ag["dir"] = 1.0
		ag["along"] = along
		if str(ag["axis"]) == "ns":
			node.global_position = Vector3(float(ag["coord"]), 0.18, along)
			node.rotation.y = 0.0 if float(ag["dir"]) < 0.0 else PI
		else:
			node.global_position = Vector3(along, 0.18, float(ag["coord"]))
			node.rotation.y = -PI * 0.5 if float(ag["dir"]) > 0.0 else PI * 0.5
		var vis := node.global_position.distance_to(p_pos) <= CULL_DISTANCE
		node.visible = vis
		if vis:
			var ph := float(ag["phase"]) + dt * 7.5
			ag["phase"] = ph
			var swing := sin(ph) * 0.42
			(ag["leg_l"] as Node3D).rotation.x = swing
			(ag["leg_r"] as Node3D).rotation.x = -swing
