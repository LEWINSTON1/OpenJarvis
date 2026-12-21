extends Node
## Autoload "GameManager": owns the live GameState and drives the
## simulation with a fixed time step. It is the single facade the UI talks
## to: UI calls the action methods below and listens to signals; it never
## mutates GameState directly. Domain rules live in Economy, Upgrades and
## GarageSim (pure classes, unit-tested).

signal game_started
signal resources_changed
signal customer_arrived(customer_id: int)
signal customer_service_started(customer_id: int)
signal customer_served(customer_id: int, liters: float, revenue: float)
signal customer_lost(customer_id: int, reason: String)
signal fuel_purchased(liters: float, cost: float)
signal upgrade_purchased(upgrade_id: String, new_level: int)
## reason is a reason code from Economy/Upgrades (e.g. "no_cash").
signal action_failed(reason: String)
## Emitted after boot when the save needed attention:
## "recovered_from_backup", "load_failed", "newer_version".
signal load_notice(code: String)

const FIXED_STEP := 0.1
## Frames longer than this (e.g. after a hitch) are not fully simulated;
## long absences are handled by the offline system (Phase 2).
const MAX_FRAME_DELTA := 0.5
const AUTOSAVE_INTERVAL_S := 30.0

var config: GameConfig
var state: GameState
## True once a game is loaded or started; nothing is ever saved before that,
## so a fresh blank state can never overwrite an existing save.
var booted := false
var running := false

var _accum := 0.0
var _autosave_timer := 0.0
var _clock := 0.0
## [[clock_time, revenue], ...] within the income window.
var _income_log: Array = []


func _ready() -> void:
	get_tree().set_auto_accept_quit(false)
	config = GameConfig.load_default()
	if not config.is_valid():
		for e in config.errors:
			push_error("GameConfig: " + e)
	state = GameState.new_game(config)


func has_save() -> bool:
	return SaveManager.has_save()


## Loads the saved game (or starts a new one when none exists).
func continue_game() -> void:
	var r: Dictionary = SaveManager.load_game()
	if r["ok"]:
		state = GameState.from_dict(r["data"].get("state", {}), config)
		if r["source"] == "backup":
			load_notice.emit.call_deferred("recovered_from_backup")
	else:
		state = GameState.new_game(config)
		if r["error"] == SaveCodec.E_NEWER:
			load_notice.emit.call_deferred("newer_version")
		elif not str(r["error"]).is_empty():
			load_notice.emit.call_deferred("load_failed")
	_begin()


## Starts over. The previous save is archived first, never silently lost.
func start_new_game() -> void:
	SaveManager.archive_current("before-new-game")
	state = GameState.new_game(config)
	_begin()
	save_now()


func _begin() -> void:
	booted = true
	running = true
	_accum = 0.0
	_autosave_timer = 0.0
	_income_log.clear()
	game_started.emit()
	resources_changed.emit()


func _process(delta: float) -> void:
	if not running:
		return
	_accum += minf(delta, MAX_FRAME_DELTA)
	var stepped := false
	while _accum >= FIXED_STEP:
		_accum -= FIXED_STEP
		_tick(FIXED_STEP)
		stepped = true
	if stepped:
		resources_changed.emit()
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_INTERVAL_S:
		_autosave_timer = 0.0
		save_now()


## Advances the simulation by `seconds` in fixed steps (tests, tools).
func advance(seconds: float) -> void:
	var remaining := seconds
	while remaining > Economy.EPS:
		var dt := minf(FIXED_STEP, remaining)
		_tick(dt)
		remaining -= dt
	resources_changed.emit()


func _tick(dt: float) -> void:
	_clock += dt
	state.play_time_s += dt
	for ev in GarageSim.step(state, config, dt):
		match ev["type"]:
			GarageSim.EV_ARRIVED:
				customer_arrived.emit(ev["id"])
			GarageSim.EV_SERVICE_STARTED:
				customer_service_started.emit(ev["id"])
			GarageSim.EV_SERVED:
				_income_log.append([_clock, ev["revenue"]])
				customer_served.emit(ev["id"], ev["liters"], ev["revenue"])
			GarageSim.EV_LOST:
				customer_lost.emit(ev["id"], ev["reason"])


# --- Queries ---------------------------------------------------------------

func tank_capacity() -> float:
	return Economy.tank_capacity(state, config)


func pump_rate() -> float:
	return Economy.pump_rate(state, config)


## Revenue earned during the last income window, scaled to one minute.
func income_per_minute() -> float:
	var window := config.num("income_window_s")
	while not _income_log.is_empty() and _income_log[0][0] < _clock - window:
		_income_log.pop_front()
	var total := 0.0
	for entry in _income_log:
		total += entry[1]
	return total * 60.0 / window


# --- Actions ---------------------------------------------------------------

func buy_fuel_batch() -> bool:
	return _buy_fuel(config.num("buy_batch_l"))


func fill_tank() -> bool:
	return _buy_fuel(floorf(Economy.free_tank_space(state, config) + Economy.EPS))


func _buy_fuel(liters: float) -> bool:
	if not booted:
		return false
	var r := Economy.buy_fuel(state, config, liters)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	fuel_purchased.emit(r["liters"], r["cost"])
	resources_changed.emit()
	return true


func purchase_upgrade(upgrade_id: String) -> bool:
	if not booted:
		return false
	var r := Upgrades.purchase(state, config, upgrade_id)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	upgrade_purchased.emit(upgrade_id, r["level"])
	resources_changed.emit()
	save_now()
	return true


# --- Persistence -----------------------------------------------------------

func save_now() -> bool:
	if not booted:
		return false
	return SaveManager.save_game({"state": state.to_dict()})


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			save_now()
			get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			save_now()
