extends Node
## Autoload "AnalyticsManager": provider-neutral event tracking.
##
## Privacy rules enforced here, not left to callers:
## * nothing is recorded without the player's consent (Settings
##   "analytics_consent", off by default);
## * event names must be snake_case identifiers from ALLOWED_EVENTS;
## * parameters may only be numbers, booleans or short identifier strings
##   (no free text, so no names, e-mails or other personal data);
## * no device identifiers are collected.
## The backend is a Callable; the default keeps events in memory only. A real
## provider (e.g. Firebase) is plugged in by set_backend() in Phase 6.

const ALLOWED_EVENTS: Array[String] = [
	"session_start", "session_end", "tutorial_mission_claimed", "tutorial_complete",
	"first_upgrade", "upgrade_purchased", "first_employee", "offline_reward",
	"rewarded_ad_completed", "first_station", "first_oil_well", "first_refinery",
	"prestige", "prestige_activated", "retention_day", "stage_unlocked", "daily_mission_claimed",
	"first_truck", "research_completed",
]
const MAX_BUFFER := 200
const IDENT := "^[a-z0-9_]{1,40}$"

var recent: Array[Dictionary] = []
var _backend: Callable
var _session_start_ms := 0
var _ident := RegEx.create_from_string(IDENT)


func _ready() -> void:
	_session_start_ms = Time.get_ticks_msec()


func has_consent() -> bool:
	return bool(Settings.get_value("analytics_consent"))


func set_backend(backend: Callable) -> void:
	_backend = backend


## Returns true if the event was accepted.
func track(event: String, params: Dictionary = {}) -> bool:
	if not has_consent() or not ALLOWED_EVENTS.has(event):
		return false
	var clean := {}
	for key in params:
		var v: Variant = params[key]
		if not key is String or _ident.search(key) == null:
			return false
		if v is bool or v is int or (v is float and is_finite(v)):
			clean[key] = v
		elif v is String and _ident.search(v) != null:
			clean[key] = v
		else:
			return false
	var e := {"event": event, "params": clean, "t_ms": Time.get_ticks_msec() - _session_start_ms}
	recent.append(e)
	if recent.size() > MAX_BUFFER:
		recent.pop_front()
	if _backend.is_valid():
		_backend.call(event, clean)
	return true


func session_seconds() -> float:
	return (Time.get_ticks_msec() - _session_start_ms) / 1000.0
