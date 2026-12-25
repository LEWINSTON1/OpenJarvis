class_name TestCase
extends RefCounted
## Minimal assertion base class for the project's test runner.
## Test methods are named test_*; they may use `await` (e.g. for frames).

var failures: Array[String] = []
## Set by the runner: the scene-tree node tests can attach nodes to.
var host: Node


func before_each() -> void:
	pass


func after_each() -> void:
	pass


func fail(msg: String) -> void:
	failures.append(msg)


func assert_true(cond: bool, msg: String = "expected true") -> void:
	if not cond:
		fail(msg)


func assert_false(cond: bool, msg: String = "expected false") -> void:
	if cond:
		fail(msg)


func assert_eq(actual: Variant, expected: Variant, msg: String = "") -> void:
	if typeof(actual) != typeof(expected) and not (_is_num(actual) and _is_num(expected)):
		fail("%s: expected %s (%s), got %s (%s)" % [msg, expected, type_string(typeof(expected)), actual, type_string(typeof(actual))])
	elif actual != expected:
		fail("%s: expected %s, got %s" % [msg, expected, actual])


func assert_almost(actual: float, expected: float, eps: float = 0.0001, msg: String = "") -> void:
	if not is_finite(actual) or absf(actual - expected) > eps:
		fail("%s: expected %f ± %f, got %f" % [msg, expected, eps, actual])


func assert_ge(actual: float, minimum: float, msg: String = "") -> void:
	if not (actual >= minimum):
		fail("%s: expected >= %f, got %f" % [msg, minimum, actual])


func assert_gt(actual: float, minimum: float, msg: String = "") -> void:
	if not (actual > minimum):
		fail("%s: expected > %f, got %f" % [msg, minimum, actual])


func assert_le(actual: float, maximum: float, msg: String = "") -> void:
	if not (actual <= maximum):
		fail("%s: expected <= %f, got %f" % [msg, maximum, actual])


func wait_frames(n: int) -> void:
	for i in n:
		await host.get_tree().process_frame


func wait_seconds(s: float) -> void:
	await host.get_tree().create_timer(s).timeout


static func _is_num(v: Variant) -> bool:
	return v is int or v is float


## Skips the 1.0 intro and gives the player a level high enough for every
## feature, so a flow test can reach the system it is about (the stages still
## gate it). Closes the intro if it is open.
func veteran(main: Control = null, level: int = 25) -> void:
	var st: GameState = GameManager.state
	st.player["intro_done"] = true
	st.profile["done"] = true
	st.profile["name"] = "Tester"
	st.player["seen_features"] = ["guide"]
	st.player["level"] = level
	st.player["bonus_xp"] = Player.xp_for(GameManager.config, level)
	GameManager.refresh_modifiers()
	if main:
		main._waiting.clear()
		var top: Control = main.top_dialog()
		if top:
			top.free()
		main._refresh_nav()
