class_name SaveCodec
extends RefCounted
## Save file format: a JSON envelope around a JSON payload string.
##
##   {
##     "format": "oil_empire_save",
##     "version": <int>,          # payload schema version
##     "saved_at": <unix seconds>,
##     "checksum": <sha256 of payload string>,
##     "payload": "<JSON of GameState.to_dict() + meta>"
##   }
##
## The payload is stored as a string so the checksum is computed over the
## exact bytes written. Older versions are upgraded through a chain of
## migrations (version N -> N+1). Newer versions are refused so an old build
## never overwrites data it does not understand.

const FORMAT_ID := "oil_empire_save"
const CURRENT_VERSION := 7

const E_PARSE := "parse_error"
const E_FORMAT := "bad_format"
const E_CHECKSUM := "checksum_mismatch"
const E_NEWER := "newer_version"
const E_MIGRATION := "migration_failed"


static func encode(payload: Dictionary, saved_at_unix: int, version: int = CURRENT_VERSION) -> String:
	var body := JSON.stringify(payload)
	var envelope := {
		"format": FORMAT_ID,
		"version": version,
		"saved_at": saved_at_unix,
		"checksum": body.sha256_text(),
		"payload": body,
	}
	return JSON.stringify(envelope, "\t")


## Decodes and migrates a save. Returns
## {ok, data, version, saved_at, error}.
static func decode(text: String, migrations: Dictionary = default_migrations()) -> Dictionary:
	var result := {"ok": false, "data": {}, "version": 0, "saved_at": 0, "error": ""}
	var json := JSON.new()
	if text.is_empty() or json.parse(text) != OK or not json.data is Dictionary:
		result["error"] = E_PARSE
		return result
	var env: Dictionary = json.data
	if env.get("format") != FORMAT_ID or not env.get("payload") is String \
			or not env.get("checksum") is String or not (env.get("version") is float or env.get("version") is int):
		result["error"] = E_FORMAT
		return result
	var body: String = env["payload"]
	if body.sha256_text() != env["checksum"]:
		result["error"] = E_CHECKSUM
		return result
	var version := int(env["version"])
	result["version"] = version
	result["saved_at"] = int(env.get("saved_at", 0)) if (env.get("saved_at") is float or env.get("saved_at") is int) else 0
	if version > CURRENT_VERSION:
		result["error"] = E_NEWER
		return result
	var payload_json := JSON.new()
	if payload_json.parse(body) != OK or not payload_json.data is Dictionary:
		result["error"] = E_PARSE
		return result
	var migrated := migrate(payload_json.data, version, CURRENT_VERSION, migrations)
	if not migrated["ok"]:
		result["error"] = E_MIGRATION
		return result
	result["ok"] = true
	result["data"] = migrated["data"]
	return result


## Applies migrations[v] (Callable: Dictionary -> Dictionary) for every
## version v from `from_version` up to `to_version - 1`.
static func migrate(data: Dictionary, from_version: int, to_version: int, migrations: Dictionary) -> Dictionary:
	var current := data
	for v in range(from_version, to_version):
		if not migrations.has(v):
			return {"ok": false, "data": {}}
		var fn: Callable = migrations[v]
		var next: Variant = fn.call(current.duplicate(true))
		if not next is Dictionary:
			return {"ok": false, "data": {}}
		current = next
	return {"ok": true, "data": current}


## Migration table: version N -> Callable producing version N+1.
## When the format changes: bump CURRENT_VERSION and add an entry here
## (and a test in tests/unit/test_save_codec.gd).
static func default_migrations() -> Dictionary:
	return {1: migrate_v1_to_v2, 2: migrate_v2_to_v3, 3: migrate_v3_to_v4, 4: migrate_v4_to_v5, 5: migrate_v5_to_v6, 6: migrate_v6_to_v7}


## v1 (0.1.x) -> v2 (0.2.0): adds the activity clock and mission records.
## last_active_unix = 0 means "unknown": the loader then uses the envelope's
## saved_at time, so the first offline report after updating is correct.
static func migrate_v1_to_v2(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	var st: Variant = out.get("state", {})
	if not st is Dictionary:
		st = {}
	st["last_active_unix"] = 0
	st["max_seen_unix"] = 0
	if not st.get("claimed_missions") is Array:
		st["claimed_missions"] = []
	out["state"] = st
	return out


## v2 (0.2.x) -> v3 (0.3.0): business stage, stations, daily missions.
## Existing players start at stage 1 with no stations; their earlier
## progress still counts toward the stage 2 requirements.
static func migrate_v2_to_v3(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	var st: Variant = out.get("state", {})
	if not st is Dictionary:
		st = {}
	st["stage"] = 1
	st["stations"] = []
	st["daily"] = {}
	st["seen_achievements"] = []
	out["state"] = st
	return out


## v5 (0.5-1.3) -> v6 (2.0.0): corporation, season, station managers, days in a
## row. A gift taken before the update counts as the first day of a streak;
## the sprout of the history is what the company was worth at its best.
static func migrate_v5_to_v6(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	var st: Variant = out.get("state", {})
	if not st is Dictionary:
		st = {}
	st["season"] = {}
	st["corp"] = {}
	if st.get("boosts") is Dictionary:
		st["boosts"]["streak"] = 1 if int(SafeParse.num(st["boosts"].get("gift_n"))) > 0 else 0
	out["state"] = st
	return out


## v6 (2.0) -> v7 (2.1): land beside the highway. Nobody owned plots; loading
## gives each standing building a plot of its own for free (Land.ensure).
static func migrate_v6_to_v7(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	var st: Variant = out.get("state", {})
	if not st is Dictionary:
		st = {}
	st["land"] = {}
	out["state"] = st
	return out


## v3 (0.3.x) -> v4 (0.4.0): oil industry. Players start without fields;
## GameState fills in the empty industry block.
static func migrate_v3_to_v4(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	var st: Variant = out.get("state", {})
	if not st is Dictionary:
		st = {}
	st["industry"] = {}
	out["state"] = st
	return out


## v4 (0.4.x) -> v5 (0.5.0): logistics, research, prestige. Nothing owned
## yet; the current run starts at zero (stats earned so far count for
## stage requirements, as before).
static func migrate_v4_to_v5(data: Dictionary) -> Dictionary:
	var out := data.duplicate(true)
	var st: Variant = out.get("state", {})
	if not st is Dictionary:
		st = {}
	st["logistics"] = {}
	st["research"] = {}
	st["reputation"] = 0
	st["run_start"] = {}
	out["state"] = st
	return out
