extends MigrationTestCase

## Gate 2.5 audio asset suite: every manifest entry resolves to a real imported
## OGG, the required gameplay/UI/city categories exist, loop flags are sane and
## the bus layout the manager builds matches the manifest. Also asserts the
## manager's own path conventions (play_ui("click") -> res://.../ui/click.ogg).

const REQUIRED_CATEGORIES: Array[String] = [
	"vehicle_engine", "vehicle_turbo", "vehicle_tyre", "vehicle_nitro", "vehicle_wind", "vehicle_impact",
	"ambience", "ui", "music", "race_cue",
]
const ALLOWED_CATEGORIES: Array[String] = [
	"vehicle_engine", "vehicle_turbo", "vehicle_tyre", "vehicle_nitro", "vehicle_wind", "vehicle_impact",
	"vehicle_surface", "vehicle_drivetrain", "ambience", "ui", "music", "race_cue",
]
const LOOPING_CATEGORIES: Array[String] = ["vehicle_engine", "ambience", "music", "vehicle_tyre", "vehicle_wind", "vehicle_turbo"]
const ONE_SHOT_CATEGORIES: Array[String] = ["ui", "vehicle_impact", "race_cue", "vehicle_nitro", "vehicle_surface", "vehicle_drivetrain"]


func suite_name() -> String:
	return "gate 2.5 audio assets"


func run() -> void:
	var data := TrackDataLoader._read_json(AudioManagerService.MANIFEST_PATH)
	check(not data.is_empty(), "data/audio_manifest.json is readable")
	if data.is_empty():
		return
	check_equal(int(data.get("schema_version", 0)), 1, "audio manifest schema version is 1")
	check(str(data.get("licence", "")).length() > 20, "audio manifest records a licence")
	check(str(data.get("provenance", "")).length() > 20, "audio manifest records provenance")
	check_equal(int(data.get("sample_rate", 0)), 44100, "audio assets share the 44.1 kHz sample rate")

	var buses: Array = data.get("bus_layout", [])
	for bus: Variant in ["Master", "Music", "Vehicle", "Effects", "Ambience", "UI"]:
		check(bus in buses, "manifest bus layout contains '%s'" % bus)
	for bus: String in AudioManagerService.BUSES:
		check(bus in buses, "manager bus '%s' exists in the manifest layout" % bus)

	var assets: Array = data.get("assets", [])
	check(assets.size() >= 20, "at least twenty audio assets are shipped (%d)" % assets.size())

	var categories := PackedStringArray()
	var total_bytes := 0
	var paths := PackedStringArray()
	for item: Variant in assets:
		var record: Dictionary = item
		var path := str(record.get("path", ""))
		paths.append(path)
		var category := str(record.get("category", ""))
		categories.append(category)
		check(path.begins_with("res://assets/audio/"), "asset path is inside the audio folder: %s" % path)
		check(path.ends_with(".ogg"), "asset is OGG Vorbis: %s" % path)
		check(category in ALLOWED_CATEGORIES, "asset category '%s' is known (%s)" % [category, path])
		check(ResourceLoader.exists(path), "asset is imported and loadable: %s" % path)
		check(float(record.get("duration_seconds", 0.0)) > 0.05, "asset has a real duration: %s" % path)
		check(int(record.get("sample_rate", 0)) >= 44100, "asset sample rate is adequate: %s" % path)
		check(int(record.get("channels", 0)) in [1, 2], "asset is mono or stereo: %s" % path)
		check(record.get("loops") is bool, "asset declares a loop flag: %s" % path)
		check(str(record.get("licence", "")).length() > 20, "asset records its licence: %s" % path)
		check(str(record.get("source", "")).length() > 10, "asset records its source: %s" % path)
		var bytes := int(record.get("bytes", 0))
		check(bytes > 1000, "asset file is non-trivial: %s" % path)
		total_bytes += bytes

	for category: String in REQUIRED_CATEGORIES:
		check(category in categories, "shipped assets cover the '%s' category" % category)

	check_equal(_count_unique(paths), paths.size(), "no duplicate asset paths")
	check(total_bytes < 3 * 1024 * 1024, "audio budget stays under 3 MiB (%d bytes)" % total_bytes)
	check(int(data.get("total_bytes", 0)) == total_bytes, "manifest total_bytes matches the asset sum")

	# Loops must be exactly the layered/ambient beds; one-shots must not loop.
	for item: Variant in assets:
		var record: Dictionary = item
		var category := str(record.get("category", ""))
		var loops := bool(record.get("loops", false))
		if category in LOOPING_CATEGORIES:
			check(loops, "%s should loop" % str(record.get("path", "")))
		elif category in ONE_SHOT_CATEGORIES:
			check(not loops, "%s should be a one-shot" % str(record.get("path", "")))

	# Path conventions the AudioManager hardcodes.
	for sound: String in ["click", "back", "confirm"]:
		check(ResourceLoader.exists("res://assets/audio/ui/%s.ogg" % sound), "UI sound '%s' resolves" % sound)
	for vehicle_id: String in ["rally", "nganya", "safari"]:
		check(ResourceLoader.exists("res://assets/audio/engine/%s_idle.ogg" % vehicle_id), "%s idle loop exists" % vehicle_id)
		check(ResourceLoader.exists("res://assets/audio/engine/%s_load.ogg" % vehicle_id), "%s load loop exists" % vehicle_id)
	check(ResourceLoader.exists("res://assets/audio/music/menu_bed.ogg"), "menu music exists")
	check(ResourceLoader.exists("res://assets/audio/ambience/city_nairobi.ogg"), "city ambience exists")

	# No uncompressed WAVs crept in (the repo LFS-filters *.wav).
	var stray := DirAccess.get_files_at("res://assets/audio/sfx")
	for file: String in stray:
		check(not file.ends_with(".wav"), "no uncompressed WAV shipped: %s" % file)


func _count_unique(values: PackedStringArray) -> int:
	var seen := {}
	for value: String in values:
		seen[value] = true
	return seen.size()
