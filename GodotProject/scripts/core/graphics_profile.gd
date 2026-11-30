class_name GraphicsProfileService
extends Node

## Autoload: applies the Low / Medium / High graphics profile to the running
## Mobile renderer. Everything it touches is a documented Godot knob (viewport
## MSAA, 3D resolution scale, shadow atlas size, mesh LOD threshold) — no Unreal
## concepts are simulated and nothing switches the rendering method.
##
## Profiles are conservative on Low so the world still looks coherent: the same
## materials, the same colour grading, only cheaper shadows and resolution.

const QUALITIES: Array[String] = ["low", "medium", "high"]

var current_quality: String = "high"


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	if SettingsManager != null:
		SettingsManager.settings_changed.connect(_on_setting_changed)
	apply(SettingsManager.graphics_quality() if SettingsManager != null else "high")


func _on_setting_changed(key: String, value: Variant) -> void:
	if key == "graphics_quality":
		apply(str(value))


func apply(quality: String) -> void:
	current_quality = quality if QUALITIES.has(quality) else "high"
	var viewport := get_viewport()
	if viewport == null:
		return
	match current_quality:
		"low":
			RenderingServer.directional_shadow_atlas_set_size(512, true)
			viewport.msaa_3d = Viewport.MSAA_DISABLED
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			viewport.scaling_3d_scale = 0.8
			viewport.mesh_lod_threshold = 3.0
		"medium":
			RenderingServer.directional_shadow_atlas_set_size(1024, true)
			viewport.msaa_3d = Viewport.MSAA_2X
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			viewport.scaling_3d_scale = 1.0
			viewport.mesh_lod_threshold = 1.5
		_:
			RenderingServer.directional_shadow_atlas_set_size(2048, true)
			viewport.msaa_3d = Viewport.MSAA_4X
			viewport.screen_space_aa = Viewport.SCREEN_SPACE_AA_FXAA
			viewport.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
			viewport.scaling_3d_scale = 1.0
			viewport.mesh_lod_threshold = 1.0


## Shadow-casting props are toggled by the world builder; Low keeps only the
## hero landmarks casting shadows so the frame budget stays predictable.
func prop_shadows_enabled() -> bool:
	return current_quality != "low"


## Draw distance for decorative props (street furniture, trees, distant blocks).
func prop_view_distance() -> float:
	match current_quality:
		"low":
			return 140.0
		"medium":
			return 220.0
		_:
			return 320.0


func describe() -> Dictionary:
	var viewport := get_viewport()
	return {
		"quality": current_quality,
		"msaa": viewport.msaa_3d if viewport != null else 0,
		"resolution_scale": viewport.scaling_3d_scale if viewport != null else 1.0,
		"prop_shadows": prop_shadows_enabled(),
		"view_distance": prop_view_distance(),
	}
