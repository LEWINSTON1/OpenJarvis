class_name RewardedAds
extends RefCounted
## Voluntary rewarded videos: which are allowed now, and the reward exactly
## once per confirmed video. Rules (cooldown, daily limit) are pure and work
## on GameState.shop; the SDK hides behind AdProvider.

signal granted(placement: String)
## Closed early, or the SDK failed: no reward.
signal cancelled(placement: String)

var provider: AdProvider
var _ticket := 0
## The video on screen: ticket -> placement id. Never more than one.
var _pending := {}


func _init() -> void:
	set_provider(AdProvider.new())


func set_provider(p: AdProvider) -> void:
	provider = p
	_pending.clear()
	p.rewarded.connect(_on_rewarded)
	p.closed.connect(_on_over)
	p.failed.connect(_on_over)


static func all(cfg: GameConfig) -> Array:
	return cfg.monetization.get("placements", [])


static func get_def(cfg: GameConfig, id: String) -> Dictionary:
	return GameConfig.find(all(cfg), id)


## Cooldown and daily limit. `now` in unix seconds, `day` the local day number.
static func allowed(state: GameState, cfg: GameConfig, id: String, now: int, day: int) -> bool:
	var d := get_def(cfg, id)
	if d.is_empty():
		return false
	var u: Dictionary = state.shop["ads"].get(id, {})
	if u.is_empty():
		return true
	# A clock turned back does not open a new day or end a cooldown early.
	if day <= int(u["day"]) and int(u["n"]) >= int(d["per_day"]):
		return false
	return now >= int(u["last"]) + int(d["cooldown_s"])


static func note_watched(state: GameState, id: String, now: int, day: int) -> void:
	var u: Dictionary = state.shop["ads"].get(id, {"day": -1, "n": 0, "last": 0})
	var same := day <= int(u["day"])
	state.shop["ads"][id] = {"day": maxi(day, int(u["day"])), "n": (int(u["n"]) if same else 0) + 1, "last": maxi(now, int(u["last"]))}


## True when a button may be shown: a real video is loaded and allowed.
func can_offer(state: GameState, cfg: GameConfig, id: String, now: int, day: int) -> bool:
	return provider.is_ready() and _pending.is_empty() and allowed(state, cfg, id, now, day)


func watch(id: String) -> void:
	_ticket += 1
	_pending = {_ticket: id}
	provider.show_ad(_ticket)


func _on_rewarded(ticket: int) -> void:
	if not _pending.has(ticket):
		return  # an old, unknown or repeated confirmation pays nothing
	var id: String = _pending[ticket]
	_pending.clear()
	granted.emit(id)


func _on_over(ticket: int) -> void:
	if _pending.has(ticket):
		var id: String = _pending[ticket]
		_pending.clear()
		cancelled.emit(id)
	provider.load_ad()
