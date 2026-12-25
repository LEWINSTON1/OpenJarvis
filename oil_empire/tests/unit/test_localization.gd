extends TestCase
## Every key exists in both languages, and every key referenced by code or
## data is defined.

const CSV_PATH := "res://data/localization/strings.csv"
const CODE_DIRS: Array[String] = ["res://scripts", "res://data"]


func _keys() -> Dictionary:
	var out := {}
	var f := FileAccess.open(CSV_PATH, FileAccess.READ)
	f.get_csv_line()
	while not f.eof_reached():
		var row := f.get_csv_line()
		if row.size() >= 3 and not row[0].is_empty():
			out[row[0]] = row
	return out


func test_all_keys_translated_in_both_languages() -> void:
	var keys := _keys()
	assert_true(keys.size() > 20)
	for k in keys:
		var row: PackedStringArray = keys[k]
		assert_false(row[1].strip_edges().is_empty(), "%s: missing en" % k)
		assert_false(row[2].strip_edges().is_empty(), "%s: missing ru" % k)


func test_placeholders_match_between_languages() -> void:
	var rx := RegEx.create_from_string("\\{[a-z_]+\\}")
	var keys := _keys()
	for k in keys:
		var row: PackedStringArray = keys[k]
		var en := rx.search_all(row[1]).map(func(m: RegExMatch) -> String: return m.get_string())
		var ru := rx.search_all(row[2]).map(func(m: RegExMatch) -> String: return m.get_string())
		en.sort()
		ru.sort()
		assert_eq(ru, en, "%s placeholders" % k)


func test_keys_referenced_in_code_exist() -> void:
	var keys := _keys()
	var rx := RegEx.create_from_string("\"((?:MENU|COMMON|STAGE|HUD|FUEL|BTN|UPG|STATS|NAV|SETTINGS|LANG|NOTIFY|UNIT|GAME|MIS|OFFLINE|ATTENDANT|COND|STATION|STATIONS|SUPG|DAILY|ACH|IND|REF|RUPG|FIELD|WELL|RES|TECH|LOG|LUPG|CONTRACT|REGION|COMPANY|PRESTIGE|RESEARCH)_[A-Z0-9_]+)\"")
	var missing: Array[String] = []
	for dir in CODE_DIRS:
		for path in _files(dir):
			var text := FileAccess.get_file_as_string(path)
			for m in rx.search_all(text):
				var key := m.get_string(1)
				if key.ends_with("_") or key.begins_with("UPG_EFFECT_"):
					continue
				if not keys.has(key) and not missing.has(key):
					missing.append(key)
	assert_eq(missing, [] as Array[String], "undefined translation keys")


func test_keys_referenced_in_data_exist() -> void:
	var keys := _keys()
	var cfg := GameConfig.load_default()
	var missing: Array[String] = []
	for def in cfg.upgrades:
		for field in ["name_key", "desc_key", "action_key", "maxed_key"]:
			if def.has(field) and not keys.has(str(def[field])):
				missing.append(str(def[field]))
	for m in cfg.missions + cfg.achievements + cfg.daily.get("templates", []):
		if not keys.has(str(m["title_key"])):
			missing.append(str(m["title_key"]))
	for st in cfg.stages:
		for field in ["name_key", "desc_key"]:
			if st.has(field) and not keys.has(str(st[field])):
				missing.append(str(st[field]))
		for c in st.get("conditions", []):
			if c["type"] == "stat" and not keys.has("COND_STAT_" + str(c["stat"]).to_upper()):
				missing.append("COND_STAT_" + str(c["stat"]).to_upper())
	for t in cfg.station_types():
		for field in ["name_key", "desc_key"]:
			if not keys.has(str(t[field])):
				missing.append(str(t[field]))
	for u in cfg.station_upgrades():
		if not keys.has(str(u["name_key"])):
			missing.append(str(u["name_key"]))
	for f in cfg.field_types():
		for field in ["name_key", "desc_key"]:
			if not keys.has(str(f[field])):
				missing.append(str(f[field]))
	for u in cfg.refinery_upgrades():
		if not keys.has(str(u["name_key"])):
			missing.append(str(u["name_key"]))
	for status in [Industry.STATUS_IDLE, Industry.STATUS_OK, Industry.STATUS_NO_CASH, Industry.STATUS_FULL, Industry.STATUS_NO_CRUDE]:
		if not keys.has("IND_STATUS_" + status.to_upper()):
			missing.append("IND_STATUS_" + status.to_upper())
	for res in Industry.RESOURCES:
		if not keys.has("RES_" + res.to_upper()):
			missing.append("RES_" + res.to_upper())
	for status in [Stations.STATUS_OK, Stations.STATUS_NO_CASH, Stations.STATUS_NO_FUEL]:
		if not keys.has("STATION_STATUS_" + status.to_upper()):
			missing.append("STATION_STATUS_" + status.to_upper())
	assert_eq(missing, [] as Array[String], "undefined keys in data files")


func test_effect_keys_exist_for_every_stat() -> void:
	var keys := _keys()
	for stat in GameConfig.KNOWN_STATS:
		assert_true(keys.has("UPG_EFFECT_" + stat.to_upper()), "effect key for " + stat)
		assert_true(keys.has("UPG_EFFECT_MAXED_" + stat.to_upper()), "maxed effect key for " + stat)


func test_runtime_switch_changes_text() -> void:
	var before := TranslationServer.get_locale()
	TranslationServer.set_locale("en")
	var en := tr("MENU_SETTINGS")
	TranslationServer.set_locale("ru")
	var ru := tr("MENU_SETTINGS")
	TranslationServer.set_locale(before)
	assert_eq(en, "Settings")
	assert_eq(ru, "Настройки")


func _files(dir: String) -> Array[String]:
	var out: Array[String] = []
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd") or f.ends_with(".json"):
			out.append(dir.path_join(f))
	for sub in d.get_directories():
		out.append_array(_files(dir.path_join(sub)))
	return out


## The web build has no system font fallback: only use characters the
## default font has (Latin, Cyrillic, common punctuation).
func test_no_glyphs_missing_from_default_font() -> void:
	# The game font (Nunito) must have every character of both languages.
	var font := UITheme.font(700)
	var keys := _keys()
	for k in keys:
		var row: PackedStringArray = keys[k]
		for text: String in [row[1], row[2]]:
			for i in text.length():
				var c: int = text.unicode_at(i)
				if c > 32 and not font.has_char(c):
					fail("%s: glyph U+%04X not in default font" % [k, c])
