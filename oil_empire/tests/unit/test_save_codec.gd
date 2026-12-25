extends TestCase

const SAMPLE := {"state": {"cash": 123.45, "fuel_l": 10.0, "upgrade_levels": {"dispenser_speed": 2}}}


func test_round_trip() -> void:
	var text := SaveCodec.encode(SAMPLE, 1700000000)
	var r := SaveCodec.decode(text)
	assert_true(r["ok"], "decode ok: %s" % r["error"])
	assert_eq(r["version"], SaveCodec.CURRENT_VERSION)
	assert_eq(r["saved_at"], 1700000000)
	assert_almost(r["data"]["state"]["cash"], 123.45)


func test_tampered_payload_is_rejected() -> void:
	var text := SaveCodec.encode(SAMPLE, 1)
	var tampered := text.replace("123.45", "999999")
	var r := SaveCodec.decode(tampered)
	assert_false(r["ok"])
	assert_eq(r["error"], SaveCodec.E_CHECKSUM)


func test_garbage_and_truncated_input() -> void:
	assert_eq(SaveCodec.decode("")["error"], SaveCodec.E_PARSE)
	assert_eq(SaveCodec.decode("{not json")["error"], SaveCodec.E_PARSE)
	var text := SaveCodec.encode(SAMPLE, 1)
	assert_false(SaveCodec.decode(text.substr(0, text.length() / 2))["ok"], "truncated")
	assert_eq(SaveCodec.decode("[1,2,3]")["error"], SaveCodec.E_PARSE)
	assert_eq(SaveCodec.decode("{\"format\":\"other\"}")["error"], SaveCodec.E_FORMAT)


func test_newer_version_is_refused() -> void:
	var text := SaveCodec.encode(SAMPLE, 1, SaveCodec.CURRENT_VERSION + 1)
	var r := SaveCodec.decode(text)
	assert_false(r["ok"])
	assert_eq(r["error"], SaveCodec.E_NEWER)


func test_migration_chain_is_applied_in_order() -> void:
	# Simulated legacy format: version 0 stored money as "money"; a later
	# version renamed it. Migrations are injected so the chain itself is tested.
	var legacy := {"state": {"money": 50.0}}
	var text := SaveCodec.encode(legacy, 1, SaveCodec.CURRENT_VERSION - 1)
	var migrations := {
		SaveCodec.CURRENT_VERSION - 1: func(d: Dictionary) -> Dictionary:
			d["state"]["cash"] = d["state"]["money"]
			d["state"].erase("money")
			return d,
	}
	var r := SaveCodec.decode(text, migrations)
	assert_true(r["ok"], "migrated: %s" % r["error"])
	assert_almost(r["data"]["state"]["cash"], 50.0)
	assert_false(r["data"]["state"].has("money"))


func test_missing_migration_fails_safely() -> void:
	var text := SaveCodec.encode(SAMPLE, 1, SaveCodec.CURRENT_VERSION - 1)
	var r := SaveCodec.decode(text, {})
	assert_false(r["ok"])
	assert_eq(r["error"], SaveCodec.E_MIGRATION)


func test_multi_step_migration() -> void:
	var calls: Array = []
	var migrations := {
		0: func(d: Dictionary) -> Dictionary:
			calls.append(0)
			d["a"] = 1
			return d,
		1: func(d: Dictionary) -> Dictionary:
			calls.append(1)
			d["b"] = d["a"] + 1
			return d,
	}
	var r := SaveCodec.migrate({}, 0, 2, migrations)
	assert_true(r["ok"])
	assert_eq(calls, [0, 1])
	assert_eq(r["data"]["b"], 2)


func test_v1_save_migrates_to_current() -> void:
	var v1 := {"state": {"cash": 42.0, "fuel_l": 10.0, "upgrade_levels": {"dispenser_speed": 2}}}
	var r := SaveCodec.decode(SaveCodec.encode(v1, 1_700_000_000, 1))
	assert_true(r["ok"], "migrated: %s" % r["error"])
	var st: Dictionary = r["data"]["state"]
	assert_almost(st["cash"], 42.0)
	assert_eq(st["claimed_missions"], [])
	assert_eq(st["last_active_unix"], 0)
	assert_eq(r["saved_at"], 1_700_000_000, "envelope time kept for offline credit")


func test_v2_save_migrates_to_v3() -> void:
	var v2 := {"state": {"cash": 10.0, "claimed_missions": ["t_buy_fuel"], "last_active_unix": 5}}
	var r := SaveCodec.decode(SaveCodec.encode(v2, 1, 2))
	assert_true(r["ok"], "migrated: %s" % r["error"])
	var st: Dictionary = r["data"]["state"]
	assert_eq(st["stage"], 1)
	assert_eq(st["stations"], [])
	assert_eq(st["claimed_missions"], ["t_buy_fuel"], "kept")
	assert_eq(st["last_active_unix"], 5, "v2 data untouched")


func test_v3_save_migrates_to_v4() -> void:
	var v3 := {"state": {"cash": 10.0, "stage": 2, "stations": [{"type": "roadside"}], "last_active_unix": 5}}
	var r := SaveCodec.decode(SaveCodec.encode(v3, 1, 3))
	assert_true(r["ok"], "migrated: %s" % r["error"])
	var st: Dictionary = r["data"]["state"]
	assert_eq(st["industry"], {})
	assert_eq(st["stage"], 2, "kept")
	assert_eq(st["stations"].size(), 1, "kept")
	var cfg := GameConfig.load_default()
	var gs := GameState.from_dict(st, cfg)
	assert_eq(gs.industry, Industry.empty(), "loads as an empty industry")


func test_v4_save_migrates_to_v5() -> void:
	var v4 := {"state": {"cash": 10.0, "stage": 4, "industry": {"crude_bbl": 5.0}, "stats": {"lifetime_revenue": 900.0}}}
	var r := SaveCodec.decode(SaveCodec.encode(v4, 1, 4))
	assert_true(r["ok"], "migrated: %s" % r["error"])
	var gs := GameState.from_dict(r["data"]["state"], GameConfig.load_default())
	assert_eq(gs.logistics, Logistics.empty())
	assert_eq(gs.research, Research.empty())
	assert_almost(gs.reputation, 0.0)
	assert_eq(gs.run_start, {}, "progress so far counts for the stage requirements")
	assert_almost(gs.industry["crude_bbl"], 5.0, 0.001, "kept")
