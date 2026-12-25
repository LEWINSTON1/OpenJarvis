class_name Profile
extends RefCounted
## The player's game identity: a nickname, one of the bundled avatars, and
## the journal of what happened (levels, rewards, purchases). Everything is
## kept in the local save; nothing here is personal data and nothing is sent.

const NAME_MIN := 3
const NAME_MAX := 16
const SPECIAL := " _-."
## After the first choice the nickname can change once per this time.
const RENAME_WAIT_S := 86400
const JOURNAL_MAX := 80

const R_OK := ""
const R_EMPTY := "name_empty"
const R_SHORT := "name_short"
const R_LONG := "name_long"
const R_CHARS := "name_chars"
const R_LETTER := "name_letter"
const R_WAIT := "name_wait"
const R_AVATAR := "avatar_unknown"

## Picture (assets/avatars/<id>.png) and name key AVATAR_<ID> of each avatar.
const AVATARS: Array[String] = ["01_young_entrepreneur", "02_businessman", "03_oil_engineer", "04_network_director", "05_mechanic",
	"06_oil_owner", "07_woman_entrepreneur", "08_young_manager", "09_corporate_director", "10_platform_worker",
	"11_fleet_owner", "12_finance_director", "13_energy_magnate", "14_logistician", "15_corporation_founder"]


static func empty() -> Dictionary:
	return {"done": false, "name": "", "avatar": AVATARS[0], "renamed_at": 0, "journal": []}


static func parse(raw: Variant) -> Dictionary:
	var out: Dictionary = SafeParse.like(empty(), raw)
	if not out["avatar"] in AVATARS:
		out["avatar"] = AVATARS[0]
	if check_name(out["name"]) != R_OK:
		out["name"] = ""
		out["done"] = false
	var clean := []
	for e in SafeParse.dicts(out["journal"]):
		if e.get("key") is String and e.get("icon") is String and e.get("params", {}) is Dictionary and e.get("reward", {}) is Dictionary:
			clean.append({"t": int(SafeParse.num(e.get("t"))), "icon": e["icon"], "key": e["key"], "params": e.get("params", {}), "reward": e.get("reward", {})})
	out["journal"] = clean.slice(-JOURNAL_MAX)
	return out


## The name as it is stored: no outer or double spaces.
static func clean_name(raw: String) -> String:
	var s := raw.strip_edges()
	while s.contains("  "):
		s = s.replace("  ", " ")
	return s


static func is_letter(c: int) -> bool:
	return (c >= 65 and c <= 90) or (c >= 97 and c <= 122) or (c >= 0x0410 and c <= 0x044F) or c == 0x0401 or c == 0x0451 \
		or c in [0x0404, 0x0406, 0x0407, 0x0454, 0x0456, 0x0457, 0x0490, 0x0491, 0x040E, 0x045E] \
		or (c >= 0x00C0 and c <= 0x017E and c != 0x00D7 and c != 0x00F7)


static func is_allowed(c: int) -> bool:
	return is_letter(c) or (c >= 48 and c <= 57) or SPECIAL.contains(char(c))


## R_OK or the reason the name cannot be used.
static func check_name(raw: String) -> String:
	var s := clean_name(raw)
	if s.is_empty():
		return R_EMPTY
	var letters := 0
	for i in s.length():
		var c := s.unicode_at(i)
		if not is_allowed(c):
			return R_CHARS
		letters += int(is_letter(c))
	if s.length() < NAME_MIN:
		return R_SHORT
	if s.length() > NAME_MAX:
		return R_LONG
	return R_OK if letters > 0 else R_LETTER


## Seconds until the nickname may change again (0 = now).
static func rename_wait(state: GameState, now: int) -> int:
	var at := int(state.profile["renamed_at"])
	if not state.profile["done"] or at <= 0:
		return 0
	return clampi(at + RENAME_WAIT_S - maxi(now, state.max_seen_unix), 0, RENAME_WAIT_S)


## Stores name and avatar. The first choice is free of waiting, and so is
## the first change after it; later changes of the name wait a day.
static func set_identity(state: GameState, raw_name: String, avatar: String, now: int) -> String:
	var reason := check_name(raw_name)
	if reason != R_OK:
		return reason
	if not avatar in AVATARS:
		return R_AVATAR
	var s := clean_name(raw_name)
	if state.profile["done"] and s != state.profile["name"]:
		if rename_wait(state, now) > 0:
			return R_WAIT
		state.profile["renamed_at"] = maxi(now, state.max_seen_unix)
	state.profile["name"] = s
	state.profile["avatar"] = avatar
	state.profile["done"] = true
	return R_OK


## A suggestion from a comma-separated list of names, with a number.
static func random_name(list: String) -> String:
	var names := list.split(",")
	return "%s %d" % [names[randi() % names.size()].strip_edges(), randi_range(10, 99)]


static func name_of(state: GameState) -> String:
	return state.profile.get("name", "")


static func texture(avatar: String) -> Texture2D:
	return load("res://assets/avatars/%s.png" % (avatar if avatar in AVATARS else AVATARS[0]))


## Adds a line to the journal. In `params` a string starting with "@" is a
## translation key. `reward`: {cash, xp, tokens} that came with it.
static func log_event(state: GameState, now: int, icon: String, key: String, params: Dictionary = {}, reward: Dictionary = {}) -> void:
	var list: Array = state.profile["journal"]
	list.append({"t": now, "icon": icon, "key": key, "params": _saved(params), "reward": _saved(reward)})
	while list.size() > JOURNAL_MAX:
		list.pop_front()


## Numbers as the save file gives them back.
static func _saved(d: Dictionary) -> Dictionary:
	var out := {}
	for k in d:
		out[k] = float(d[k]) if d[k] is int else d[k]
	return out


static func entry_text(e: Dictionary) -> String:
	var params := {}
	for k in e["params"]:
		var v: Variant = e["params"][k]
		params[k] = str(TranslationServer.translate(v.substr(1))) if v is String and v.begins_with("@") else (str(int(v)) if v is float and v == floorf(v) else str(v))
	return str(TranslationServer.translate(e["key"])).format(params)
