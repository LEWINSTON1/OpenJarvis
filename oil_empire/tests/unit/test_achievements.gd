extends TestCase
## One rule decides where an achievement stands (Missions.status): never
## ready while anything, the player level included, is missing.

const S := Missions.State
var cfg: GameConfig
var st: GameState


func before_each() -> void:
	cfg = GameConfig.load_default()
	st = GameState.new_game(cfg)


func _level(n: int) -> void:
	st.player["bonus_xp"] = 0.0
	st.player["level"] = n


func test_level_gates_the_first_empire() -> void:
	var a := cfg.get_achievement("a_first_empire")
	assert_eq(int(a["level"]), 10)
	_level(6)
	assert_eq(Missions.status(st, a)["state"], S.LOCKED, "neither the level nor the enterprises")
	# Three enterprises at level 6: still closed, and it says why.
	st.sites["shop"] = {"level": 1}
	st.sites["wash"] = {"level": 1}
	assert_eq(Business.enterprise_count(st), 3)
	var now := Missions.status(st, a)
	assert_eq(now["state"], S.WAIT_LEVEL)
	assert_true(now["ratio"] < 1.0, "the bar is not full")
	assert_false(now["parts"][0]["met"])
	assert_almost(now["parts"][0]["value"], 6.0)
	assert_almost(now["parts"][0]["target"], 10.0)
	assert_true(now["parts"][1]["met"])
	assert_eq(Missions.claim(st, cfg, "a_first_empire")["reason"], Missions.R_NOT_DONE)
	assert_false("a_first_empire" in Missions.newly_unlocked_achievements(st, cfg), "not announced")
	# The level comes: ready, announced once, paid once.
	_level(10)
	assert_eq(Missions.status(st, a)["state"], S.READY)
	assert_true("a_first_empire" in Missions.newly_unlocked_achievements(st, cfg))
	assert_false("a_first_empire" in Missions.newly_unlocked_achievements(st, cfg))
	var cash := st.cash
	assert_true(Missions.claim(st, cfg, "a_first_empire")["ok"])
	assert_almost(st.cash, cash + float(a["reward"]["cash"]))
	assert_eq(Missions.status(st, a)["state"], S.CLAIMED)
	assert_eq(Missions.claim(st, cfg, "a_first_empire")["reason"], Missions.R_CLAIMED)
	assert_almost(st.cash, cash + float(a["reward"]["cash"]), 0.001, "no second reward")
	var again := GameState.from_dict(JSON.parse_string(JSON.stringify(st.to_dict())), cfg)
	assert_eq(Missions.status(again, a)["state"], S.CLAIMED, "kept in the save")


func test_every_achievement_waits_for_every_requirement() -> void:
	for a in cfg.achievements:
		var need := Missions.requirements(a)
		# All but one requirement met -> never ready, whichever one is missing.
		for missing in need.size():
			before_each()
			for i in need.size():
				if i != missing:
					_meet(need[i])
			if Conditions.is_met(st, need[missing]):
				continue  # meeting the others met this one too
			var now := Missions.status(st, a)
			assert_true(now["state"] in [S.LOCKED, S.IN_PROGRESS, S.WAIT_LEVEL], "%s without requirement %d" % [a["id"], missing])
			assert_true(now["ratio"] < 1.0, a["id"])
			assert_false(Missions.claim(st, cfg, a["id"])["ok"], a["id"])
		for c in need:
			_meet(c)
		assert_eq(Missions.status(st, a)["state"], S.READY, "%s with everything" % a["id"])


func test_badge_counts_only_ready() -> void:
	var before := Missions.claimable_count(st, cfg)
	st.stats["cities_opened"] = 1.0
	assert_eq(Missions.claimable_count(st, cfg), before, "level 7 is missing")
	_level(7)
	assert_eq(Missions.claimable_count(st, cfg), before + 1)


func test_seen_but_not_ready_is_announced_again() -> void:
	st.seen_achievements.append("a_city_1")  # an old save, before levels were asked for
	assert_false("a_city_1" in Missions.newly_unlocked_achievements(st, cfg))
	st.stats["cities_opened"] = 1.0
	_level(7)
	assert_true("a_city_1" in Missions.newly_unlocked_achievements(st, cfg))


func test_levels_match_the_features() -> void:
	# An achievement about something is not promised before that thing opens.
	for pair in [["a_station_1", "stations"], ["a_well_1", "oil"], ["g_refinery", "refinery"], ["a_cafe_1", "cafe"], ["a_city_1", "map"], ["a_contracts_10", "logistics"], ["a_prestige_1", "prestige"], ["g_international", "international"], ["g_company_1", "deals"]]:
		assert_eq(int(cfg.get_achievement(pair[0])["level"]), int(cfg.get_feature(pair[1])["level"]), pair[0])


func _meet(c: Dictionary) -> void:
	var n := float(c["target"])
	match c["type"]:
		"level": _level(int(n))
		"stage": st.stage = int(n)
		"stat": st.stats[c["stat"]] = n
		"stations_owned":
			while st.stations.size() < int(n):
				st.stations.append({"type": "test", "levels": {}, "fuel_l": 0.0, "cust_acc": 0.0, "status": "ok", "own_supply": false})
		"enterprises":
			for i in int(n):
				st.sites["s%d" % i] = {"level": 1}
