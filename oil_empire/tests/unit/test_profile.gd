extends TestCase
## Profile (nickname, avatar, journal), temporary bonuses, daily gift and the
## financial report.

var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = GameConfig.load_default()
	st = GameState.new_game(cfg)


func test_nickname_rules() -> void:
	for good in ["Bob", "Нефтяник", "Oil_King-7", "Ёж.42", "  Max  Oil ", "1234567890abcdef"]:
		assert_eq(Profile.check_name(good), Profile.R_OK, good)
	var bad := {"": Profile.R_EMPTY, "   ": Profile.R_EMPTY, "Ab": Profile.R_SHORT, "1234567890abcdefg": Profile.R_LONG, "a<b>c": Profile.R_CHARS,
		"boss😀": Profile.R_CHARS, "line\nbreak": Profile.R_CHARS, "{name}": Profile.R_CHARS, "12345": Profile.R_LETTER, "___": Profile.R_LETTER}
	for b in bad:
		assert_eq(Profile.check_name(b), bad[b], b)
	assert_eq(Profile.clean_name("  Max   Oil "), "Max Oil")


func test_random_names_follow_the_rules() -> void:
	for lang in ["en", "ru"]:
		LocalizationManager.set_language(lang)
		var list := str(TranslationServer.translate("PROFILE_RANDOM_NAMES"))
		for n in list.split(","):
			assert_eq(Profile.check_name(n + " 99"), Profile.R_OK, n)
	LocalizationManager.set_language("en")


func test_all_15_avatars_exist_and_can_be_chosen() -> void:
	assert_eq(Profile.AVATARS.size(), 15)
	var seen := {}
	for a in Profile.AVATARS:
		assert_eq(Profile.set_identity(st, "Tester", a, 1000), Profile.R_OK, a)
		var t := Profile.texture(a)
		assert_true(t != null and t.get_width() >= 128, a)
		seen[t.get_image().get_data().hex_encode().md5_text()] = true
		assert_true(str(TranslationServer.translate("AVATAR_" + a.to_upper())) != "AVATAR_" + a.to_upper(), a)
	assert_eq(seen.size(), 15, "fifteen different pictures")
	assert_eq(Profile.set_identity(st, "Tester", "99_nobody", 1000), Profile.R_AVATAR)


func test_rename_once_a_day() -> void:
	var now := 1_800_000_000
	assert_eq(Profile.set_identity(st, "First", Profile.AVATARS[0], now), Profile.R_OK)
	assert_eq(Profile.set_identity(st, "Second", Profile.AVATARS[0], now), Profile.R_OK, "the first change is free")
	assert_eq(Profile.set_identity(st, "Third", Profile.AVATARS[0], now + 60), Profile.R_WAIT)
	assert_eq(st.profile["name"], "Second")
	assert_eq(Profile.set_identity(st, "Second", Profile.AVATARS[4], now + 60), Profile.R_OK, "the avatar changes any time")
	assert_eq(Profile.set_identity(st, "Third", Profile.AVATARS[4], now + 86401), Profile.R_OK)


func test_profile_survives_a_save_and_bad_data() -> void:
	Profile.set_identity(st, "Нефтяник", Profile.AVATARS[6], 1000)
	for i in 100:
		Profile.log_event(st, i, "star", "LOG_LEVEL", {"n": i, "name": "@MENU_PLAY"}, {"xp": 5})
	assert_eq(st.profile["journal"].size(), Profile.JOURNAL_MAX)
	var back := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(back.profile["name"], "Нефтяник")
	assert_eq(back.profile["avatar"], Profile.AVATARS[6])
	assert_eq(back.profile["journal"].size(), Profile.JOURNAL_MAX)
	assert_true(Profile.entry_text(back.profile["journal"][-1]).contains("99"))
	var broken := Profile.parse({"done": true, "name": "<b>", "avatar": 7, "journal": [1, {"key": 3}]})
	assert_false(broken["done"], "a broken name is asked for again")
	assert_eq(broken["avatar"], Profile.AVATARS[0])
	assert_eq(broken["journal"].size(), 0)


func test_old_save_without_a_profile_keeps_its_progress() -> void:
	st.cash = 777.0
	var d := st.to_dict()
	for k in ["profile", "boosts"]:
		d.erase(k)
	var back := GameState.from_dict(d, cfg)
	assert_eq(back.cash, 777.0)
	assert_false(back.profile["done"], "the player is asked for a nickname")
	assert_eq(back.boosts["active"].size(), 0)


func test_boost_costs_tokens_changes_the_economy_and_ends() -> void:
	assert_eq(Boosts.buy(st, cfg, "sales")["reason"], Boosts.R_NO_TOKENS)
	st.player["tokens"] = 1
	cfg.set_modifiers(Bonuses.collect(st, cfg))
	var plain := cfg.mod("revenue")
	assert_true(Boosts.buy(st, cfg, "sales")["ok"])
	assert_eq(st.player["tokens"], 0)
	cfg.set_modifiers(Bonuses.collect(st, cfg))
	assert_almost(cfg.mod("revenue") - plain, 0.5, 0.0001)
	cfg.set_modifiers(Bonuses.collect(st, cfg, 3600.0))
	assert_almost(cfg.mod("revenue"), plain, 0.0001, "not while away")
	assert_eq(Boosts.step(st, 599.0).size(), 0)
	assert_eq(Boosts.step(st, 2.0), ["sales"] as Array[String])
	for i in 20:
		Boosts.start(st, cfg, "sales")
	assert_almost(Boosts.left(st, "sales"), 3600.0, 0.01, "an hour at most")


func test_gift_once_a_day_in_a_circle() -> void:
	var cash := st.cash
	var r := Boosts.take_gift(st, cfg, 100)
	assert_true(r["ok"])
	assert_almost(st.cash, cash + r["cash"], 0.001)
	assert_eq(Boosts.take_gift(st, cfg, 100)["reason"], Boosts.R_TAKEN)
	assert_eq(Boosts.take_gift(st, cfg, 99)["reason"], Boosts.R_TAKEN, "a clock set back gives nothing")
	for d in range(1, 7):
		assert_true(Boosts.take_gift(st, cfg, 100 + d * 3)["ok"])
	assert_eq(Boosts.gift_index(st, cfg), 0, "the circle starts again")
	assert_eq(int(st.player["tokens"]), 2)


func test_report_adds_up_to_the_profit() -> void:
	st.stage = 6
	st.cash = 1e8
	Player.add_xp(st, Player.xp_for(cfg, 20))
	st.player["level"] = 20
	for t in ["highway", "city"]:
		Stations.buy(st, cfg, t)
	Cafe.upgrade(st, cfg)
	Sites.upgrade(st, cfg, "wash")
	Personnel.hire(st, cfg, "engineer", 0)
	Finance.add_loan(st, 5000.0, 60.0, "FIN_LOANS")
	cfg.set_modifiers(Bonuses.collect(st, cfg))
	var r := Ledger.per_minute(st, cfg)
	assert_gt(r["rows"].size(), 2)
	assert_almost(r["profit"], Business.total_profit(st, cfg), 0.01, "the report says what the game pays")
	assert_almost(r["income"] - r["costs"], r["profit"], 0.01)


func test_stage_reward_is_paid_once() -> void:
	for s in range(2, 7):
		assert_gt(Progression.stage_reward(cfg, s).get("xp", 0), 0, "stage %d" % s)
