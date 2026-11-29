class_name MigrationTestCase
extends RefCounted

## Minimal dependency-free assertion base for the headless GDScript runner.

var failures := PackedStringArray()
var checks: int = 0


func suite_name() -> String:
	return "unnamed suite"


func run() -> void:
	check(false, "suite did not implement run()")


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append("%s :: %s" % [suite_name(), message])


func check_equal(actual: Variant, expected: Variant, message: String) -> void:
	check(actual == expected, "%s (expected %s, got %s)" % [message, str(expected), str(actual)])


func check_float(actual: float, expected: float, tolerance: float, message: String) -> void:
	check(
		is_finite(actual) and absf(actual - expected) <= tolerance,
		"%s (expected %.3f ± %.3f, got %.3f)" % [message, expected, tolerance, actual],
	)
