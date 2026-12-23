extends TestCase
## Rewarded videos, store orders and seasonal events. The provider here is a
## test double: the game itself ships without any ad or store SDK.

class FakeAds:
	extends AdProvider
	var ready := true
	var shown: Array[int] = []
	func is_ready() -> bool:
		return ready
	func show_ad(ticket: int) -> void:
		shown.append(ticket)

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = GameConfig.load_default()
	st = GameState.new_game(cfg)


func test_nothing_is_offered_without_a_provider() -> void:
	var ads := RewardedAds.new()
	for d in RewardedAds.all(cfg):
		assert_true(RewardedAds.allowed(st, cfg, d["id"], 1000, 1), "rules allow it")
		assert_false(ads.can_offer(st, cfg, d["id"], 1000, 1), "but no video exists")
	assert_eq(cfg.monetization["products"].size(), 0, "no products for sale")
	assert_eq(LiveEvents.modifiers(cfg, 1_800_000_000).size(), 0)
	assert_false(StoreProvider.new().is_available())


func test_reward_only_once_and_only_when_confirmed() -> void:
	var ads := RewardedAds.new()
	var fake := FakeAds.new()
	ads.set_provider(fake)
	var paid: Array[String] = []
	var gone: Array[String] = []
	ads.granted.connect(func(p: String) -> void: paid.append(p))
	ads.cancelled.connect(func(p: String) -> void: gone.append(p))
	ads.watch("boost_sales")
	assert_eq(paid.size(), 0, "opening a video pays nothing")
	assert_false(ads.can_offer(st, cfg, "boost_sales", 1000, 1), "one video at a time")
	fake.closed.emit(fake.shown[0])
	assert_eq(paid.size(), 0, "closing early pays nothing")
	assert_eq(gone.size(), 1)
	fake.rewarded.emit(fake.shown[0])
	assert_eq(paid.size(), 0, "a late confirmation of a closed video is ignored")
	ads.watch("boost_sales")
	fake.rewarded.emit(999)
	assert_eq(paid.size(), 0, "a wrong ticket is ignored")
	fake.rewarded.emit(fake.shown[1])
	fake.rewarded.emit(fake.shown[1])
	fake.closed.emit(fake.shown[1])
	assert_eq(paid.size(), 1, "one video, one reward")


func test_cooldown_and_daily_limit() -> void:
	var d := RewardedAds.get_def(cfg, "boost_sales")
	var now := 100_000
	for i in int(d["per_day"]):
		assert_true(RewardedAds.allowed(st, cfg, "boost_sales", now, 5))
		RewardedAds.note_watched(st, "boost_sales", now, 5)
		assert_false(RewardedAds.allowed(st, cfg, "boost_sales", now + 1, 5), "cooldown")
		now += int(d["cooldown_s"])
	assert_false(RewardedAds.allowed(st, cfg, "boost_sales", now, 5), "limit of the day")
	assert_false(RewardedAds.allowed(st, cfg, "boost_sales", now, 4), "a clock turned back gives nothing")
	assert_true(RewardedAds.allowed(st, cfg, "boost_sales", now, 6), "a new day")


func test_an_order_pays_once_and_survives_a_save() -> void:
	cfg.monetization["products"] = [{"id": "barrels_10", "tokens": 10}]
	var before := int(st.player["tokens"])
	assert_true(ShopState.pay_order(st, cfg, "barrels_10", "tok-1")["ok"])
	st = GameState.from_dict(st.to_dict(), cfg)
	assert_eq(ShopState.pay_order(st, cfg, "barrels_10", "tok-1")["reason"], "already_paid")
	assert_false(ShopState.pay_order(st, cfg, "nothing", "tok-2")["ok"])
	assert_false(ShopState.pay_order(st, cfg, "barrels_10", "")["ok"])
	assert_eq(int(st.player["tokens"]), before + 10)


func test_broken_and_old_saves() -> void:
	var d := st.to_dict()
	d.erase("shop")
	assert_eq(GameState.from_dict(d, cfg).shop, ShopState.empty(), "a 1.1 save")
	assert_eq(ShopState.parse({"ads": {"x": 5, "y": {"n": "bad", "last": -9}}, "orders": []})["ads"].size(), 1)


func test_every_boost_placement_names_a_real_boost() -> void:
	for d in RewardedAds.all(cfg):
		if d["reward"] == "boost":
			assert_false(Boosts.get_def(cfg, d["boost"]).is_empty())


func test_season_dates() -> void:
	var e := {"enabled": true, "from": "12-20", "to": "01-07", "mods": {"revenue": 0.2}}
	assert_true(LiveEvents.is_on(e, 12, 25))
	assert_true(LiveEvents.is_on(e, 1, 7))
	assert_false(LiveEvents.is_on(e, 1, 8))
	cfg.monetization["events"] = [e]
	var xmas := int(Time.get_unix_time_from_datetime_string("2027-12-25T12:00:00"))
	assert_almost(LiveEvents.modifiers(cfg, xmas).get("revenue", 0.0), 0.2)
	e["enabled"] = false
	assert_eq(LiveEvents.modifiers(cfg, xmas).size(), 0)
