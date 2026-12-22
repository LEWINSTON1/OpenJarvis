extends TestCase
## Every sound the game asks for exists and loads; music and ambience loop.


func test_every_sound_loads() -> void:
	for key in AudioManager.SOUNDS:
		var s: AudioStream = load(AudioManager.SOUNDS[key])
		assert_true(s != null, "%s loads" % key)
		assert_true(AudioManager._streams.has(key), "%s is ready to play" % key)
		assert_gt(s.get_length(), 0.02, "%s is not empty" % key)


func test_sounds_used_in_code_exist() -> void:
	# Every play_sfx("...") in the scripts names a registered sound.
	var missing: Array[String] = []
	for path in _scripts("res://scripts"):
		var text := FileAccess.get_file_as_string(path)
		var rx := RegEx.create_from_string("play_sfx\\(\"([a-z_]+)\"\\)")
		for m in rx.search_all(text):
			if not AudioManager.SOUNDS.has(m.get_string(1)):
				missing.append("%s: %s" % [path.get_file(), m.get_string(1)])
	assert_eq(missing, [] as Array[String])


func test_background_loops() -> void:
	for p in [AudioManager.music_player, AudioManager.ambient_player]:
		var s := p.stream as AudioStreamWAV
		assert_true(s != null)
		assert_eq(s.loop_mode, AudioStreamWAV.LOOP_FORWARD)
		assert_gt(s.get_length(), 10.0, "a real loop, not a blip")


func _scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out
