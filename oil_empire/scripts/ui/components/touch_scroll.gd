class_name TouchScroll
extends ScrollContainer
## A vertical scroll area that follows the finger wherever the swipe starts.
##
## Godot's own drag-to-scroll only receives touches that pass through the
## content, but every card and button stops them, so on a phone a screen
## could only be scrolled from its thin side margins. This container watches
## input before the GUI does: a short tap still reaches the button under the
## finger, while a movement past DRAG_THRESHOLD becomes a scroll and the press
## on the button is cancelled, so swiping over a button never buys anything.
## Mouse events cover both phones (touch is delivered as an emulated mouse)
## and desktop drags; the wheel keeps working through the base class.

## Group of overlays (dialogs) that block scrolling of the screen beneath.
const MODAL_GROUP := &"modal"
## Movement in pixels before a touch turns into a scroll.
const DRAG_THRESHOLD := 14.0
## How fast a fling slows down (fraction of speed kept per second).
const FLING_DECAY := 0.04
const MIN_FLING_SPEED := 40.0
const MAX_FLING_SPEED := 6000.0

var _tracking := false
var _dragging := false
var _press_y := 0.0
var _press_x := 0.0
var _press_scroll := 0.0
var _last_y := 0.0
var _last_ms := 0
var _velocity := 0.0
## Set while this container injects its own events (to cancel a button press).
var _injecting := false


func _init() -> void:
	horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	set_process(false)


## True while the finger is moving the content (a press here is not a tap).
func is_dragging() -> bool:
	return _dragging


func _input(event: InputEvent) -> void:
	if _injecting or not is_visible_in_tree():
		return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		if event.pressed:
			_on_press(event.position)
		else:
			_on_release()
	elif event is InputEventMouseMotion and _tracking:
		if event.button_mask & MOUSE_BUTTON_MASK_LEFT == 0:
			_on_release()
			return
		_on_move(event.position)
	elif event is InputEventScreenDrag and _dragging:
		# The emulated mouse motion already scrolls; keep the base class from
		# scrolling a second time on the same finger.
		get_viewport().set_input_as_handled()


func _on_press(pos: Vector2) -> void:
	_velocity = 0.0
	set_process(false)
	_tracking = get_global_rect().has_point(pos) and not _modal_open()
	_dragging = false
	_press_y = pos.y
	_press_x = pos.x
	_press_scroll = scroll_vertical
	_last_y = pos.y
	_last_ms = Time.get_ticks_msec()


func _on_move(pos: Vector2) -> void:
	if not _dragging:
		var dx := absf(pos.x - _press_x)
		var dy := absf(pos.y - _press_y)
		if dx >= DRAG_THRESHOLD and dx > dy:
			# A sideways swipe (e.g. panning the 3D world) is not a scroll.
			_tracking = false
			return
		if dy < DRAG_THRESHOLD:
			return
		_dragging = true
		_cancel_press(pos)
		# Start from where the finger is now, so the content does not jump.
		_press_y = pos.y
		_press_scroll = scroll_vertical
	var now := Time.get_ticks_msec()
	var dt := maxf((now - _last_ms) / 1000.0, 0.001)
	var instant := (_last_y - pos.y) / dt
	_velocity = lerpf(_velocity, instant, 0.5)
	_last_y = pos.y
	_last_ms = now
	scroll_vertical = int(round(_press_scroll + (_press_y - pos.y)))
	get_viewport().set_input_as_handled()


func _on_release() -> void:
	if not _tracking:
		return
	_tracking = false
	if not _dragging:
		return
	_dragging = false
	# A finger that stopped before lifting does not fling.
	if Time.get_ticks_msec() - _last_ms > 120:
		_velocity = 0.0
	_velocity = clampf(_velocity, -MAX_FLING_SPEED, MAX_FLING_SPEED)
	set_process(absf(_velocity) > MIN_FLING_SPEED)
	get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	var before := scroll_vertical
	scroll_vertical = int(round(scroll_vertical + _velocity * delta))
	_velocity *= pow(FLING_DECAY, delta)
	# Stop at the ends and when slow enough.
	if absf(_velocity) < MIN_FLING_SPEED or (scroll_vertical == before and absf(_velocity * delta) >= 1.0):
		_velocity = 0.0
		set_process(false)


## Releases the button (or toggle) that received the press, away from it, so
## the GUI ends the press without activating anything.
func _cancel_press(pos: Vector2) -> void:
	var away := Vector2(-10000, -10000)
	var move := InputEventMouseMotion.new()
	move.position = away
	move.global_position = away
	move.button_mask = MOUSE_BUTTON_MASK_LEFT
	var up := InputEventMouseButton.new()
	up.button_index = MOUSE_BUTTON_LEFT
	up.pressed = false
	up.position = away
	up.global_position = away
	_injecting = true
	get_viewport().push_input(move)
	get_viewport().push_input(up)
	# Put the pointer back where the finger is, for hover state.
	var back := InputEventMouseMotion.new()
	back.position = pos
	back.global_position = pos
	get_viewport().push_input(back)
	_injecting = false


## A dialog above this area blocks it; the dialog it belongs to does not.
func _modal_open() -> bool:
	for node in get_tree().get_nodes_in_group(MODAL_GROUP):
		if node is CanvasItem and node.is_visible_in_tree() and not node.is_queued_for_deletion() \
				and not node.is_ancestor_of(self) and node.is_greater_than(self):
			return true
	return false
