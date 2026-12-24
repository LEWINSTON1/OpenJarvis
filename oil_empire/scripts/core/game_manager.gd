extends Node
## Autoload "GameManager": owns the live GameState and drives the
## simulation with a fixed time step. It is the single facade the UI talks
## to: UI calls the action methods below and listens to signals; it never
## mutates GameState directly. Domain rules live in Economy, Upgrades,
## Staff, GarageSim, OfflineProgress and Missions (pure classes, unit-tested).

signal game_started
signal resources_changed
signal customer_arrived(customer_id: int)
signal customer_service_started(customer_id: int)
signal customer_served(customer_id: int, liters: float, revenue: float)
signal customer_lost(customer_id: int, reason: String)
signal fuel_purchased(liters: float, cost: float)
signal auto_restocked(liters: float, cost: float)
signal upgrade_purchased(upgrade_id: String, new_level: int)
signal mission_claimed(mission_id: String, cash: float)
signal daily_claimed(mission_id: String, cash: float)
signal daily_refreshed
signal achievements_unlocked(ids: Array[String])
signal stage_unlocked(stage: int)
signal station_bought(index: int)
signal station_upgraded(index: int, upgrade_id: String, new_level: int)
## Any change to fields, wells, storage or the refinery bought by the player.
signal industry_changed(what: String)
signal industry_sold(resource: String, revenue: float)
## Fleet, depot, contracts or a station's supply mode changed.
signal logistics_changed(what: String)
## A contract was completed or expired ("contract_done" / "contract_expired").
signal contract_event(type: String, contract_id: String)
signal research_started(research_id: String)
signal research_completed(research_id: String)
signal prestige_done(points: int)
## Prices moved (rivals or commodity quotes), your price changed, or a
## trade with an oil company went through.
signal market_changed(what: String)
## Anything of the 1.0 systems changed through the player: "perk", "staff",
## "cafe", "site", "city", "deal", "loan", "brand", "event", "token", "speed".
signal empire_changed(what: String)
## New player level, see Player.check_level_up.
signal level_up(result: Dictionary)
## A random event: type started | asked | ended | expired | decided.
signal event_changed(type: String, event_id: String)
## Day part or weather changed.
signal world_changed
## What the rival companies did: [{key, company, city, n}].
signal company_news(news: Array[Dictionary])
signal city_opened(city_id: String)
## Nickname or avatar changed.
signal profile_changed
signal guide_requested
## A station manager improved the station alone.
signal station_managed(index: int, upgrade_id: String, cost: float)
## The player's answer to an event and what came of it, see Events.decide.
signal event_result(result: Dictionary)
## The company reached a new corporation level.
signal corporation_level(level: int)
## A reward was paid: {cash, xp, tokens, boost?}. For the animation.
signal reward_given(reward: Dictionary)
## A line was added to the journal (see Profile.log_event).
signal journal_added(entry: Dictionary)
## A temporary bonus started or ended.
signal boosts_changed
## A rewarded video paid out: {placement, cash?}.
signal ad_reward(result: Dictionary)
## Emitted after time away was credited (see OfflineProgress.compute).
## `show` is false for short gaps (e.g. a few seconds in the background).
signal offline_report(result: Dictionary, show: bool)
## reason is a reason code from Economy/Upgrades/Missions (e.g. "no_cash").
signal action_failed(reason: String)
## Emitted after boot when the save needed attention:
## "recovered_from_backup", "load_failed", "newer_version".
signal load_notice(code: String)

const FIXED_STEP := 0.1
## Frames longer than this are not simulated step by step; longer gaps in
## wall-clock time are credited by OfflineProgress instead.
const MAX_FRAME_DELTA := 0.5
const AUTOSAVE_INTERVAL_S := 30.0
## How often achievements and the daily rollover are checked (seconds).
const CHECK_INTERVAL_S := 1.0
## Cafe, staff, cities and the other 1.0 systems advance in this step.
const BUSINESS_STEP_S := 1.0
const INF_SECONDS := 1e9

var config: GameConfig
var state: GameState
## True once a game is loaded or started; nothing is ever saved before that,
## so a fresh blank state can never overwrite an existing save.
var booted := false
var running := false
## Overridable clock (tests): returns unix seconds.
var clock := func() -> int: return int(Time.get_unix_time_from_system())

var _accum := 0.0
var _autosave_timer := 0.0
var _check_timer := 0.0
var _business_acc := 0.0
var _manager_timer := 0.0
## Minutes east of UTC used for the daily reset (injectable for tests).
var tz_bias_min := Daily.local_bias_minutes()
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
	_keep_journal()
	ads.granted.connect(_on_ad_granted)


func has_save() -> bool:
	return SaveManager.has_save()


## Loads the saved game (or starts a new one when none exists) and credits
## the time spent away.
func continue_game() -> void:
	var r: Dictionary = SaveManager.load_game()
	var loaded := false
	if r["ok"]:
		state = GameState.from_dict(r["data"].get("state", {}), config)
		loaded = true
		if state.last_active_unix <= 0:  # saves from v0.1 kept the time only in the envelope
			state.last_active_unix = int(r.get("saved_at", 0))
			state.max_seen_unix = maxi(state.max_seen_unix, state.last_active_unix)
		if r["source"] == "backup":
			load_notice.emit.call_deferred("recovered_from_backup")
	else:
		state = GameState.new_game(config)
		if r["error"] == SaveCodec.E_NEWER:
			load_notice.emit.call_deferred("newer_version")
		elif not str(r["error"]).is_empty():
			load_notice.emit.call_deferred("load_failed")
	Progression.sanitize(state, config)
	_begin()
	if loaded:
		_credit_time_away(-1.0)
	_periodic_checks()


## Starts over. The previous save is archived first, never silently lost.
func start_new_game() -> void:
	SaveManager.archive_current("before-new-game")
	# The nickname and picture are offered again on the welcome screen.
	var known := state.profile
	state = GameState.new_game(config)
	state.profile["name"] = known["name"]
	state.profile["avatar"] = known["avatar"]
	OfflineProgress.mark_active(state, clock.call())
	_begin()
	_periodic_checks()
	save_now()


func _begin() -> void:
	refresh_modifiers()
	booted = true
	running = true
	_accum = 0.0
	_autosave_timer = 0.0
	_business_acc = 0.0
	_income_log.clear()
	AnalyticsManager.track("session_start")
	game_started.emit()
	resources_changed.emit()


func _process(delta: float) -> void:
	if not running:
		return
	if waiting_for_owner():
		OfflineProgress.mark_active(state, clock.call())
		return
	# Gaps in wall-clock time (app in background, frozen browser tab) are
	# credited in closed form instead of being lost.
	_credit_time_away(config.sub("offline", "live_gap_seconds"))
	_accum += minf(delta, MAX_FRAME_DELTA)
	var stepped := false
	while _accum >= FIXED_STEP:
		_accum -= FIXED_STEP
		_tick(FIXED_STEP)
		stepped = true
	if stepped:
		resources_changed.emit()
	_check_timer += delta
	if _check_timer >= CHECK_INTERVAL_S:
		_check_timer = 0.0
		_periodic_checks()
	_autosave_timer += delta
	if _autosave_timer >= AUTOSAVE_INTERVAL_S:
		_autosave_timer = 0.0
		save_now()


## The business opens only after the new owner has heard Mark's story: choosing
## a nickname must not cost a tank of fuel.
func waiting_for_owner() -> bool:
	return not bool(state.player["intro_done"])


## Credits time since the game last ran; then marks it active now.
## min_seconds < 0 uses the configured minimum for a real absence.
func _credit_time_away(min_seconds: float) -> void:
	var now: int = clock.call()
	if waiting_for_owner():
		OfflineProgress.mark_active(state, now)
		return
	var e := OfflineProgress.elapsed(state, config, now, min_seconds)
	if float(e["seconds"]) > 0.0:
		var result := OfflineProgress.compute(state, config, e["seconds"])
		result["capped"] = e["capped"]
		var researching := Research.current(state)
		OfflineProgress.apply(state, config, result)
		refresh_modifiers()  # research may be done; the market has moved on
		market_changed.emit("prices")
		if not researching.is_empty() and Research.is_done(state, researching):
			research_completed.emit(researching)
		var show := float(e["seconds"]) >= config.sub("offline", "min_seconds")
		if show:
			AnalyticsManager.track("offline_reward", {"minutes": int(float(e["seconds"]) / 60.0)})
		OfflineProgress.mark_active(state, now)
		if show:
			save_now()  # credited once: a crash or reload must not pay it again
		if show:
			_offline_offer = float(result["revenue"])
		offline_report.emit(result, show)
		resources_changed.emit()
		game_started.emit()  # visual state (queue, cars) was reset
	OfflineProgress.mark_active(state, now)


## Advances the simulation by `seconds` in fixed steps (tests, tools).
func advance(seconds: float) -> void:
	var remaining := seconds
	while remaining > Economy.EPS:
		var dt := minf(FIXED_STEP, remaining)
		_tick(dt)
		remaining -= dt
	_periodic_checks()
	resources_changed.emit()


## Daily rollover and achievement announcements.
func _periodic_checks() -> void:
	if not booted:
		return
	if Daily.ensure_today(state, config, tz_bias_min):
		daily_refreshed.emit()
	if Daily.ensure_week(state, config, tz_bias_min):
		daily_refreshed.emit()
	if Season.ensure(state, config, tz_bias_min):
		daily_refreshed.emit()
	if Progression.has_feature(state, config, "logistics"):
		Logistics.ensure_board(state, config)
	var ids := Missions.newly_unlocked_achievements(state, config)
	if not ids.is_empty():
		achievements_unlocked.emit(ids)
	if not config.empire.is_empty():
		var before := Corporation.level(state, config)
		Business.record_bests(state, config)
		var corp := Corporation.level(state, config)
		if corp > before:
			log_event("company", "LOG_CORP", {"n": corp, "name": "@" + Corporation.title_key(config, corp)})
			corporation_level.emit(corp)
		check_level_up()


## Pays out every level reached since the last check.
func check_level_up() -> void:
	var r := Player.check_level_up(state, config)
	if r.is_empty():
		return
	refresh_modifiers()
	AnalyticsManager.track("level_up", {"level": int(r["to"])})
	level_up.emit(r)
	resources_changed.emit()
	save_now()


func _tick(dt: float) -> void:
	_clock += dt
	state.play_time_s += dt
	if Market.advance(state, config, dt):
		refresh_modifiers()
		market_changed.emit("prices")
	_business_acc += dt
	if _business_acc >= BUSINESS_STEP_S - Economy.EPS:
		_business_tick(_business_acc)
		_business_acc = 0.0
	for ev in Staff.step(state, config, dt):
		auto_restocked.emit(ev["liters"], ev["cost"])
	var other_revenue := Stations.step(state, config, dt) + Industry.step(state, config, dt) \
		+ Logistics.step(state, config, dt)
	if other_revenue > 0.0:
		_income_log.append([_clock, other_revenue])
	for ev in Logistics.drain_events(state):
		contract_event.emit(ev["type"], ev["id"])
		logistics_changed.emit(ev["type"])
	var done := Research.advance(state, config, dt)
	if not done.is_empty():
		refresh_modifiers()
		research_completed.emit(done)
		save_now()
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


## One second of the 1.0 systems.
func _business_tick(dt: float) -> void:
	if config.empire.is_empty():
		return
	var revenue := Business.step(state, config, dt)
	if revenue > 0.0:
		_income_log.append([_clock, revenue])
	var sky := Clockwork.advance(state, config, dt)
	var happened := Events.step(state, config, dt)
	var news := Companies.advance(state, config, dt)
	var ended := Boosts.step(state, dt)
	StationManagers.work(state, config, dt / 60.0)
	Corporation.record(state, config)
	_manager_timer += dt
	if _manager_timer >= float(StationManagers.data(config).get("every_s", 20.0)):
		_manager_timer = 0.0
		for u in StationManagers.auto_step(state, config):
			station_managed.emit(u["index"], u["id"], u["cost"])
	refresh_modifiers()  # reputation, staff, weather and events move them
	if sky:
		world_changed.emit()
	if not ended.is_empty():
		boosts_changed.emit()
	for ev in happened:
		event_changed.emit(ev["type"], ev["id"])
	if not news.is_empty():
		company_news.emit(news)
		market_changed.emit("prices")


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
	if state.stat("upgrades_bought") <= 1.0:
		AnalyticsManager.track("first_upgrade", {"upgrade": upgrade_id})
	AnalyticsManager.track("upgrade_purchased", {"upgrade": upgrade_id, "level": r["level"]})
	if upgrade_id == "fuel_attendant":
		AnalyticsManager.track("first_employee")
	upgrade_purchased.emit(upgrade_id, r["level"])
	resources_changed.emit()
	save_now()
	return true


func claim_mission(mission_id: String) -> bool:
	if not booted:
		return false
	var r := Missions.claim(state, config, mission_id)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	AnalyticsManager.track("tutorial_mission_claimed", {"mission": mission_id})
	if Missions.current(state, config).is_empty():
		AnalyticsManager.track("tutorial_complete")
	mission_claimed.emit(mission_id, r["cash"])
	_rewarded("trophy", "LOG_TASK", {"name": "@" + str(Missions.get_def(config, mission_id)["title_key"])}, _with_cash(Missions.get_def(config, mission_id)["reward"], r["cash"]))
	resources_changed.emit()
	save_now()
	return true


func claim_daily(mission_id: String) -> bool:
	if not booted:
		return false
	var r := Daily.claim(state, config, mission_id)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	AnalyticsManager.track("daily_mission_claimed", {"mission": mission_id})
	daily_claimed.emit(mission_id, r["cash"])
	_rewarded("calendar", {"w_": "LOG_WEEKLY", "s_": "LOG_SEASON_TASK"}.get(mission_id.left(2), "LOG_DAILY"), {}, _with_cash(Daily.template(config, mission_id), r["cash"]))
	resources_changed.emit()
	save_now()
	return true


func unlock_next_stage() -> bool:
	if not booted:
		return false
	var r := Progression.unlock_next(state, config)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	AnalyticsManager.track("stage_unlocked", {"stage": r["stage"]})
	last_stage_reward = r["reward"]
	stage_unlocked.emit(r["stage"])
	_rewarded("station", "LOG_STAGE", {"n": r["stage"], "name": "@" + str(config.get_stage(r["stage"])["name_key"])}, r["reward"])
	_periodic_checks()
	resources_changed.emit()
	save_now()
	return true


func buy_station(type_id: String) -> bool:
	if not booted:
		return false
	var r := Stations.buy(state, config, type_id)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	if state.stations.size() == 1:
		AnalyticsManager.track("first_station", {"station": type_id})
	station_bought.emit(r["index"])
	_periodic_checks()
	resources_changed.emit()
	save_now()
	return true


func upgrade_station(index: int, upgrade_id: String) -> bool:
	if not booted:
		return false
	var r := Stations.upgrade(state, config, index, upgrade_id)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	station_upgraded.emit(index, upgrade_id, r["level"])
	resources_changed.emit()
	save_now()
	return true


func buy_field(type_id: String) -> bool:
	return _industry_action(Industry.buy_field(state, config, type_id), "field")


func drill_well(field_index: int) -> bool:
	var first := Industry.wells_count(state) == 0
	var ok := _industry_action(Industry.drill_well(state, config, field_index), "well")
	if ok and first:
		AnalyticsManager.track("first_oil_well")
	return ok


func upgrade_pumpjack(field_index: int, well_index: int) -> bool:
	return _industry_action(Industry.upgrade_pumpjack(state, config, field_index, well_index), "pumpjack")


func upgrade_crude_storage() -> bool:
	return _industry_action(Industry.upgrade_crude_storage(state, config), "crude_storage")


func build_refinery() -> bool:
	var ok := _industry_action(Industry.build_refinery(state, config), "refinery")
	if ok:
		AnalyticsManager.track("first_refinery")
	return ok


func upgrade_refinery(upgrade_id: String) -> bool:
	return _industry_action(Industry.upgrade_refinery(state, config, upgrade_id), "refinery_upgrade")


func set_auto_sell(resource: String, on: bool) -> void:
	if not booted:
		return
	Industry.set_auto_sell(state, resource, on)
	industry_changed.emit("auto_sell")
	resources_changed.emit()


func sell_resource(resource: String) -> bool:
	if not booted:
		return false
	var revenue := Industry.sell_all(state, config, resource)
	if revenue <= 0.0:
		action_failed.emit(Industry.R_EMPTY)
		return false
	_income_log.append([_clock, revenue])
	industry_sold.emit(resource, revenue)
	resources_changed.emit()
	return true


func _industry_action(r: Dictionary, what: String) -> bool:
	if not booted:
		return false
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	industry_changed.emit(what)
	_periodic_checks()
	resources_changed.emit()
	save_now()
	return true


## All bonuses (see Bonuses) -> config modifiers read by the modules.
func refresh_modifiers() -> void:
	config.set_modifiers(Bonuses.collect(state, config))


# Actions of the 1.0 systems. Each returns whether it worked; a refusal is
# announced with action_failed(reason).

func _empire_action(r: Dictionary, what: String) -> bool:
	if not booted:
		return false
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	refresh_modifiers()
	empire_changed.emit(what)
	_periodic_checks()
	resources_changed.emit()
	save_now()
	return true


## What the last opened stage paid ({} after a prestige).
var last_stage_reward: Dictionary = {}


static func _with_cash(reward: Dictionary, cash: float) -> Dictionary:
	return {"cash": cash, "xp": float(reward.get("xp", 0.0)), "tokens": int(reward.get("tokens", 0))}


func log_event(icon: String, key: String, params: Dictionary = {}, reward: Dictionary = {}) -> void:
	Profile.log_event(state, clock.call(), icon, key, params, reward)
	journal_added.emit(state.profile["journal"][-1])


func _rewarded(icon: String, key: String, params: Dictionary, reward: Dictionary) -> void:
	log_event(icon, key, params, reward)
	if not reward.is_empty():
		reward_given.emit(reward)


## Things worth remembering that have a signal of their own.
func _keep_journal() -> void:
	level_up.connect(func(r: Dictionary) -> void:
		log_event("level", "LOG_LEVEL", {"n": int(r["to"]), "name": "@" + Player.title_key(config, int(r["to"]))}, {"cash": r["cash"], "tokens": r["tokens"]}))
	station_bought.connect(func(i: int) -> void: log_event("station", "LOG_STATION", {"name": "@" + str(Stations.type_def(config, state.stations[i]).get("name_key", ""))}))
	city_opened.connect(func(id: String) -> void: log_event("map", "LOG_CITY", {"name": "@" + str(Cities.get_def(config, id)["name_key"])}))
	achievements_unlocked.connect(func(ids: Array[String]) -> void:
		for id in ids:
			log_event("trophy", "LOG_ACHIEVEMENT", {"name": "@" + str(config.get_achievement(id).get("title_key", ""))}))
	research_completed.connect(func(id: String) -> void: log_event("research", "LOG_RESEARCH", {"name": "@" + str(config.get_research(id).get("name_key", ""))}))
	contract_event.connect(func(type: String, _id: String) -> void:
		if type == "contract_done":
			log_event("contract", "LOG_CONTRACT"))
	prestige_done.connect(func(points: int) -> void: log_event("star", "LOG_PRESTIGE", {"n": points}))
	event_changed.connect(func(type: String, id: String) -> void:
		if type in ["started", "decided"]:
			log_event("event", "LOG_EVENT", {"name": "@EVENT_" + id.to_upper()}))


## Local calendar day, safe against turning the clock back.
func today() -> int:
	return Daily.day_number(maxi(state.max_seen_unix, state.last_active_unix), tz_bias_min)


## Stores nickname and avatar; returns Profile.R_OK or the reason.
func set_profile(raw_name: String, avatar: String) -> String:
	var first: bool = not state.profile["done"]
	var reason := Profile.set_identity(state, raw_name, avatar, clock.call())
	if reason != Profile.R_OK:
		return reason
	if first:
		log_event("star", "LOG_START", {"name": state.profile["name"]})
	profile_changed.emit()
	save_now()
	return reason


# --- Rewarded videos and purchases (nothing connected in this version) -------

var ads := RewardedAds.new()
var store: StoreProvider = StoreProvider.new()
## Revenue of the last offline report, for doubling it once.
var _offline_offer := 0.0


## True when a button for this video may be shown now.
func can_watch(placement: String) -> bool:
	if not booted or not ads.can_offer(state, config, placement, clock.call(), today()):
		return false
	match str(RewardedAds.get_def(config, placement)["reward"]):
		"offline":
			return _offline_offer > 0.0
		"research":
			return not Research.current(state).is_empty()
	return true


func watch_ad(placement: String) -> void:
	if can_watch(placement):
		ads.watch(placement)


## The SDK confirmed the video: pay the reward, once.
func _on_ad_granted(placement: String) -> void:
	var d := RewardedAds.get_def(config, placement)
	RewardedAds.note_watched(state, placement, clock.call(), today())
	var r := {"placement": placement}
	match str(d["reward"]):
		"offline":
			r["cash"] = _offline_offer
			_offline_offer = 0.0
			Economy.add_cash(state, r["cash"])
			state.add_stat("offline_revenue", r["cash"])
		"boost":
			Boosts.start(state, config, d["boost"])
			boosts_changed.emit()
		"research":
			var id := Research.current(state)
			Research.advance(state, config, float(d["seconds"]))
			if Research.is_done(state, id):
				research_completed.emit(id)
	AnalyticsManager.track("ad_reward", {"placement": placement})
	refresh_modifiers()
	resources_changed.emit()
	save_now()
	ad_reward.emit(r)


func set_store(provider: StoreProvider) -> void:
	store = provider
	provider.purchase_verified.connect(func(product: String, token: String) -> void:
		var r := ShopState.pay_order(state, config, product, token)
		if r["ok"]:
			save_now()
			resources_changed.emit()
		if r["ok"] or r["reason"] == "already_paid":
			provider.finish(product, token))


func can_take_gift() -> bool:
	return booted and Boosts.can_take_gift(state, config, today())


func take_gift() -> Dictionary:
	if not booted:
		return {"ok": false}
	var r := Boosts.take_gift(state, config, today())
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return r
	refresh_modifiers()
	_rewarded("gift", "LOG_GIFT", {"n": r["day"]}, r)
	boosts_changed.emit()
	_periodic_checks()
	resources_changed.emit()
	save_now()
	return r


func buy_boost(id: String) -> bool:
	if not booted:
		return false
	if not _empire_action(Boosts.buy(state, config, id), "boost"):
		return false
	log_event("boost", "LOG_BOOST", {"name": "@" + str(Boosts.get_def(config, id)["name_key"])})
	boosts_changed.emit()
	return true


## The player closed or finished the first steps with Mark.
func finish_guide() -> void:
	if not "guide" in state.player["seen_features"]:
		state.player["seen_features"].append("guide")
		AnalyticsManager.track("guide_done")
		save_now()


## Shows Mark's first steps once more (Settings).
func restart_guide() -> void:
	if booted:
		state.player["seen_features"].erase("guide")
		guide_requested.emit()


func finish_intro() -> void:
	state.player["intro_done"] = true
	AnalyticsManager.track("intro_done")
	save_now()


func buy_perk(id: String) -> bool:
	return booted and _empire_action(Perks.buy(state, config, id), "perk")


func hire_staff(role: String, index: int) -> bool:
	return booted and _empire_action(Personnel.hire(state, config, role, index), "staff")


func other_candidates(role: String) -> void:
	Personnel.next_candidates(state, role)
	empire_changed.emit("staff")


func dismiss_staff(id: String) -> bool:
	return booted and _empire_action({"ok": Personnel.dismiss(state, id), "reason": Personnel.R_UNKNOWN}, "staff")


func train_staff(id: String, with_token: bool = false) -> bool:
	return booted and _empire_action(Personnel.train(state, config, id, with_token), "staff")


func promote_mark() -> bool:
	return booted and _empire_action({"ok": Personnel.promote_mark(state, config), "reason": Personnel.R_UNKNOWN}, "staff")


## Finishes the running research at once for one token.
func rush_research() -> bool:
	var id := Research.current(state)
	if not booted or id.is_empty() or not Player.spend_token(state):
		action_failed.emit(Personnel.R_NO_TOKENS)
		return false
	Research.advance(state, config, INF_SECONDS)
	research_completed.emit(id)
	return _empire_action({"ok": true}, "token")


func upgrade_cafe(plot_id: String = "") -> bool:
	return booted and _empire_action(Cafe.upgrade(state, config, plot_id), "cafe")


## Buys a plot of land beside the highway.
func buy_plot(plot_id: String) -> bool:
	return booted and _empire_action(Land.buy(state, config, plot_id), "land")


## Builds the cafe or a service object on a plot the player chose.
func build_on(building: String, plot_id: String) -> bool:
	var reason := Land.check_place(state, config, building, plot_id)
	if reason != Land.R_OK:
		action_failed.emit(reason)
		return false
	return upgrade_cafe(plot_id) if building == Land.CAFE else upgrade_site(building, plot_id)


## Moves a standing building to another free plot.
func move_building(building: String, plot_id: String) -> bool:
	return booted and _empire_action(Land.move(state, config, building, plot_id), "land")


func set_cafe_price(product: String, ratio: float) -> void:
	if booted and Cafe.set_price(state, config, product, ratio):
		empire_changed.emit("cafe")


func set_cafe_auto(on: bool) -> void:
	state.cafe["auto"] = on
	empire_changed.emit("cafe")
	save_now()


func fill_cafe(ingredient: String = "") -> bool:
	if not booted:
		return false
	if Cafe.fill_cost(state, config, ingredient) < 0.01:
		action_failed.emit(Cafe.R_FULL)
		return false
	return _empire_action({"ok": Cafe.fill(state, config, ingredient) > 0.0, "reason": Cafe.R_NO_CASH}, "cafe_stock")


func upgrade_site(id: String, plot_id: String = "") -> bool:
	return booted and _empire_action(Sites.upgrade(state, config, id, plot_id), "site")


func hire_site_worker(id: String) -> bool:
	return booted and _empire_action(Sites.hire(state, config, id), "site")


func dismiss_site_worker(id: String) -> bool:
	return booted and _empire_action({"ok": Sites.dismiss(state, id), "reason": Sites.R_UNKNOWN}, "site")


func open_city(id: String) -> bool:
	if not booted or not _empire_action(Cities.open(state, config, id), "city"):
		return false
	AnalyticsManager.track("city_opened", {"city": id})
	city_opened.emit(id)
	return true


func buy_land(city: String) -> bool:
	return booted and _empire_action(Cities.buy_land(state, config, city), "city")


func build_in_city(city: String, kind: String) -> bool:
	return booted and _empire_action(Cities.build(state, config, city, kind), "city")


func upgrade_city_object(city: String, index: int) -> bool:
	return booted and _empire_action(Cities.upgrade(state, config, city, index), "city")


func repair_city_object(city: String, index: int) -> bool:
	return booted and _empire_action(Cities.repair(state, config, city, index), "city")


func decide_event(option: String) -> bool:
	if not booted:
		return false
	var id := str(Events.pending(state).get("id", ""))
	var r := Events.decide(state, config, option)
	if not _empire_action(r, "event"):
		return false
	event_result.emit(r)
	event_changed.emit("decided", id)
	return true


func set_world_speed(index: int) -> void:
	state.world["speed"] = clampi(index, 0, config.emp("world")["speeds"].size() - 1)
	empire_changed.emit("speed")
	save_now()


## Offers `cash` (and one of your enterprises) for a company. Returns the
## owner's answer, see Deals.propose.
func propose_deal(id: String, cash: float, trade: Dictionary = {}) -> Dictionary:
	if not booted:
		return {"ok": false, "reason": Deals.R_UNKNOWN, "answer": Deals.REJECT, "counter": 0.0}
	var r := Deals.propose(state, config, id, cash, trade)
	if _empire_action(r, "deal") and r["answer"] == Deals.ACCEPT:
		_bought(id)
	return r


## way: full | loan | stake.
func buy_company(id: String, way: String) -> bool:
	if not booted:
		return false
	var r: Dictionary
	match way:
		"loan":
			r = Deals.buy_with_loan(state, config, id)
		"stake":
			r = Deals.buy_stake(state, config, id)
		_:
			r = Deals.buy_full(state, config, id)
	if not _empire_action(r, "deal"):
		return false
	if Companies.is_owned(state, id):
		_bought(id)
	return true


## Answers a rival's offer of a partnership or a sale.
func answer_offer(yes: bool) -> bool:
	return booted and _empire_action({"ok": Companies.answer_offer(state, yes), "reason": Deals.R_UNKNOWN}, "offer")


func _bought(id: String) -> void:
	AnalyticsManager.track("company_bought", {"company": id})
	market_changed.emit("prices")
	log_event("handshake", "LOG_COMPANY", {"name": "@" + str(Companies.get_def(config, id).get("name_key", ""))})


func repay_loan(id: String) -> bool:
	return booted and _empire_action(Finance.repay(state, id), "loan")


func set_brand(company_name: String, logo: String, hex: String) -> bool:
	return booted and _empire_action({"ok": Brand.set_look(state, config, company_name, logo, hex), "reason": "invalid"}, "brand")


func set_logo(shape: String, second: String) -> bool:
	return booted and _empire_action({"ok": Brand.set_logo(state, config, shape, second), "reason": "invalid"}, "brand")


func set_strategy(id: String) -> bool:
	if not booted or not _empire_action(Corporation.set_strategy(state, config, id), "strategy"):
		return false
	log_event("company", "LOG_STRATEGY", {"name": "@STRATEGY_" + id.to_upper()})
	return true


func hire_station_manager(index: int) -> bool:
	return booted and _empire_action(StationManagers.hire(state, config, index), "station_staff")


func dismiss_station_manager(index: int) -> bool:
	return booted and _empire_action({"ok": StationManagers.dismiss(state, index), "reason": StationManagers.R_UNKNOWN}, "station_staff")


## Lets the station's manager spend money on improvements, or not.
func set_station_auto(index: int, on: bool) -> void:
	if booted and index >= 0 and index < state.stations.size() and not StationManagers.of(state.stations[index]).is_empty():
		state.stations[index]["auto"] = on
		empire_changed.emit("station_auto")
		save_now()


func take_offer(id: String) -> bool:
	if not booted:
		return false
	var r := Offers.take(state, config, id, today())
	if not _empire_action(r, "daily_offer"):
		return false
	_rewarded("calendar", "LOG_OFFER", {"name": "@OFFER_DAY_" + id.to_upper()}, {"cash": 0.0, "xp": r["xp"], "tokens": r["tokens"]})
	boosts_changed.emit()
	return true


func claim_season_chest() -> bool:
	if not booted:
		return false
	var r := Season.claim_chest(state, config)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	_rewarded("trophy", "LOG_SEASON", {"name": "@" + str(Season.get_def(config, state.season["id"])["name_key"])}, {"cash": 0.0, "xp": r["xp"], "tokens": r["tokens"]})
	daily_refreshed.emit()
	resources_changed.emit()
	save_now()
	return true


## Buys a row of Investments.options().
func invest(row: Dictionary) -> bool:
	var act: Array = row["act"]
	return booted and bool(callv(act[0], act.slice(1)))


func clean_up() -> bool:
	return booted and _empire_action(Brand.clean_up(state, config), "brand")


## Sets the fuel price level for the garage and every station (see Market).
func set_price_ratio(ratio: float) -> float:
	var r := Market.set_price_ratio(state, config, ratio)
	refresh_modifiers()
	market_changed.emit("price")
	return r


## Buys crude from / sells crude to oil company `index` (one lot).
func trade_crude(index: int, side: String) -> bool:
	var r := Market.trade(state, config, index, side, config.mk("trade_lot_bbl"))
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	if side == Market.SIDE_SELL:
		_income_log.append([_clock, r["cash"]])
	market_changed.emit("trade")
	resources_changed.emit()
	return true


func buy_truck() -> bool:
	var first := Logistics.trucks(state).is_empty()
	var ok := _logistics_action(Logistics.buy_truck(state, config), "truck")
	if ok and first:
		AnalyticsManager.track("first_truck")
	return ok


func upgrade_depot() -> bool:
	return _logistics_action(Logistics.upgrade_depot(state, config), "depot")


func upgrade_logistics(upgrade_id: String) -> bool:
	return _logistics_action(Logistics.upgrade(state, config, upgrade_id), "fleet_upgrade")


func accept_contract(offer_id: String) -> bool:
	return _logistics_action(Logistics.accept(state, config, offer_id), "contract_accepted")


func decline_contract(offer_id: String) -> bool:
	if not booted or not Logistics.decline(state, config, offer_id):
		return false
	logistics_changed.emit("contract_declined")
	return true


func set_own_supply(station_index: int, on: bool) -> bool:
	if not booted:
		return false
	var reason := Stations.set_own_supply(state, config, station_index, on)
	if reason != Stations.R_OK:
		action_failed.emit(reason)
		return false
	logistics_changed.emit("supply")
	resources_changed.emit()
	return true


func _logistics_action(r: Dictionary, what: String) -> bool:
	if not booted:
		return false
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	logistics_changed.emit(what)
	_periodic_checks()
	resources_changed.emit()
	save_now()
	return true


func start_research(research_id: String) -> bool:
	if not booted:
		return false
	var r := Research.start(state, config, research_id)
	if not r["ok"]:
		action_failed.emit(r["reason"])
		return false
	research_started.emit(research_id)
	resources_changed.emit()
	save_now()
	return true


## Sells the company: resets the run for Reputation. The save is archived
## first, so nothing is lost even if something goes wrong.
func activate_prestige() -> bool:
	if not booted:
		return false
	var reason := Prestige.check(state, config)
	if reason != Prestige.R_OK:
		action_failed.emit(reason)
		return false
	save_now()
	SaveManager.archive_current("before-prestige")
	var r := Prestige.activate(state, config)
	refresh_modifiers()
	AnalyticsManager.track("prestige_activated", {"points": int(r["points"])})
	_income_log.clear()
	save_now()
	prestige_done.emit(int(r["points"]))
	game_started.emit()
	stage_unlocked.emit(state.stage)
	_periodic_checks()
	resources_changed.emit()
	return true


## Net profit per minute expected from all stations (steady state).
func stations_profit_per_minute() -> float:
	var total := 0.0
	for st in state.stations:
		total += Stations.profit_per_minute(config, st)
	return total


# --- Persistence -----------------------------------------------------------

func save_now() -> bool:
	if not booted:
		return false
	OfflineProgress.mark_active(state, clock.call())
	return SaveManager.save_game({"state": state.to_dict()})


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_WM_CLOSE_REQUEST:
			if booted:
				AnalyticsManager.track("session_end", {"seconds": int(AnalyticsManager.session_seconds())})
			save_now()
			get_tree().quit()
		NOTIFICATION_APPLICATION_PAUSED, NOTIFICATION_APPLICATION_FOCUS_OUT:
			save_now()
