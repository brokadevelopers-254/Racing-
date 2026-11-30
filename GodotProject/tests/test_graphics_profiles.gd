extends MigrationTestCase

## Gate 2.5 settings suite: graphics profiles, the persisted audio mix and the
## paint selection contract. SaveManager's sanitiser is exercised directly so the
## checks do not depend on autoloads (the runner is a bare SceneTree script).

const VOLUME_KEYS: Array[String] = [
	"master_volume", "music_volume", "vehicle_volume", "effects_volume", "ambience_volume", "ui_volume",
]


func suite_name() -> String:
	return "gate 2.5 settings"


func run() -> void:
	# --- graphics profiles ---------------------------------------------------
	var profile := GraphicsProfileService.new()
	check_equal(GraphicsProfileService.QUALITIES, ["low", "medium", "high"], "three graphics profiles exist")
	profile.current_quality = "low"
	check_equal(profile.prop_shadows_enabled(), false, "low profile disables prop shadows")
	check_float(profile.prop_view_distance(), 140.0, 0.1, "low profile shortens prop draw distance")
	profile.current_quality = "medium"
	check(profile.prop_shadows_enabled(), "medium profile keeps prop shadows")
	check_float(profile.prop_view_distance(), 220.0, 0.1, "medium profile draws 220 m of props")
	profile.current_quality = "high"
	check_float(profile.prop_view_distance(), 320.0, 0.1, "high profile draws 320 m of props")
	var described := profile.describe()
	check_equal(str(described.get("quality", "")), "high", "describe() reports the active profile")
	check(bool(described.get("prop_shadows", false)), "describe() reports prop shadows")
	profile.free()

	# --- defaults ------------------------------------------------------------
	var defaults: Dictionary = SaveManager.default_document()["settings"]
	check_equal(str(defaults.get("graphics_quality", "")), "high", "default graphics quality is high")
	for key: String in VOLUME_KEYS:
		check(defaults.has(key), "default settings persist '%s'" % key)
		check_float(float(defaults.get(key, -1.0)), 0.8, 0.35, "'%s' default is a sane mix level" % key)
	check(defaults.has("vehicle_paints"), "default settings carry the paint map")
	check(defaults.get("vehicle_paints") is Dictionary, "paint map defaults to an empty dictionary")

	# --- sanitiser: audio ----------------------------------------------------
	for key: String in VOLUME_KEYS:
		check_float(float(_sanitize(2.5, key, 0.5)), 1.0, 0.0001, "'%s' clamps above 1.0" % key)
		check_float(float(_sanitize(-3.0, key, 0.5)), 0.0, 0.0001, "'%s' clamps below 0.0" % key)
		check_float(float(_sanitize("0.35", key, 0.5)), 0.35, 0.0001, "'%s' accepts strings" % key)
		check_float(float(_sanitize(NAN, key, 0.5)), 0.5, 0.0001, "'%s' rejects NaN" % key)
		check_float(float(_sanitize(null, key, 0.5)), 0.5, 0.0001, "'%s' rejects null" % key)

	# --- sanitiser: quality --------------------------------------------------
	check_equal(str(_sanitize("low", "graphics_quality", "high")), "low", "quality accepts low")
	check_equal(str(_sanitize("medium", "graphics_quality", "high")), "medium", "quality accepts medium")
	check_equal(str(_sanitize("high", "graphics_quality", "high")), "high", "quality accepts high")
	check_equal(str(_sanitize("ultra", "graphics_quality", "medium")), "medium", "unknown quality falls back")
	check_equal(str(_sanitize(4, "graphics_quality", "high")), "high", "non-string quality falls back")

	# --- sanitiser: paint map ------------------------------------------------
	var paints: Dictionary = _sanitize({"rally": 2, "nganya": 9, "safari": -1, "bad": "x"}, "vehicle_paints", {})
	check_equal(int(paints.get("rally", -1)), 2, "paint map keeps valid indices")
	check(not paints.has("nganya"), "paint map drops out-of-range indices")
	check(not paints.has("safari"), "paint map drops negative indices")
	check_equal(int(paints.get("bad", -1)), 0, "paint map coerces numeric strings")
	check((_sanitize("not a dictionary", "vehicle_paints", {}) as Dictionary).is_empty(), "paint map rejects junk")

	# --- sanitiser: frame cap ------------------------------------------------
	check_equal(int(_sanitize(30, "target_fps", 60)), 30, "frame cap accepts 30")
	check_equal(int(_sanitize(60, "target_fps", 30)), 60, "frame cap accepts 60")
	check_equal(int(_sanitize(45, "target_fps", 60)), 60, "frame cap rejects 45")


func _sanitize(raw: Variant, key: String, fallback: Variant) -> Variant:
	return SaveManager._sanitize_setting(key, raw, fallback)
