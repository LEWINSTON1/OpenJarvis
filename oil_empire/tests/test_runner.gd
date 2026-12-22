extends Node
## Headless test runner. Usage:
##   godot --headless --path . res://tests/test_runner.tscn [-- --filter=<text>]
## Discovers tests/unit/test_*.gd and tests/integration/test_*.gd, runs every
## test_* method and exits with code 0 (all passed) or 1.

const DIRS: Array[String] = ["res://tests/unit", "res://tests/integration"]


## Collects script errors: Godot only prints them, and a test that breaks off
## in the middle would otherwise count as passed.
class ErrorCatcher:
	extends Logger
	var errors: Array[String] = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_SCRIPT:
			errors.append("script error: %s (%s:%d)" % [rationale if not rationale.is_empty() else code, file, line])


var _catcher := ErrorCatcher.new()


func _ready() -> void:
	OS.add_logger(_catcher)
	await get_tree().process_frame
	var code := await _run()
	get_tree().quit(code)


func _run() -> int:
	var filter := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--filter="):
			filter = arg.substr(9)
	var passed := 0
	var failed := 0
	var failed_names: Array[String] = []
	var start := Time.get_ticks_msec()
	for dir in DIRS:
		for file in _list_tests(dir):
			var script: GDScript = load(dir.path_join(file))
			if script == null or not script.can_instantiate():
				print("  [LOAD ERROR] ", file)
				failed += 1
				failed_names.append(file)
				continue
			for m in script.get_script_method_list():
				var method: String = m["name"]
				if not method.begins_with("test_"):
					continue
				var full := "%s::%s" % [file.get_basename(), method]
				if not filter.is_empty() and not full.contains(filter):
					continue
				var t: TestCase = script.new()
				t.host = self
				_catcher.errors.clear()
				await t.before_each()
				await t.call(method)
				await t.after_each()
				t.failures.append_array(_catcher.errors.duplicate())
				if t.failures.is_empty():
					passed += 1
					print("  ok    ", full)
				else:
					failed += 1
					failed_names.append(full)
					print("  FAIL  ", full)
					for f in t.failures:
						print("        - ", f)
	print("")
	print("Tests: %d passed, %d failed (%d ms)" % [passed, failed, Time.get_ticks_msec() - start])
	for n in failed_names:
		print("  failed: ", n)
	return 0 if failed == 0 and passed > 0 else 1


func _list_tests(dir: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.begins_with("test_") and f.ends_with(".gd"):
			out.append(f)
	out.sort()
	return out
