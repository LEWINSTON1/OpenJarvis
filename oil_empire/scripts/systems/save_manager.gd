extends Node
## Autoload "SaveManager": durable local persistence.
##
## Write procedure (never destroys a valid save):
##   1. encode the state and write it to <save>.tmp
##   2. read the temp file back and verify it decodes
##   3. copy the current valid main save to <save>.bak
##   4. rename the temp file over the main save (atomic on Linux/Android)
## Load procedure: main save -> backup -> none. A damaged main file is
## quarantined as <save>.corrupt-<time> before it can ever be overwritten.

signal saved(unix_time: int)
signal save_failed(error: String)

const DEFAULT_DIR := "user://"
const FILE_NAME := "oil_empire_save.json"

var save_dir := DEFAULT_DIR
## Set when the stored save comes from a newer game version: writing would
## destroy data this build cannot read, so all writes are refused.
var writes_blocked := false
var last_save_unix := 0


func main_path() -> String:
	return save_dir.path_join(FILE_NAME)


func backup_path() -> String:
	return main_path() + ".bak"


func temp_path() -> String:
	return main_path() + ".tmp"


func has_save() -> bool:
	return FileAccess.file_exists(main_path()) or FileAccess.file_exists(backup_path())


func save_game(payload: Dictionary) -> bool:
	if writes_blocked:
		save_failed.emit("writes_blocked")
		return false
	DirAccess.make_dir_recursive_absolute(save_dir)
	var now := int(Time.get_unix_time_from_system())
	var text := SaveCodec.encode(payload, now)
	var tmp := temp_path()
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return _fail("open_failed:%d" % FileAccess.get_open_error())
	f.store_string(text)
	f.flush()
	var write_error := f.get_error()
	f.close()
	if write_error != OK:
		DirAccess.remove_absolute(tmp)
		return _fail("write_failed:%d" % write_error)
	# Verify what actually reached the disk before touching the real save.
	if not SaveCodec.decode(FileAccess.get_file_as_string(tmp))["ok"]:
		DirAccess.remove_absolute(tmp)
		return _fail("verify_failed")
	var main := main_path()
	if FileAccess.file_exists(main) and SaveCodec.decode(FileAccess.get_file_as_string(main))["ok"]:
		DirAccess.copy_absolute(main, backup_path())
	var err := DirAccess.rename_absolute(tmp, main)
	if err != OK:
		DirAccess.remove_absolute(tmp)
		return _fail("rename_failed:%d" % err)
	last_save_unix = now
	saved.emit(now)
	return true


## Returns {ok, data, source: "main"|"backup"|"none", error, saved_at}.
## error is "" on a clean load, or describes why the main file was skipped.
func load_game() -> Dictionary:
	writes_blocked = false
	var main := main_path()
	var main_error := ""
	if FileAccess.file_exists(main):
		var r := SaveCodec.decode(FileAccess.get_file_as_string(main))
		if r["ok"]:
			last_save_unix = int(r["saved_at"])
			return {"ok": true, "data": r["data"], "source": "main", "error": "", "saved_at": r["saved_at"]}
		main_error = str(r["error"])
		if main_error == SaveCodec.E_NEWER:
			writes_blocked = true
			return {"ok": false, "data": {}, "source": "none", "error": main_error, "saved_at": 0}
		_quarantine(main)
	if FileAccess.file_exists(backup_path()):
		var b := SaveCodec.decode(FileAccess.get_file_as_string(backup_path()))
		if b["ok"]:
			last_save_unix = int(b["saved_at"])
			return {"ok": true, "data": b["data"], "source": "backup", "error": main_error, "saved_at": b["saved_at"]}
		if b["error"] == SaveCodec.E_NEWER:
			writes_blocked = true
			return {"ok": false, "data": {}, "source": "none", "error": b["error"], "saved_at": 0}
		if main_error.is_empty():
			main_error = str(b["error"])
	return {"ok": false, "data": {}, "source": "none", "error": main_error, "saved_at": 0}


## Copies the main save aside (used before a deliberate progress reset).
func archive_current(tag: String) -> void:
	if FileAccess.file_exists(main_path()):
		DirAccess.copy_absolute(main_path(), "%s.%s-%d" % [main_path(), tag, int(Time.get_unix_time_from_system())])


func _quarantine(path: String) -> void:
	var target := "%s.corrupt-%d" % [path, int(Time.get_unix_time_from_system())]
	if DirAccess.rename_absolute(path, target) != OK:
		DirAccess.copy_absolute(path, target)
	push_warning("SaveManager: damaged save moved to %s" % target)


func _fail(error: String) -> bool:
	push_error("SaveManager: save failed (%s)" % error)
	save_failed.emit(error)
	return false
