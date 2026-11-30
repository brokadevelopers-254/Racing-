class_name TrafficManager
extends Node3D

## Pooled traffic: a fixed agent pool spread across the streets, updated every
## other physics tick with distance culling. No rigid bodies, no per-frame node
## allocation. Free-drive Gate 4 adds signals, following distance and matatu /
## boda-boda behaviour on top of this pool.

const MAX_ACTIVE := 24
const CULL_DISTANCE := 190.0

var _agents: Array[TrafficVehicleController] = []
var _player: Node3D
var _tick: int = 0
var _active: bool = false


func setup(track: Dictionary, player: Node3D) -> void:
	_player = player
	var streets: Array = track.get("streets", [])
	if streets.is_empty():
		return
	for index in MAX_ACTIVE:
		var street: Dictionary = streets[index % streets.size()]
		var agent := TrafficVehicleController.new()
		agent.name = "Traffic_%02d" % index
		var body := MeshInstance3D.new()
		body.name = "Body"
		var mesh := BoxMesh.new()
		mesh.size = Vector3(2.0, 1.4, 4.2)
		body.mesh = mesh
		agent.add_child(body)
		add_child(agent)
		var progress := float(index) / float(MAX_ACTIVE)
		agent.configure(street, progress * 240.0, -1 if index % 2 == 0 else 1, _kind_for(index))
		_agents.append(agent)
	_active = true


func _physics_process(delta: float) -> void:
	if not _active:
		return
	_tick += 1
	if _tick % 2 != 0:
		return
	var player_position := _player.global_position if _player != null else Vector3.ZERO
	for agent: TrafficVehicleController in _agents:
		var distance := agent.global_position.distance_to(player_position)
		agent.visible = distance <= CULL_DISTANCE
		if agent.visible:
			agent.advance(delta * 2.0, 1.0)


func _kind_for(index: int) -> String:
	if index % 7 == 0:
		return "matatu"
	if index % 11 == 0:
		return "boda"
	return "car"


func active_agent_count() -> int:
	var count := 0
	for agent: TrafficVehicleController in _agents:
		if agent.visible:
			count += 1
	return count
