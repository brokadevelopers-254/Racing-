extends SceneTree

## Headless test entry point:
##   godot --headless --path GodotProject --script res://tests/run_tests.gd
## Exits non-zero when any check fails, so CI can gate on it.

const SUITES: Array[String] = [
	"res://tests/test_track_data.gd",
	"res://tests/test_race_rules.gd",
	"res://tests/test_vehicle_rules.gd",
	"res://tests/test_handling.gd",
	"res://tests/test_drift_system.gd",
	"res://tests/test_camera_rules.gd",
	"res://tests/test_mobile_layout.gd",
	"res://tests/test_art_assets.gd",
	"res://tests/test_vehicle_lod.gd",
	"res://tests/test_audio_assets.gd",
	"res://tests/test_graphics_profiles.gd",
	"res://tests/test_world_environment.gd",
	"res://tests/test_interface.gd",
	"res://tests/test_gate3_gameplay.gd",
]


func _initialize() -> void:
	var total_checks := 0
	var total_failures := 0
	var failed_suites := 0

	for path: String in SUITES:
		var script: GDScript = load(path) as GDScript
		if script == null:
			printerr("FAIL  could not load suite %s" % path)
			total_failures += 1
			failed_suites += 1
			continue
		var suite: MigrationTestCase = script.new()
		suite.run()
		total_checks += suite.checks
		if suite.failures.is_empty():
			print("PASS  %s (%d checks)" % [suite.suite_name(), suite.checks])
		else:
			failed_suites += 1
			total_failures += suite.failures.size()
			printerr("FAIL  %s (%d of %d checks failed)" % [
				suite.suite_name(), suite.failures.size(), suite.checks,
			])
			for failure: String in suite.failures:
				printerr("        %s" % failure)

	print("")
	print("%d checks, %d failed, %d of %d suites failing" % [
		total_checks, total_failures, failed_suites, SUITES.size(),
	])
	if total_checks == 0:
		printerr("No checks ran: the test runner is not actually testing anything.")
		quit(1)
		return
	quit(0 if total_failures == 0 else 1)
