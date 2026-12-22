class_name LiveBox
extends VBoxContainer
## Base of the 1.0 cards and pages. A page builds its nodes in build() and
## registers small update functions with live(); those run about twice a
## second while the page is visible. The nodes are rebuilt when the company's
## structure changes (empire_changed, level_up, ...), when the language
## changes, or when the page is shown after a change it slept through.

const REFRESH_S := 0.5

var _live: Array[Callable] = []
var _timer := 0.0
var _dirty := true
var _queued := false
## Kinds of empire_changed that rebuild this page; empty = all.
var rebuild_on: Array[String] = []


func _init(separation: int = 14) -> void:
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	add_theme_constant_override("separation", separation)


func _ready() -> void:
	GameManager.empire_changed.connect(func(what: String) -> void:
		if rebuild_on.is_empty() or what in rebuild_on:
			mark_dirty())
	GameManager.level_up.connect(func(_r: Dictionary) -> void: mark_dirty())
	GameManager.stage_unlocked.connect(func(_n: int) -> void: mark_dirty())
	GameManager.game_started.connect(mark_dirty)
	GameManager.prestige_done.connect(func(_p: int) -> void: mark_dirty())
	visibility_changed.connect(_on_shown)
	_on_shown()


func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSLATION_CHANGED and is_node_ready():
		mark_dirty()


## Override: create the children.
func build() -> void:
	pass


## Registers an update that runs now and then while visible.
func live(fn: Callable) -> void:
	_live.append(fn)


func mark_dirty() -> void:
	_dirty = true
	_on_shown()


func _on_shown() -> void:
	if _dirty and not _queued and is_node_ready() and is_visible_in_tree():
		_queued = true
		_rebuild_later.call_deferred()


## Rebuilding waits for the end of the frame: the change may come from a
## button of this very page.
func _rebuild_later() -> void:
	_queued = false
	if _dirty and is_visible_in_tree():
		rebuild()


func rebuild() -> void:
	_dirty = false
	_live.clear()
	for c in get_children():
		remove_child(c)
		c.queue_free()
	build()
	refresh()


func refresh() -> void:
	for fn in _live:
		fn.call()


func _process(delta: float) -> void:
	_timer += delta
	if _timer < REFRESH_S:
		return
	_timer = 0.0
	if is_visible_in_tree():
		if _dirty:
			rebuild()
		else:
			refresh()
