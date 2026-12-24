class_name NameField
extends LineEdit
## A text field that opens the phone's own keyboard when it is tapped.
##
## Android: the engine asks for the keyboard on every tap by itself (not when
## a hardware keyboard is connected, as on most emulators).
##
## Browser: phones open the keyboard only for a real element touched by the
## finger. The page (tools/web/pe_page.js) keeps an <input> exactly over this
## field; both hold the same text.

var _page: JavaScriptObject
var _on_text: JavaScriptObject
var _on_done: JavaScriptObject
var _placed := ""


func _init() -> void:
	select_all_on_focus = false
	context_menu_enabled = true
	keep_editing_on_text_submit = false
	virtual_keyboard_enabled = true
	virtual_keyboard_show_on_focus = true


func _ready() -> void:
	text_submitted.connect(func(_t: String) -> void: done())
	if not OS.has_feature("web"):
		set_process(false)
		return
	_page = JavaScriptBridge.get_interface("peInput")
	if _page == null:
		set_process(false)
		return
	virtual_keyboard_enabled = false
	_on_text = JavaScriptBridge.create_callback(func(a: Array) -> void: _typed(str(a[0])))
	_on_done = JavaScriptBridge.create_callback(func(a: Array) -> void: _typed(str(a[0])))
	_page.listen(_on_text, _on_done)


## Closes the keyboard and keeps the text.
func done() -> void:
	release_focus()
	if DisplayServer.has_feature(DisplayServer.FEATURE_VIRTUAL_KEYBOARD) and not OS.has_feature("web"):
		DisplayServer.virtual_keyboard_hide()


func _typed(t: String) -> void:
	if t != text:
		text = t
		text_changed.emit(t)


# --- Browser: keep the page's field over this one ------------------------------

func _process(_delta: float) -> void:
	var view := get_viewport_rect().size
	var r := get_global_rect()
	if not _reachable(r):
		if _placed != "":
			_placed = ""
			_page.hide()
		return
	var key := "%s %s %s" % [r, view, DisplayServer.window_get_size()]
	if key != _placed:
		_placed = key
		_page.place(r.position.x / view.x, r.position.y / view.y, r.size.x / view.x, r.size.y / view.y, max_length, tr(placeholder_text))
	_page.text(text)


## In sight, inside its scroll area and under no other window.
func _reachable(r: Rect2) -> bool:
	if not is_visible_in_tree() or modulate.a < 0.5:
		return false
	for w in get_tree().get_nodes_in_group(TouchScroll.MODAL_GROUP):
		if w is CanvasItem and w.is_visible_in_tree() and not w.is_queued_for_deletion() and not w.is_ancestor_of(self) and w.is_greater_than(self):
			return false
	var p := get_parent()
	while p:
		if p is ScrollContainer and not (p as Control).get_global_rect().grow(4.0).encloses(r):
			return false
		p = p.get_parent()
	return true


func _exit_tree() -> void:
	if _page and _placed != "":
		_page.hide()
