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
	for p in [AudioManager.music_player, AudioManager.night_player, AudioManager.ambient_player]:
		var s := p.stream as AudioStreamWAV
		assert_true(s != null)
		assert_eq(s.loop_mode, AudioStreamWAV.LOOP_FORWARD)
		assert_gt(s.get_length(), 10.0, "a real loop, not a blip")


func test_buses_come_from_the_layout() -> void:
	# Added at run time they leave Master without an output in the browser.
	var layout: AudioBusLayout = load("res://default_bus_layout.tres")
	assert_true(layout != null)
	assert_eq(AudioServer.get_bus_index("Music"), 1)
	assert_eq(AudioServer.get_bus_index("SFX"), 2)
	assert_false("add_bus" in FileAccess.get_file_as_string("res://scripts/systems/audio_manager.gd").replace("must not be added", ""))
	assert_eq(AudioManager.music_player.bus, &"Music")
	assert_eq(AudioManager.ambient_player.bus, &"SFX")


func test_switches_and_sliders_reach_the_buses() -> void:
	var path := Settings.path
	Settings.path = "user://test_audio.cfg"
	Settings.load_from_disk()
	var music := AudioServer.get_bus_index("Music")
	var sfx := AudioServer.get_bus_index("SFX")
	Settings.set_value("music_on", false)
	assert_true(AudioServer.is_bus_mute(music), "music off")
	assert_false(AudioServer.is_bus_mute(sfx), "effects stay")
	Settings.set_value("music_on", true)
	Settings.set_value("sfx_on", false)
	assert_false(AudioServer.is_bus_mute(music))
	assert_true(AudioServer.is_bus_mute(sfx))
	Settings.set_value("music_volume", 0.5)
	assert_almost(AudioServer.get_bus_volume_db(music), linear_to_db(0.25), 0.01)
	Settings.set_value("master_volume", 0.0)
	assert_true(AudioServer.is_bus_mute(0))
	# Kept after a restart.
	Settings.load_from_disk()
	assert_false(bool(Settings.get_value("sfx_on")))
	assert_almost(float(Settings.get_value("music_volume")), 0.5)
	DirAccess.remove_absolute("user://test_audio.cfg")
	Settings.path = path
	Settings.load_from_disk()
	AudioManager.apply_volumes()


func test_old_quiet_default_is_raised_once() -> void:
	var path := Settings.path
	Settings.path = "user://test_audio.cfg"
	var cfg := ConfigFile.new()
	cfg.set_value("general", "music_volume", 0.5)
	cfg.save(Settings.path)
	Settings.load_from_disk()
	assert_almost(float(Settings.get_value("music_volume")), 0.7)
	cfg.set_value("general", "music_volume", 0.2)
	cfg.save(Settings.path)
	Settings.load_from_disk()
	assert_almost(float(Settings.get_value("music_volume")), 0.2, 0.001, "a chosen volume stays")
	DirAccess.remove_absolute("user://test_audio.cfg")
	Settings.path = path
	Settings.load_from_disk()


func test_music_is_loud_enough_for_a_phone() -> void:
	# The tune of 1.2 was so quiet and low that a phone speaker lost it.
	for key in [AudioManager.MUSIC, AudioManager.MUSIC_NIGHT]:
		var pb := (load(key) as AudioStreamWAV).instantiate_playback()
		pb.start(20.0)
		var frames := pb.mix_audio(1.0, 44100)
		var sum := 0.0
		for f in frames:
			sum += f.x * f.x
		assert_gt(linear_to_db(sqrt(sum / maxf(1.0, frames.size()))), -20.0, key)


func test_background_silence() -> void:
	AudioManager.start_background()
	assert_true(AudioManager.music_player.playing, "the tune plays from the start")
	AudioManager.set_background(true)
	assert_true(AudioManager.music_player.stream_paused and AudioManager.ambient_player.stream_paused)
	AudioManager.set_background(false)
	assert_false(AudioManager.music_player.stream_paused or AudioManager.ambient_player.stream_paused)


func _scripts(dir: String) -> Array[String]:
	var out: Array[String] = []
	for f in DirAccess.get_files_at(dir):
		if f.ends_with(".gd"):
			out.append(dir.path_join(f))
	for d in DirAccess.get_directories_at(dir):
		out.append_array(_scripts(dir.path_join(d)))
	return out
