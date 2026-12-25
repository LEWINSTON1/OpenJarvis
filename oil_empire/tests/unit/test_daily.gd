extends TestCase
## Daily missions (fixture: 1 mission per day out of 2 templates).

const DAY := 86400
var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = TestFixtures.config()
	st = TestFixtures.state(cfg)
	st.max_seen_unix = 100 * DAY + 3600
	st.last_active_unix = st.max_seen_unix


func test_day_number_respects_timezone() -> void:
	assert_eq(Daily.day_number(100 * DAY + 3600, 0), 100)
	assert_eq(Daily.day_number(100 * DAY + 3600, -120), 99, "UTC-2: still yesterday")
	assert_eq(Daily.seconds_to_reset(100 * DAY + 3600, 0), DAY - 3600)


func test_creates_missions_once_per_day() -> void:
	assert_true(Daily.ensure_today(st, cfg, 0))
	assert_eq(st.daily["picks"].size(), 1)
	assert_false(Daily.ensure_today(st, cfg, 0), "same day")
	st.max_seen_unix += DAY
	assert_true(Daily.ensure_today(st, cfg, 0), "next day")


func test_picks_deterministic_per_day() -> void:
	Daily.ensure_today(st, cfg, 0)
	var other := TestFixtures.state(cfg)
	other.max_seen_unix = st.max_seen_unix
	other.last_active_unix = st.last_active_unix
	Daily.ensure_today(other, cfg, 0)
	assert_eq(other.daily["picks"], st.daily["picks"])


func test_progress_counts_from_start_of_day() -> void:
	st.stats["customers_served"] = 500.0
	st.daily = {}
	cfg = TestFixtures.config()
	Daily.ensure_today(st, cfg, 0)
	st.daily["picks"] = ["d_serve"]
	st.daily["baseline"] = {"customers_served": 500.0}
	var t := Daily.template(cfg, "d_serve")
	assert_almost(Daily.progress(st, t), 0.0)
	st.stats["customers_served"] = 505.0
	assert_almost(Daily.progress(st, t), 5.0)
	assert_false(Daily.is_complete(st, t))


func test_claim_once() -> void:
	Daily.ensure_today(st, cfg, 0)
	st.daily["picks"] = ["d_serve"]
	st.daily["baseline"] = {"customers_served": 0.0}
	assert_eq(Daily.claim(st, cfg, "d_serve")["reason"], Daily.R_NOT_DONE)
	st.stats["customers_served"] = 10.0
	var cash := st.cash
	assert_true(Daily.claim(st, cfg, "d_serve")["ok"])
	assert_almost(st.cash, cash + 30.0)
	assert_eq(Daily.claim(st, cfg, "d_serve")["reason"], Daily.R_CLAIMED)
	assert_eq(Daily.claim(st, cfg, "d_sell")["reason"], Daily.R_UNKNOWN, "not picked today")
	assert_almost(st.stat("daily_claimed"), 1.0)


func test_target_scales_with_stage_fixed_for_day() -> void:
	st.stage = 2
	Daily.ensure_today(st, cfg, 0)
	var t := Daily.template(cfg, "d_serve")
	assert_almost(Daily.target(st, t), 50.0)
	assert_almost(Daily.reward(st, t), 200.0)


func test_clock_back_does_not_reset_day() -> void:
	Daily.ensure_today(st, cfg, 0)
	st.daily["claimed"].append(st.daily["picks"][0])
	st.last_active_unix -= 5 * DAY  # clock turned back; max_seen keeps the real day
	assert_false(Daily.ensure_today(st, cfg, 0))
	assert_eq(st.daily["claimed"].size(), 1, "claims kept")


func test_survives_save_roundtrip() -> void:
	Daily.ensure_today(st, cfg, 0)
	st.daily["claimed"].append("x")
	var restored := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(restored.daily["picks"], st.daily["picks"])
	assert_eq(restored.daily["day"], st.daily["day"])
	assert_true("x" in restored.daily["claimed"])
	assert_false(Daily.ensure_today(restored, cfg, 0))


func test_shipped_daily_valid() -> void:
	var shipped := GameConfig.load_default()
	assert_true(shipped.is_valid(), "%s" % [shipped.errors])
	assert_eq(int(shipped.daily["count"]), 3)
