class_name UiTicks
extends Control

## Thin tick ruler drawn over the nitro bar. Purely decorative — the bar itself
## remains a real ProgressBar, so gameplay and tests read the same value.

@export var ticks: int = 12
@export var tint: Color = Color(1, 1, 1, 0.18)
@export var major_every: int = 4


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	resized.connect(queue_redraw)


func _draw() -> void:
	if ticks < 2 or size.x <= 1.0:
		return
	for index in ticks + 1:
		var x := size.x * float(index) / float(ticks)
		var major := index % maxi(major_every, 1) == 0
		var height := size.y * (0.75 if major else 0.4)
		var width := 1.6 if major else 1.0
		draw_line(Vector2(x, size.y - height), Vector2(x, size.y), tint, width)
