class_name TouchArea
extends Control
## Transparent layer over the full-screen world: tells a tap from a swipe
## up or down. Sideways swipes belong to the WorldWindow (panning).

signal tapped(at: Vector2)
signal swiped(up: bool)

const TAP := 16.0
const SWIPE := 70.0
var _from := Vector2.ZERO
var _down := false


func _init() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)


func _gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_down = true
			_from = event.position
		elif _down:
			_down = false
			var d: Vector2 = event.position - _from
			if d.length() < TAP:
				tapped.emit(event.position)
			elif absf(d.y) > SWIPE and absf(d.y) > absf(d.x):
				swiped.emit(d.y < 0.0)
