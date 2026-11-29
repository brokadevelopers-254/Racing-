class_name VehicleRecovery
extends RefCounted

## Track recovery: snap a car back to the nearest drivable street pose, facing a
## target (next checkpoint or chosen landmark). Port of the legacy
## findNearestStreetPose() with the same heading convention (0 = north, +Z south).

const CAR_CLEARANCE := 4.0


static func nearest_street_pose(
	track: Dictionary,
	position: Vector3,
	target: Vector3,
) -> Dictionary:
	var streets: Array = track.get("streets", [])
	if streets.is_empty():
		var spawn: Dictionary = track.get("spawn", {})
		return {
			"x": float(spawn.get("x", 0.0)),
			"z": float(spawn.get("z", 0.0)),
			"heading_rad": float(spawn.get("heading_rad", 0.0)),
		}

	var best := Vector2(float(position.x), float(position.z))
	var best_distance := INF
	for entry: Variant in streets:
		var street: Dictionary = entry
		if str(street.get("axis", "ns")) == "ns":
			var coord := float(street.get("coord", 0.0))
			var start := float(street.get("start", 0.0))
			var end := float(street.get("end", 0.0))
			var clamped_z := clampf(position.z, minf(start, end) + 12.0, maxf(start, end) - 12.0)
			var distance := Vector2(position.x - coord, position.z - clamped_z).length()
			if distance < best_distance:
				best_distance = distance
				best = Vector2(coord, clamped_z)
		else:
			var coord := float(street.get("coord", 0.0))
			var start := float(street.get("start", 0.0))
			var end := float(street.get("end", 0.0))
			var clamped_x := clampf(position.x, minf(start, end) + 12.0, maxf(start, end) - 12.0)
			var distance := Vector2(position.x - clamped_x, position.z - coord).length()
			if distance < best_distance:
				best_distance = distance
				best = Vector2(clamped_x, coord)

	# Never respawn inside a roundabout monument island.
	for entry: Variant in track.get("roundabouts", []):
		var roundabout: Dictionary = entry
		var centre := Vector2(float(roundabout.get("x", 0.0)), float(roundabout.get("z", 0.0)))
		var island := float(roundabout.get("island_radius", 0.0))
		var offset := best - centre
		var distance := offset.length()
		if distance < island + CAR_CLEARANCE:
			var direction := offset.normalized() if distance > 0.01 else Vector2.RIGHT
			best = centre + direction * (island + CAR_CLEARANCE + 1.5)

	var dx := target.x - best.x
	var dz := target.z - best.y
	var heading := atan2(dx, -dz) if absf(dx) + absf(dz) > 0.001 else 0.0
	return {"x": best.x, "z": best.y, "heading_rad": heading}
