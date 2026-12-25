extends TestCase
## SaveManager against the real filesystem (isolated test directory).

const DIR := "user://test_saves_sm"
var _orig_dir: String


func before_each() -> void:
	_orig_dir = SaveManager.save_dir
	_wipe()
	SaveManager.save_dir = DIR
	SaveManager.writes_blocked = false


func after_each() -> void:
	_wipe()
	SaveManager.save_dir = _orig_dir
	SaveManager.writes_blocked = false


func _wipe() -> void:
	var d := DirAccess.open(DIR)
	if d:
		for f in d.get_files():
			d.remove(f)
		DirAccess.remove_absolute(DIR)


func _files() -> PackedStringArray:
	var d := DirAccess.open(DIR)
	return d.get_files() if d else PackedStringArray()


func test_save_then_load() -> void:
	assert_false(SaveManager.has_save())
	assert_true(SaveManager.save_game({"state": {"cash": 42.0}}))
	assert_true(SaveManager.has_save())
	var r := SaveManager.load_game()
	assert_true(r["ok"])
	assert_eq(r["source"], "main")
	assert_almost(r["data"]["state"]["cash"], 42.0)
	assert_false(FileAccess.file_exists(SaveManager.temp_path()), "temp file cleaned up")


func test_second_save_keeps_previous_as_backup() -> void:
	SaveManager.save_game({"state": {"cash": 1.0}})
	SaveManager.save_game({"state": {"cash": 2.0}})
	var backup := SaveCodec.decode(FileAccess.get_file_as_string(SaveManager.backup_path()))
	assert_true(backup["ok"])
	assert_almost(backup["data"]["state"]["cash"], 1.0)


func test_corrupted_main_recovers_from_backup_and_is_quarantined() -> void:
	SaveManager.save_game({"state": {"cash": 1.0}})
	SaveManager.save_game({"state": {"cash": 2.0}})
	var f := FileAccess.open(SaveManager.main_path(), FileAccess.WRITE)
	f.store_string("{\"format\": \"oil_empire_save\", garbage")
	f.close()
	var r := SaveManager.load_game()
	assert_true(r["ok"])
	assert_eq(r["source"], "backup")
	assert_almost(r["data"]["state"]["cash"], 1.0)
	var quarantined := Array(_files()).filter(func(n: String) -> bool: return n.contains(".corrupt-"))
	assert_eq(quarantined.size(), 1, "damaged file kept for inspection")


func test_both_files_corrupt_reports_failure() -> void:
	SaveManager.save_game({"state": {"cash": 1.0}})
	SaveManager.save_game({"state": {"cash": 2.0}})
	for p in [SaveManager.main_path(), SaveManager.backup_path()]:
		var f := FileAccess.open(p, FileAccess.WRITE)
		f.store_string("xx")
		f.close()
	var r := SaveManager.load_game()
	assert_false(r["ok"])
	assert_false(str(r["error"]).is_empty())


func test_newer_version_blocks_writes_and_keeps_file() -> void:
	DirAccess.make_dir_recursive_absolute(DIR)
	var text := SaveCodec.encode({"state": {"cash": 7.0}}, 1, SaveCodec.CURRENT_VERSION + 1)
	var f := FileAccess.open(SaveManager.main_path(), FileAccess.WRITE)
	f.store_string(text)
	f.close()
	var r := SaveManager.load_game()
	assert_false(r["ok"])
	assert_eq(r["error"], SaveCodec.E_NEWER)
	assert_true(SaveManager.writes_blocked)
	assert_false(SaveManager.save_game({"state": {"cash": 0.0}}), "save refused")
	assert_eq(FileAccess.get_file_as_string(SaveManager.main_path()), text, "newer save untouched")


func test_archive_current_copies_save() -> void:
	SaveManager.save_game({"state": {"cash": 5.0}})
	SaveManager.archive_current("before-new-game")
	var archived := Array(_files()).filter(func(n: String) -> bool: return n.contains("before-new-game"))
	assert_eq(archived.size(), 1)
