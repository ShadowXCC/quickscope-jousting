extends Node3D
## M0 boot scene. Proves the project builds, exports and runs, and reports
## the renderer it came up on so the M0 renderer decision is verifiable.

@onready var _label: Label = $UI/Label


func _ready() -> void:
	var text := "\n".join(_report())
	print(text)
	if _label != null:
		_label.text = text


func _report() -> PackedStringArray:
	return PackedStringArray([
		"%s v%s" % [
			ProjectSettings.get_setting("application/config/name", "?"),
			ProjectSettings.get_setting("application/config/version", "?"),
		],
		"M0 — setup",
		"Godot %s" % Engine.get_version_info()["string"],
		"Renderer: %s" % RenderingServer.get_current_rendering_method(),
		"GPU: %s" % RenderingServer.get_video_adapter_name(),
		"Platform: %s (%s)" % [OS.get_name(), OS.get_distribution_name()],
		"Physics tick: %d Hz" % Engine.physics_ticks_per_second,
	])


func _unhandled_key_input(event: InputEvent) -> void:
	if event.is_action_pressed(&"ui_cancel"):
		get_tree().quit()
